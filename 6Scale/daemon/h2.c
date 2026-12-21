#include "h2.h"
#include <string.h>

enum { DATA = 0, HEADERS = 1, RST = 3, SETTINGS = 4, PING = 6, GOAWAY = 7, WINDOW = 8 };
enum { END_STREAM = 1, ACK = 1, END_HEADERS = 4, PADDED = 8, PRIORITY = 0x20 };
#define MY_WINDOW (4 << 20)
#define MAX_BODY (32 << 20)

static bool frame(struct h2 *h, uint8_t type, uint8_t flags, uint32_t id, const void *data, size_t n) {
	uint8_t head[9] = {(uint8_t)(n >> 16), (uint8_t)(n >> 8), (uint8_t)n, type, flags};
	struct buf b = {0};
	put32be(head + 5, id);
	bool ok = buf_add(&b, head, 9) && buf_add(&b, data, n) && noise_send(&h->n, b.p, b.len);
	buf_free(&b);
	return ok;
}

static bool grow_window(struct h2 *h, uint32_t id, uint32_t by) {
	uint8_t b[4];
	put32be(b, by);
	return frame(h, WINDOW, 0, id, b, 4);
}

bool h2_start(struct h2 *h) {
	static const char preface[] = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n";
	uint8_t s[18];
	h->next_id = 1;
	h->window = h->stream_window = 65535;
	put16be(s, 1); put32be(s + 2, 0);              // no header table, so statuses stay easy to read
	put16be(s + 6, 2); put32be(s + 8, 0);          // no push
	put16be(s + 12, 4); put32be(s + 14, MY_WINDOW);
	return noise_send(&h->n, preface, 24) && frame(h, SETTINGS, 0, 0, s, 18) && grow_window(h, 0, MY_WINDOW - 65535);
}

static void put_header(struct buf *b, int name_index, const char *value) {
	// "Literal without indexing", with a name from the static table. Values are under 127 bytes.
	uint8_t head[3];
	size_t n = 0, len = strlen(value);
	if (name_index < 15) head[n++] = (uint8_t)name_index;
	else { head[n++] = 15; head[n++] = (uint8_t)(name_index - 15); }
	head[n++] = (uint8_t)len;
	buf_add(b, head, n);
	buf_add(b, value, len);
}

struct h2_stream *h2_post(struct h2 *h, const char *host, const char *path, const char *json) {
	struct h2_stream *s = NULL;
	for (int i = 0; i < H2_STREAMS && !s; i++) if (!h->streams[i].id) s = &h->streams[i];
	size_t n = strlen(json);
	if (!s || strlen(host) > 126 || strlen(path) > 126 || (int64_t)n > h->window || (int64_t)n > h->stream_window) return NULL;
	memset(s, 0, sizeof *s);
	s->id = h->next_id;
	h->next_id += 2;

	struct buf b = {0};
	buf_add(&b, "\x83\x86", 2);          // :method POST, :scheme http
	put_header(&b, 4, path);
	put_header(&b, 1, host);
	put_header(&b, 31, "application/json");
	bool ok = frame(h, HEADERS, END_HEADERS, s->id, b.p, b.len);
	buf_free(&b);
	for (size_t at = 0; ok && at < n;) {
		size_t part = n - at < 16384 ? n - at : 16384;
		ok = frame(h, DATA, at + part == n ? END_STREAM : 0, s->id, json + at, part);
		at += part;
	}
	h->window -= (int64_t)n;
	if (!ok) { h2_end(s); return NULL; }
	return s;
}

void h2_end(struct h2_stream *s) { buf_free(&s->body); memset(s, 0, sizeof *s); }

int h2_parse_status(const uint8_t *p, size_t n) {
	static const int fixed[] = {200, 204, 206, 304, 400, 404, 500};
	while (n && (p[0] & 0xe0) == 0x20) { p++; n--; }   // a table size update
	if (!n) return -1;
	if (p[0] >= 0x88 && p[0] <= 0x8e) return fixed[p[0] - 0x88];
	uint8_t name = (p[0] & 0x40) ? p[0] & 0x3f : p[0] & 0x0f;
	if (name < 8 || name > 14 || n < 2) return -1;
	size_t len = p[1] & 0x7f;
	int status = 0;
	if (len + 2 > n) return -1;
	if (!(p[1] & 0x80)) {
		for (size_t i = 0; i < len; i++) status = status * 10 + (p[2 + i] - '0');
		return status;
	}
	// Huffman. A status only has digits: 0 to 2 take 5 bits, 3 to 9 take 6 bits.
	uint32_t bits = 0;
	for (size_t i = 0; i < 4; i++) bits = bits << 8 | (i < len ? p[2 + i] : 0xffu);
	for (int i = 0; i < 3; i++) {
		if (bits >> 27 < 3) { status = status * 10 + (int)(bits >> 27); bits <<= 5; }
		else if (bits >> 26 >= 25 && bits >> 26 <= 31) { status = status * 10 + (int)(bits >> 26) - 22; bits <<= 6; }
		else return -1;
	}
	return status;
}

static bool handle(struct h2 *h, uint8_t type, uint8_t flags, uint32_t id, const uint8_t *p, size_t n) {
	struct h2_stream *s = NULL;
	for (int i = 0; i < H2_STREAMS; i++) if (id && h->streams[i].id == id) s = &h->streams[i];
	size_t whole = n;
	if ((type == DATA || type == HEADERS) && (flags & PADDED)) {
		if (n < 1 || p[0] >= n) return false;
		n -= 1u + p[0];
		p++;
	}
	switch (type) {
	case DATA:
		if (s && s->body.len + n > MAX_BODY) return false;
		if (s && !buf_add(&s->body, p, n)) return false;
		if (s && (flags & END_STREAM)) s->ended = true;
		if (!whole) return true;
		return grow_window(h, 0, (uint32_t)whole) && (!s || s->ended || grow_window(h, id, (uint32_t)whole));
	case HEADERS:
		if (flags & PRIORITY) {
			if (n < 5) return false;
			p += 5;
			n -= 5;
		}
		if (s && !s->status) s->status = h2_parse_status(p, n);
		if (s && (flags & END_STREAM)) s->ended = true;
		return true;
	case RST:
		if (s) { s->ended = true; if (!s->status) s->status = -1; }
		return true;
	case SETTINGS:
		if (flags & ACK) return true;
		for (; n >= 6; p += 6, n -= 6) if (get16be(p) == 4) h->stream_window = get32be(p + 2);
		return frame(h, SETTINGS, ACK, 0, NULL, 0);
	case PING:
		return (flags & ACK) || n != 8 || frame(h, PING, ACK, 0, p, 8);
	case WINDOW:
		if (n == 4 && id == 0) h->window += get32be(p) & 0x7fffffff;
		return true;
	case GOAWAY:
		return false;
	}
	return true;
}

bool h2_ping(struct h2 *h) { return frame(h, PING, 0, 0, "6scale..", 8); }

bool h2_poll(struct h2 *h) {
	size_t had = h->in.len;
	bool open = noise_recv(&h->n, &h->in);
	if (h->in.len != had || !h->heard) h->heard = now_ms();
	// The server may start with a message of its own before HTTP/2: ff ff ff "TS", a length, then JSON.
	if (!h->started && h->in.len >= 9) {
		if (memcmp(h->in.p, "\xff\xff\xffTS", 5) == 0) {
			size_t n = get32be(h->in.p + 5);
			if (n > 1 << 16) return false;
			if (h->in.len < 9 + n) return open;
			buf_drop(&h->in, 9 + n);
		}
		h->started = true;
	}
	size_t at = 0;
	while (h->started && h->in.len - at >= 9) {
		const uint8_t *f = h->in.p + at;
		size_t n = (size_t)f[0] << 16 | (size_t)f[1] << 8 | f[2];
		if (n > 1 << 20) return false;
		if (h->in.len - at < 9 + n) break;
		if (!handle(h, f[3], f[4], get32be(f + 5) & 0x7fffffff, f + 9, n)) return false;
		at += 9 + n;
	}
	buf_drop(&h->in, at);
	return open;
}

void h2_close(struct h2 *h) {
	for (int i = 0; i < H2_STREAMS; i++) h2_end(&h->streams[i]);
	buf_free(&h->in);
	conn_close(h->n.c);
	memset(h, 0, sizeof *h);
}
