// Tailscale's control protocol encryption (Noise IK), which carries HTTP/2.
#pragma once
#include "conn.h"

struct noise {
	struct conn *c;
	uint8_t tx_key[32], rx_key[32];
	uint64_t tx_n, rx_n;
	uint8_t frame[4096];   // a frame that has only partly arrived
	size_t have;
};

// Upgrades an HTTP connection to host. version is the capability version to announce.
bool noise_start(struct noise *n, struct conn *c, const char *host, const key32 *machine, const key32 *server, int version, char err[160]);
bool noise_send(struct noise *n, const void *data, size_t len);
// Adds whatever has arrived to out. Returns false when the connection is finished.
bool noise_recv(struct noise *n, struct buf *out);
