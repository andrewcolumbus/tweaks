#include "util.h"
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

void log_line(const char *fmt, ...) {
	char line[1024], stamp[32];
	va_list ap;
	va_start(ap, fmt);
	vsnprintf(line, sizeof line, fmt, ap);
	va_end(ap);
	time_t t = time(NULL);
	struct tm tm;
	localtime_r(&t, &tm);
	strftime(stamp, sizeof stamp, "%m-%d %H:%M:%S", &tm);
	// The log is a file that nothing else trims.
	struct stat st;
	if (fstat(2, &st) == 0 && S_ISREG(st.st_mode) && st.st_size > 256 * 1024) ftruncate(2, 0);
	fprintf(stderr, "%s %s\n", stamp, line);
}

uint64_t now_ms(void) {
	// The kernel moves boottime when the clock is set, so the difference stays steady.
	struct timeval boot, now;
	size_t n = sizeof boot;
	int mib[2] = {CTL_KERN, KERN_BOOTTIME};
	if (sysctl(mib, 2, &boot, &n, NULL, 0) != 0) boot.tv_sec = boot.tv_usec = 0;
	gettimeofday(&now, NULL);
	return (uint64_t)((int64_t)(now.tv_sec - boot.tv_sec) * 1000 + (now.tv_usec - boot.tv_usec) / 1000);
}

uint64_t awake_ms(void) {
	static mach_timebase_info_data_t tb;
	if (tb.denom == 0) mach_timebase_info(&tb);
	return mach_absolute_time() * tb.numer / tb.denom / 1000000;   // 24 MHz ticks on iPhones: no overflow for centuries
}

static int urandom_fd = -1;
static void open_urandom(void) {
	urandom_fd = open("/dev/urandom", O_RDONLY);
	if (urandom_fd >= 0) fcntl(urandom_fd, F_SETFD, FD_CLOEXEC);
}

void random_bytes(void *out, size_t n) {
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, open_urandom);
	uint8_t *p = out;
	while (n > 0) {
		ssize_t got = read(urandom_fd, p, n);
		if (got < 0 && errno == EINTR) continue;
		if (got <= 0) { log_line("no random numbers, stopping"); abort(); }   // never use weak keys
		p += got;
		n -= (size_t)got;
	}
}

uint32_t random_u32(void) { uint32_t v; random_bytes(&v, sizeof v); return v; }

bool buf_add(struct buf *b, const void *data, size_t n) {
	if (b->len + n > b->cap) {
		size_t cap = b->cap ? b->cap : 1024;
		while (cap < b->len + n) cap *= 2;
		uint8_t *p = realloc(b->p, cap);
		if (!p) return false;
		b->p = p;
		b->cap = cap;
	}
	if (n) memcpy(b->p + b->len, data, n);
	b->len += n;
	return true;
}

void buf_drop(struct buf *b, size_t n) {
	if (n >= b->len) { b->len = 0; return; }
	memmove(b->p, b->p + n, b->len - n);
	b->len -= n;
}

void buf_free(struct buf *b) { free(b->p); memset(b, 0, sizeof *b); }

void hex_encode(const uint8_t *in, size_t n, char *out) {
	for (size_t i = 0; i < n; i++) snprintf(out + 2 * i, 3, "%02x", in[i]);
	out[2 * n] = 0;
}

static int hex_digit(char c) {
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return -1;
}

bool key_parse(const char *s, const char *prefix, key32 *out) {
	size_t n = strlen(prefix);
	if (!s || strncmp(s, prefix, n) != 0) return false;
	s += n;
	if (strlen(s) != 64) return false;
	for (int i = 0; i < 32; i++) {
		int hi = hex_digit(s[2 * i]), lo = hex_digit(s[2 * i + 1]);
		if (hi < 0 || lo < 0) return false;
		out->b[i] = (uint8_t)(hi << 4 | lo);
	}
	return true;
}

void key_format(const key32 *k, const char *prefix, char out[96]) {
	size_t n = strlen(prefix);
	memcpy(out, prefix, n);
	hex_encode(k->b, 32, out + n);
}

bool key_is_zero(const key32 *k) { static const key32 zero; return memcmp(k, &zero, sizeof zero) == 0; }
bool key_equal(const key32 *a, const key32 *b) { return memcmp(a, b, sizeof *a) == 0; }

void base64_encode(const uint8_t *in, size_t n, char *out) {
	static const char abc[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
	for (size_t i = 0; i < n; i += 3) {
		uint32_t v = (uint32_t)in[i] << 16 | (i + 1 < n ? (uint32_t)in[i + 1] << 8 : 0) | (i + 2 < n ? in[i + 2] : 0);
		*out++ = abc[v >> 18 & 63];
		*out++ = abc[v >> 12 & 63];
		*out++ = i + 1 < n ? abc[v >> 6 & 63] : '=';
		*out++ = i + 2 < n ? abc[v & 63] : '=';
	}
	*out = 0;
}

bool ip4_parse(const char *s, uint32_t *out) {
	struct in_addr a;
	if (!s || inet_pton(AF_INET, s, &a) != 1) return false;
	*out = ntohl(a.s_addr);
	return true;
}

const char *ip4_format(uint32_t ip, char out[16]) {
	snprintf(out, 16, "%u.%u.%u.%u", ip >> 24, ip >> 16 & 255, ip >> 8 & 255, ip & 255);
	return out;
}

bool ip4_parse_port(const char *s, uint32_t *ip, uint16_t *port) {
	char host[16];
	const char *colon = s ? strrchr(s, ':') : NULL;
	if (!colon || (size_t)(colon - s) >= sizeof host) return false;
	memcpy(host, s, (size_t)(colon - s));
	host[colon - s] = 0;
	int p = atoi(colon + 1);
	if (p <= 0 || p > 65535 || !ip4_parse(host, ip)) return false;
	*port = (uint16_t)p;
	return true;
}

bool set_nonblocking(int fd) {
	int fl = fcntl(fd, F_GETFL);
	fcntl(fd, F_SETFD, FD_CLOEXEC);
	return fl >= 0 && fcntl(fd, F_SETFL, fl | O_NONBLOCK) == 0;
}

bool wake_init(struct wake *w) {
	int fd[2];
	if (pipe(fd) != 0) return false;
	w->rd = fd[0];
	w->wr = fd[1];
	return set_nonblocking(w->rd) && set_nonblocking(w->wr);
}
void wake_signal(struct wake *w) { ssize_t r = write(w->wr, "x", 1); (void)r; }
void wake_drain(struct wake *w) { char b[64]; while (read(w->rd, b, sizeof b) > 0) {} }
