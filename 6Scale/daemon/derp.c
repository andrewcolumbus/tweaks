#include "derp.h"
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "conn.h"
#include "crypt.h"

enum { SERVER_KEY = 1, CLIENT_INFO, SERVER_INFO, SEND, RECV, KEEPALIVE, PREFERRED, PING = 0x12, PONG, RESTARTING = 0x15 };
#define QUEUE 64
#define IDLE_MS 90000
#define SILENT_MS 130000       // the server says something every 60 seconds
#define MAX_FRAME (1 << 16)

struct region {
	struct region *next;
	int id;
	struct derp_node node;
	bool running, connected, preferred_sent;
	unsigned generation;       // changes when the connection must be dropped
	uint64_t last_used;
	struct wake wake;
	uint8_t *queue[QUEUE];     // whole frames
	size_t queue_len[QUEUE];
	int head, count;
};

bool derp_plain_http;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static struct region *regions;
static key32 node_priv;
static int home;
static unsigned generation;
static bool stopped = true;

static struct region *find(int id) {
	struct region *r = regions;
	while (r && r->id != id) r = r->next;
	return r;
}

static void clear_queue(struct region *r) {
	for (; r->count; r->count--) { free(r->queue[r->head]); r->head = (r->head + 1) % QUEUE; }
}

static bool send_frame(struct conn *c, uint8_t type, const void *data, size_t n) {
	uint8_t small[64] = {type};
	put32be(small + 1, (uint32_t)n);
	if (n > sizeof small - 5) return false;
	if (n) memcpy(small + 5, data, n);
	return conn_write(c, small, n + 5, 10000);
}

static struct conn *login(const struct derp_node *node, const key32 *priv, char err[160]) {
	char request[400], headers[2048];
	struct conn *c = conn_open(node->host, node->ip[0] ? node->ip : NULL, node->port, derp_plain_http ? NULL : node->host, 10000, err);
	if (!c) return NULL;
	snprintf(request, sizeof request, "GET /derp HTTP/1.1\r\nHost: %s\r\nUpgrade: DERP\r\nConnection: Upgrade\r\n\r\n", node->host);
	int status = conn_http(c, request, headers, sizeof headers, 10000);
	uint8_t hello[1024], info[5 + 32 + BOX_OVERHEAD + 64], shared[32];
	key32 server, pub;
	static const char json[] = "{\"version\":2,\"CanAckPings\":true}";
	size_t len = 0;
	if (status == 101 && conn_read_full(c, hello, 5, 10000) && hello[0] == SERVER_KEY &&
	    (len = get32be(hello + 1)) >= 40 && len <= sizeof hello && conn_read_full(c, hello, len, 10000) &&
	    memcmp(hello, "DERP\xf0\x9f\x94\x91", 8) == 0) {
		memcpy(server.b, hello + 8, 32);
		key_public(priv, &pub);
		box_shared(shared, priv, &server);
		info[0] = CLIENT_INFO;
		put32be(info + 1, 32 + BOX_OVERHEAD + sizeof json - 1);
		memcpy(info + 5, pub.b, 32);
		box_seal(info + 37, (const uint8_t *)json, sizeof json - 1, shared);
		if (conn_write(c, info, 37 + BOX_OVERHEAD + sizeof json - 1, 10000)) return c;
	}
	snprintf(err, 160, "relay %s didn't accept the connection (HTTP %d)", node->host, status);
	conn_close(c);
	return NULL;
}

// Handles whole frames in b. Returns false when the connection should close.
static bool frames(struct region *r, struct conn *c, struct buf *b) {
	size_t at = 0;
	while (b->len - at >= 5) {
		uint8_t *f = b->p + at;
		size_t n = get32be(f + 1);
		if (n > MAX_FRAME) return false;
		if (b->len - at < 5 + n) break;
		if (f[0] == RECV && n > 32) {
			key32 from;
			memcpy(from.b, f + 5, 32);
			derp_received(r->id, &from, f + 37, n - 32);
		} else if (f[0] == PING && n == 8) {
			if (!send_frame(c, PONG, f + 5, 8)) return false;
		} else if (f[0] == RESTARTING) {
			return false;
		}
		at += 5 + n;
	}
	buf_drop(b, at);
	return true;
}

static void *region_main(void *arg) {
	struct region *r = arg;
	int backoff = 1000;
	pthread_mutex_lock(&mu);
	for (;;) {
		bool wanted = !stopped && r->node.host[0] && (r->id == home || r->count || now_ms() - r->last_used < IDLE_MS);
		if (!wanted) break;
		unsigned gen = r->generation = generation;
		struct derp_node node = r->node;
		key32 priv = node_priv;
		pthread_mutex_unlock(&mu);

		char err[160] = "";
		struct buf in = {0};
		struct conn *c = login(&node, &priv, err);
		uint64_t heard = now_ms();
		if (c) log_line("derp %d: connected to %s", r->id, node.host);
		else log_line("derp %d: %s", r->id, err);

		pthread_mutex_lock(&mu);
		r->connected = c != NULL;
		r->preferred_sent = false;
		pthread_mutex_unlock(&mu);
		derp_changed();
		if (c) backoff = 1000;

		bool ok = c != NULL, asked = false;   // asked: closed on purpose
		while (ok) {
			pthread_mutex_lock(&mu);
			bool is_home = r->id == home, tell = is_home != r->preferred_sent;
			ok = !stopped && gen == generation && (is_home || r->count || now_ms() - r->last_used < IDLE_MS);
			r->preferred_sent = is_home;
			while (ok && r->count) {
				uint8_t *f = r->queue[r->head];
				size_t n = r->queue_len[r->head];
				r->head = (r->head + 1) % QUEUE;
				r->count--;
				pthread_mutex_unlock(&mu);
				ok = conn_write(c, f, n, 10000);
				free(f);
				pthread_mutex_lock(&mu);
			}
			asked = !ok && (stopped || gen != generation || (!is_home && !r->count));
			pthread_mutex_unlock(&mu);
			if (!ok) break;
			if (tell && !send_frame(c, PREFERRED, is_home ? "\x01" : "\x00", 1)) break;

			if (!conn_has_buffered(c)) {
				struct pollfd p[2] = {{.fd = conn_fd(c), .events = POLLIN}, {.fd = r->wake.rd, .events = POLLIN}};
				poll(p, 2, 30000);
				if (p[1].revents) wake_drain(&r->wake);
			}
			uint8_t chunk[8192];
			int got;
			while ((got = conn_read(c, chunk, sizeof chunk)) > 0) {
				heard = now_ms();
				if (!buf_add(&in, chunk, (size_t)got) || !frames(r, c, &in)) { got = -1; break; }
			}
			if (got < 0 || now_ms() - heard > SILENT_MS) ok = false;
		}
		bool was = c != NULL;
		conn_close(c);
		buf_free(&in);

		pthread_mutex_lock(&mu);
		r->connected = false;
		bool changed = asked || gen != generation;
		pthread_mutex_unlock(&mu);
		if (was) derp_changed();
		if (!changed) {   // wait before trying again, unless the network changes
			struct pollfd p = {.fd = r->wake.rd, .events = POLLIN};
			uint64_t until = now_ms() + (uint64_t)backoff + random_u32() % 500;
			for (;;) {
				uint64_t now = now_ms();
				pthread_mutex_lock(&mu);
				bool stop = stopped || gen != generation;
				pthread_mutex_unlock(&mu);
				if (stop || now >= until) break;
				if (poll(&p, 1, (int)(until - now)) > 0) wake_drain(&r->wake);
			}
			backoff = backoff * 2 > 30000 ? 30000 : backoff * 2;
		}
		pthread_mutex_lock(&mu);
	}
	clear_queue(r);
	r->running = false;
	pthread_mutex_unlock(&mu);
	return NULL;
}

static void ensure_running(struct region *r) {   // with mu held
	if (r->running || stopped || !r->node.host[0]) return;
	pthread_t t;
	pthread_attr_t a;
	pthread_attr_init(&a);
	pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
	r->running = pthread_create(&t, &a, region_main, r) == 0;
	pthread_attr_destroy(&a);
}

void derp_region(int id, const struct derp_node *node) {
	pthread_mutex_lock(&mu);
	struct region *r = find(id);
	if (!r && (r = calloc(1, sizeof *r))) {
		r->id = id;
		if (wake_init(&r->wake)) { r->next = regions; regions = r; }
		else { free(r); r = NULL; }
	}
	if (r) r->node = *node;
	if (r && id == home) ensure_running(r);
	pthread_mutex_unlock(&mu);
}

void derp_set_key(const key32 *k) {
	pthread_mutex_lock(&mu);
	node_priv = *k;
	stopped = false;
	pthread_mutex_unlock(&mu);
}

void derp_set_home(int id) {
	pthread_mutex_lock(&mu);
	struct region *old = find(home), *r = find(id);
	home = id;
	if (old) wake_signal(&old->wake);
	if (r) { ensure_running(r); wake_signal(&r->wake); }
	pthread_mutex_unlock(&mu);
}

void derp_send(int id, const key32 *to, const void *data, size_t n) {
	uint8_t *f = malloc(n + 37);
	if (!f) return;
	f[0] = SEND;
	put32be(f + 1, (uint32_t)n + 32);
	memcpy(f + 5, to->b, 32);
	memcpy(f + 37, data, n);
	pthread_mutex_lock(&mu);
	struct region *r = find(id);
	if (!r || stopped) {
		free(f);
	} else {
		if (r->count == QUEUE) { free(r->queue[r->head]); r->head = (r->head + 1) % QUEUE; r->count--; }
		int at = (r->head + r->count++) % QUEUE;
		r->queue[at] = f;
		r->queue_len[at] = n + 37;
		r->last_used = now_ms();
		ensure_running(r);
		wake_signal(&r->wake);
	}
	pthread_mutex_unlock(&mu);
}

static void drop_all(bool stop) {
	pthread_mutex_lock(&mu);
	generation++;
	stopped = stop || stopped;
	for (struct region *r = regions; r; r = r->next) wake_signal(&r->wake);
	pthread_mutex_unlock(&mu);
}
void derp_reconnect(void) { drop_all(false); }
void derp_stop(void) { drop_all(true); }

bool derp_connected(int id) {
	pthread_mutex_lock(&mu);
	struct region *r = find(id);
	bool yes = r && r->connected;
	pthread_mutex_unlock(&mu);
	return yes;
}
