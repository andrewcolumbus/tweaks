#include "conn.h"
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#include "mbedtls/error.h"
#include "mbedtls/platform_time.h"
#include "mbedtls/ssl.h"

struct conn {
	int fd;
	bool tls;
	char peer[16];
	mbedtls_ssl_context ssl;
	mbedtls_ssl_config conf;
};

const char *conn_ca_file;
static mbedtls_x509_crt roots;
static bool roots_ok;

mbedtls_ms_time_t mbedtls_ms_time(void) { return (mbedtls_ms_time_t)now_ms(); }

static void load_roots(void) {
	mbedtls_x509_crt_init(&roots);
	int r = conn_ca_file ? mbedtls_x509_crt_parse_file(&roots, conn_ca_file) : -1;
	roots_ok = r >= 0 && roots.raw.len > 0;   // a positive number counts certificates it skipped
	if (!roots_ok) log_line("tls: can't read certificates from %s (%d)", conn_ca_file ? conn_ca_file : "(none)", r);
}

static int tls_random(void *ctx, unsigned char *out, size_t n) { (void)ctx; random_bytes(out, n); return 0; }
static int tls_send(void *ctx, const unsigned char *b, size_t n) {
	ssize_t r = send(((struct conn *)ctx)->fd, b, n, 0);
	if (r >= 0) return (int)r;
	return errno == EAGAIN || errno == EINTR ? MBEDTLS_ERR_SSL_WANT_WRITE : -1;
}
static int tls_recv(void *ctx, unsigned char *b, size_t n) {
	ssize_t r = recv(((struct conn *)ctx)->fd, b, n, 0);
	if (r >= 0) return (int)r;
	return errno == EAGAIN || errno == EINTR ? MBEDTLS_ERR_SSL_WANT_READ : -1;
}

static bool wait_fd(int fd, short events, uint64_t deadline) {
	for (;;) {
		uint64_t now = now_ms();
		if (now >= deadline) return false;
		struct pollfd p = {.fd = fd, .events = events};
		int r = poll(&p, 1, (int)(deadline - now));
		if (r > 0) return true;
		if (r < 0 && errno != EINTR) return false;
	}
}

static int tcp_connect(const struct sockaddr *sa, socklen_t len, uint64_t deadline) {
	int fd = socket(sa->sa_family, SOCK_STREAM, 0), one = 1, e = 0;
	socklen_t n = sizeof e;
	if (fd < 0) return -1;
	setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
	setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
	if (set_nonblocking(fd) && (connect(fd, sa, len) == 0 ||
	    (errno == EINPROGRESS && wait_fd(fd, POLLOUT, deadline) &&
	     getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &n) == 0 && e == 0)))
		return fd;
	close(fd);
	return -1;
}

static bool tls_start(struct conn *c, const char *name, uint64_t deadline, char err[160]) {
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, load_roots);
	if (!roots_ok) { snprintf(err, 160, "The list of trusted certificates is missing."); return false; }
	c->tls = true;
	mbedtls_ssl_init(&c->ssl);
	mbedtls_ssl_config_init(&c->conf);
	int r = mbedtls_ssl_config_defaults(&c->conf, MBEDTLS_SSL_IS_CLIENT, MBEDTLS_SSL_TRANSPORT_STREAM, MBEDTLS_SSL_PRESET_DEFAULT);
	mbedtls_ssl_conf_authmode(&c->conf, MBEDTLS_SSL_VERIFY_REQUIRED);
	mbedtls_ssl_conf_ca_chain(&c->conf, &roots, NULL);
	mbedtls_ssl_conf_rng(&c->conf, tls_random, NULL);
	if (!r) r = mbedtls_ssl_setup(&c->ssl, &c->conf);
	if (!r) r = mbedtls_ssl_set_hostname(&c->ssl, name);
	mbedtls_ssl_set_bio(&c->ssl, c, tls_send, tls_recv, NULL);
	while (!r && (r = mbedtls_ssl_handshake(&c->ssl)) != 0) {
		short want = r == MBEDTLS_ERR_SSL_WANT_READ ? POLLIN : r == MBEDTLS_ERR_SSL_WANT_WRITE ? POLLOUT : 0;
		if (!want) break;
		if (!wait_fd(c->fd, want, deadline)) { snprintf(err, 160, "%s took too long to answer.", name); return false; }
		r = 0;
	}
	if (!r) return true;
	uint32_t flags = mbedtls_ssl_get_verify_result(&c->ssl);
	if (flags != 0 && flags != UINT32_MAX) {
		if (flags & (MBEDTLS_X509_BADCERT_EXPIRED | MBEDTLS_X509_BADCERT_FUTURE))
			snprintf(err, 160, "%s's certificate isn't valid on this date. Check the date in Settings.", name);
		else
			snprintf(err, 160, "%s's certificate isn't trusted.", name);
	} else {
		char why[96];
		mbedtls_strerror(r, why, sizeof why);
		snprintf(err, 160, "Secure connection to %s failed: %s", name, why);
	}
	return false;
}

struct conn *conn_open(const char *host, const char *ip, int port, const char *tls_name, int timeout_ms, char err[160]) {
	uint64_t deadline = now_ms() + (uint64_t)timeout_ms;
	struct addrinfo hints = {.ai_socktype = SOCK_STREAM, .ai_family = ip ? AF_INET : AF_UNSPEC, .ai_flags = ip ? AI_NUMERICHOST : 0}, *list = NULL;
	char service[8];
	snprintf(service, sizeof service, "%d", port);
	if (getaddrinfo(ip ? ip : host, service, &hints, &list) != 0 || !list) {
		snprintf(err, 160, "Can't find %s. Check the internet connection.", host);
		return NULL;
	}
	struct conn *c = calloc(1, sizeof *c);
	if (!c) { freeaddrinfo(list); return NULL; }
	c->fd = -1;
	for (struct addrinfo *a = list; a && c->fd < 0; a = a->ai_next) {
		// Leave time for the next address when there is one.
		uint64_t now = now_ms(), until = a->ai_next && deadline > now ? now + (deadline - now) / 2 : deadline;
		c->fd = tcp_connect(a->ai_addr, a->ai_addrlen, until);
		if (c->fd >= 0 && a->ai_family == AF_INET)
			ip4_format(ntohl(((struct sockaddr_in *)(void *)a->ai_addr)->sin_addr.s_addr), c->peer);
	}
	freeaddrinfo(list);
	if (c->fd < 0) {
		snprintf(err, 160, "Can't connect to %s.", host);
	} else if (!tls_name || tls_start(c, tls_name, deadline, err)) {
		return c;
	}
	conn_close(c);
	return NULL;
}

void conn_close(struct conn *c) {
	if (!c) return;
	if (c->tls) {
		mbedtls_ssl_close_notify(&c->ssl);
		mbedtls_ssl_free(&c->ssl);
		mbedtls_ssl_config_free(&c->conf);
	}
	if (c->fd >= 0) close(c->fd);
	free(c);
}

int conn_fd(struct conn *c) { return c->fd; }
const char *conn_peer_ip(struct conn *c) { return c->peer; }
bool conn_has_buffered(struct conn *c) { return c->tls && mbedtls_ssl_check_pending(&c->ssl); }

int conn_read(struct conn *c, void *out, size_t n) {
	if (c->tls) {
		int r = mbedtls_ssl_read(&c->ssl, out, n);
		if (r > 0) return r;
		return r == MBEDTLS_ERR_SSL_WANT_READ || r == MBEDTLS_ERR_SSL_WANT_WRITE ? 0 : -1;
	}
	ssize_t r = recv(c->fd, out, n, 0);
	if (r > 0) return (int)r;
	return r < 0 && (errno == EAGAIN || errno == EINTR) ? 0 : -1;
}

bool conn_read_full(struct conn *c, void *out, size_t n, int timeout_ms) {
	uint64_t deadline = now_ms() + (uint64_t)timeout_ms;
	for (size_t got = 0; got < n;) {
		int r = conn_read(c, (uint8_t *)out + got, n - got);
		if (r < 0 || (r == 0 && !wait_fd(c->fd, POLLIN, deadline))) return false;
		got += (size_t)r;
	}
	return true;
}

bool conn_write(struct conn *c, const void *data, size_t n, int timeout_ms) {
	uint64_t deadline = now_ms() + (uint64_t)timeout_ms;
	const uint8_t *p = data;
	while (n > 0) {
		short want = POLLOUT;
		int r;
		if (c->tls) {
			r = mbedtls_ssl_write(&c->ssl, p, n);
			if (r == MBEDTLS_ERR_SSL_WANT_READ) want = POLLIN;
			if (r == MBEDTLS_ERR_SSL_WANT_READ || r == MBEDTLS_ERR_SSL_WANT_WRITE) r = 0;
		} else {
			r = (int)send(c->fd, p, n, 0);
			if (r < 0 && (errno == EAGAIN || errno == EINTR)) r = 0;
		}
		if (r < 0 || (r == 0 && !wait_fd(c->fd, want, deadline))) return false;
		p += r;
		n -= (size_t)r;
	}
	return true;
}

int conn_http(struct conn *c, const char *request, char *headers, size_t max, int timeout_ms) {
	size_t n = 0;
	int status = -1;
	uint64_t deadline = now_ms() + (uint64_t)timeout_ms;
	if (!conn_write(c, request, strlen(request), timeout_ms)) return -1;
	// One byte at a time, so that nothing after the headers is taken.
	while (n + 1 < max) {
		uint64_t now = now_ms();
		if (now >= deadline || !conn_read_full(c, headers + n, 1, (int)(deadline - now))) return -1;
		headers[++n] = 0;
		if (n >= 4 && memcmp(headers + n - 4, "\r\n\r\n", 4) == 0) {
			sscanf(headers, "HTTP/%*s %d", &status);
			return status;
		}
	}
	return -1;
}
