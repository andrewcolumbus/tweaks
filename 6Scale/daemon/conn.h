// A TCP connection, with or without TLS. Each one belongs to a single thread.
#pragma once
#include "util.h"

struct conn;

// Certificate authorities to trust. Set once at startup.
extern const char *conn_ca_file;

// Connects to ip if it isn't NULL, otherwise looks host up. tls checks the certificate against tls_name.
// On failure returns NULL and fills err.
struct conn *conn_open(const char *host, const char *ip, int port, const char *tls_name, int timeout_ms, char err[160]);
void conn_close(struct conn *c);

int conn_fd(struct conn *c);
bool conn_has_buffered(struct conn *c);              // data poll() can't see
int conn_read(struct conn *c, void *out, size_t n);  // bytes read, 0 for none yet, -1 when closed
bool conn_read_full(struct conn *c, void *out, size_t n, int timeout_ms);
bool conn_write(struct conn *c, const void *data, size_t n, int timeout_ms);
const char *conn_peer_ip(struct conn *c);            // "" if it isn't IPv4

// Sends a request and reads the reply's headers. Returns the HTTP status, or -1.
int conn_http(struct conn *c, const char *request, char *headers, size_t max, int timeout_ms);
