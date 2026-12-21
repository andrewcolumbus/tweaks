#include "noise.h"
#include <stdio.h>
#include <string.h>
#include "crypt.h"

#define MAX_PLAIN (4096 - 3 - 16)

// Tailscale counts nonces big-endian. The cipher here takes them little-endian.
static uint64_t nonce(uint64_t n) { return __builtin_bswap64(n); }

struct hs { uint8_t h[32], ck[32], k[32]; };
static void mix_hash(struct hs *s, const void *d, size_t n) { hash2(s->h, s->h, 32, d, n); }
static bool mix_dh(struct hs *s, const key32 *priv, const key32 *pub) {
	uint8_t secret[32];
	bool ok = dh(secret, priv, pub);
	kdf(s->ck, secret, 32, s->ck, s->k, NULL);
	memset(secret, 0, sizeof secret);
	return ok;
}

bool noise_start(struct noise *n, struct conn *c, const char *host, const key32 *machine, const key32 *server, int version, char err[160]) {
	static const char proto[] = "Noise_IK_25519_ChaChaPoly_BLAKE2s";
	struct hs s;
	key32 eph, eph_pub, machine_pub, re;
	uint8_t msg[101], reply[51];
	char prologue[64], b64[140], request[700], headers[2048];

	memset(n, 0, sizeof *n);
	n->c = c;
	hash2(s.h, proto, sizeof proto - 1, NULL, 0);
	memcpy(s.ck, s.h, 32);
	snprintf(prologue, sizeof prologue, "Tailscale Control Protocol v%d", version);
	mix_hash(&s, prologue, strlen(prologue));
	mix_hash(&s, server->b, 32);

	put16be(msg, (uint16_t)version);
	msg[2] = 1;
	put16be(msg + 3, 96);
	key_generate(&eph, &eph_pub);
	key_public(machine, &machine_pub);
	memcpy(msg + 5, eph_pub.b, 32);
	mix_hash(&s, eph_pub.b, 32);
	if (!mix_dh(&s, &eph, server)) return false;
	aead_seal(msg + 37, machine_pub.b, 32, s.h, 32, 0, s.k);
	mix_hash(&s, msg + 37, 48);
	mix_dh(&s, machine, server);
	aead_seal(msg + 85, NULL, 0, s.h, 32, 0, s.k);
	mix_hash(&s, msg + 85, 16);

	base64_encode(msg, sizeof msg, b64);
	snprintf(request, sizeof request,
		"POST /ts2021 HTTP/1.1\r\nHost: %s\r\nUpgrade: tailscale-control-protocol\r\nConnection: upgrade\r\n"
		"X-Tailscale-Handshake: %s\r\nContent-Length: 0\r\n\r\n", host, b64);
	int status = conn_http(c, request, headers, sizeof headers, 15000);
	if (status != 101) { snprintf(err, 160, "%s refused the connection (HTTP %d).", host, status); return false; }
	if (!conn_read_full(c, reply, 3, 15000)) { snprintf(err, 160, "%s closed the connection.", host); return false; }
	size_t len = get16be(reply + 1);
	if (reply[0] == 3 && len < 128) {   // an error message, in plain text
		char why[129] = "";
		conn_read_full(c, why, len, 5000);
		snprintf(err, 160, "%s: %s", host, why);
		return false;
	}
	if (reply[0] != 2 || len != 48 || !conn_read_full(c, reply + 3, 48, 15000)) {
		snprintf(err, 160, "%s sent an unexpected reply.", host);
		return false;
	}
	memcpy(re.b, reply + 3, 32);
	mix_hash(&s, re.b, 32);
	uint8_t none[16];
	if (!mix_dh(&s, &eph, &re) || !mix_dh(&s, machine, &re) || !aead_open(none, reply + 35, 16, s.h, 32, 0, s.k)) {
		snprintf(err, 160, "%s couldn't prove who it is.", host);
		return false;
	}
	kdf(s.ck, NULL, 0, n->tx_key, n->rx_key, NULL);
	memset(&s, 0, sizeof s);
	memset(&eph, 0, sizeof eph);
	return true;
}

bool noise_send(struct noise *n, const void *data, size_t len) {
	const uint8_t *p = data;
	while (len > 0) {
		uint8_t f[4096];
		size_t part = len < MAX_PLAIN ? len : MAX_PLAIN;
		f[0] = 4;
		put16be(f + 1, (uint16_t)(part + 16));
		aead_seal(f + 3, p, part, NULL, 0, nonce(n->tx_n++), n->tx_key);
		if (!conn_write(n->c, f, part + 19, 20000)) return false;
		p += part;
		len -= part;
	}
	return true;
}

bool noise_recv(struct noise *n, struct buf *out) {
	for (;;) {
		size_t need = 3;
		if (n->have >= 3) {
			need += get16be(n->frame + 1);
			if (n->frame[0] != 4 || need > sizeof n->frame || need < 19) return false;
			if (n->have == need) {
				uint8_t plain[4096];
				if (!aead_open(plain, n->frame + 3, need - 3, NULL, 0, nonce(n->rx_n++), n->rx_key)) return false;
				if (!buf_add(out, plain, need - 19)) return false;
				n->have = 0;
				continue;
			}
		}
		int r = conn_read(n->c, n->frame + n->have, need - n->have);
		if (r < 0) return false;
		if (r == 0) return true;
		n->have += (size_t)r;
	}
}
