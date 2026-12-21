#include "wg.h"
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include "../vendor/wireguard-lwip/crypto.h"
#include "crypt.h"

#define REKEY_AFTER 120000
#define REJECT_AFTER 180000
#define REKEY_TIMEOUT 5000
#define REKEY_ATTEMPT 90000
#define KEEPALIVE 10000
#define COOKIE_LIFE 120000
#define REJECT_MESSAGES (UINT64_MAX - (1 << 13))

static key32 my_priv, my_pub;
static uint8_t my_mac1_key[32];
static uint8_t start_ck[32], start_h[32];

void wg_set_key(const key32 *priv) {
	static const char proto[] = "Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s", id[] = "WireGuard v1 zx2c4 Jason@zx2c4.com";
	my_priv = *priv;
	key_public(&my_priv, &my_pub);
	hash2(start_ck, proto, sizeof proto - 1, NULL, 0);
	hash2(start_h, start_ck, 32, id, sizeof id - 1);
	hash2(my_mac1_key, "mac1----", 8, my_pub.b, 32);
}

void wg_peer_init(struct wg_peer *p, uint32_t slot, const key32 *pub) {
	memset(p, 0, sizeof *p);
	p->slot = slot;
	p->pub = *pub;
	hash2(p->mac1_key, "mac1----", 8, pub->b, 32);
	hash2(p->cookie_key, "cookie--", 8, pub->b, 32);
}

static void drop_staged(struct wg_peer *p) {
	for (int i = 0; i < p->staged_count; i++) free(p->staged[i]);
	p->staged_count = 0;
}

void wg_peer_reset(struct wg_peer *p) {
	drop_staged(p);
	wg_peer_init(p, p->slot, &(key32){.b = {0}});
}

static bool peer_static(struct wg_peer *p) {
	if (!p->have_static) p->have_static = dh(p->static_dh, &my_priv, &p->pub);
	return p->have_static;
}

// The top 12 bits of an index say which peer it belongs to. The rest are random.
static uint32_t new_index(const struct wg_peer *p) { return p->slot << 20 | (random_u32() & 0xfffff); }

static void mix_hash(uint8_t h[32], const void *d, size_t n) { hash2(h, h, 32, d, n); }

static void timestamp(uint8_t out[12]) {   // TAI64N
	struct timeval tv;
	gettimeofday(&tv, NULL);
	uint64_t s = 0x400000000000000aULL + (uint64_t)tv.tv_sec;
	put32be(out, (uint32_t)(s >> 32));
	put32be(out + 4, (uint32_t)s);
	put32be(out + 8, (uint32_t)tv.tv_usec * 1000);
}

static void add_macs(struct wg_peer *p, uint8_t *m, size_t n) {   // n includes both macs
	mac16(m + n - 32, p->mac1_key, 32, m, n - 32);
	memcpy(p->last_mac1, m + n - 32, 16);
	if (p->cookie_at && now_ms() - p->cookie_at < COOKIE_LIFE) mac16(m + n - 16, p->cookie, 16, m, n - 16);
	else memset(m + n - 16, 0, 16);
}

static void send_initiation(struct wg_peer *p) {
	uint8_t m[148] = {1}, k[32], secret[32], t[12], *h = p->hs_h, *ck = p->hs_ck;
	key32 eph_pub;
	uint64_t now = now_ms();
	if (p->hs_active && now < p->hs_sent + REKEY_TIMEOUT) return;
	if (!peer_static(p)) return;
	if (!p->hs_active) p->hs_first = now;
	p->hs_active = true;
	p->hs_sent = now + random_u32() % 334;   // spread retries out
	p->hs_index = new_index(p);

	memcpy(ck, start_ck, 32);
	memcpy(h, start_h, 32);
	mix_hash(h, p->pub.b, 32);
	key_generate(&p->hs_eph, &eph_pub);
	put32le(m + 4, p->hs_index);
	memcpy(m + 8, eph_pub.b, 32);
	mix_hash(h, m + 8, 32);
	kdf(ck, m + 8, 32, ck, NULL, NULL);
	if (!dh(secret, &p->hs_eph, &p->pub)) return;
	kdf(ck, secret, 32, ck, k, NULL);
	aead_seal(m + 40, my_pub.b, 32, h, 32, 0, k);
	mix_hash(h, m + 40, 48);
	kdf(ck, p->static_dh, 32, ck, k, NULL);
	timestamp(t);
	aead_seal(m + 88, t, 12, h, 32, 0, k);
	mix_hash(h, m + 88, 28);
	add_macs(p, m, sizeof m);
	crypto_zero(k, 32);
	crypto_zero(secret, 32);
	wg_output(p, m, sizeof m);
}

static void send_data(struct wg_peer *p, struct wg_session *s, const uint8_t *ip, size_t n) {
	uint8_t m[WG_MAX_PACKET + 16 + WG_OVERHEAD];
	size_t padded = (n + 15) & ~(size_t)15;
	if (padded > WG_MAX_PACKET + 15) return;
	memset(m, 0, 16);
	m[0] = 4;
	put32le(m + 4, s->remote);
	put64le(m + 8, s->tx_n);
	if (n) memcpy(m + 16, ip, n);
	memset(m + 16 + n, 0, padded - n);
	aead_seal(m + 16, m + 16, padded, NULL, 0, s->tx_n++, s->tx);
	uint64_t now = now_ms();
	p->last_tx = now;
	p->keepalive_due = 0;
	if (n && !p->unanswered_since) p->unanswered_since = now;
	wg_output(p, m, padded + 32);
	if (s->initiator && now - s->born > REKEY_AFTER) send_initiation(p);
}

static bool usable(const struct wg_session *s) {
	return s->valid && s->confirmed && now_ms() - s->born < REJECT_AFTER && s->tx_n < REJECT_MESSAGES;
}

static void flush_staged(struct wg_peer *p) {
	for (int i = 0; i < p->staged_count; i++) {
		send_data(p, &p->cur, p->staged[i], p->staged_len[i]);
		free(p->staged[i]);
	}
	p->staged_count = 0;
}

void wg_send(struct wg_peer *p, const uint8_t *ip, size_t n) {
	if (n > WG_MAX_PACKET) return;
	if (usable(&p->cur)) { send_data(p, &p->cur, ip, n); return; }
	if (p->staged_count == WG_STAGED) {   // drop the oldest
		free(p->staged[0]);
		memmove(p->staged, p->staged + 1, sizeof p->staged[0] * (WG_STAGED - 1));
		memmove(p->staged_len, p->staged_len + 1, sizeof p->staged_len[0] * (WG_STAGED - 1));
		p->staged_count--;
	}
	uint8_t *copy = malloc(n ? n : 1);
	if (!copy) return;
	if (n) memcpy(copy, ip, n);
	p->staged[p->staged_count] = copy;
	p->staged_len[p->staged_count++] = n;
	send_initiation(p);
}

static void start_session(struct wg_session *s, bool initiator, uint32_t local, uint32_t remote, const uint8_t ck[32]) {
	memset(s, 0, sizeof *s);
	if (initiator) kdf(ck, NULL, 0, s->tx, s->rx, NULL);
	else kdf(ck, NULL, 0, s->rx, s->tx, NULL);
	s->initiator = s->confirmed = initiator;
	s->local = local;
	s->remote = remote;
	s->born = now_ms();
	s->valid = true;
}

static void session_ready(struct wg_peer *p) {
	p->last_handshake = now_ms();
	p->unanswered_since = 0;
}

static struct wg_peer *input_initiation(const uint8_t *m, size_t n) {
	uint8_t mac[16], h[32], ck[32], k[32], secret[32], t[12];
	key32 eph, sender, my_eph, my_eph_pub;
	if (n != 148) return NULL;
	mac16(mac, my_mac1_key, 32, m, 116);
	if (!crypto_equal(mac, m + 116, 16)) return NULL;
	memcpy(ck, start_ck, 32);
	memcpy(h, start_h, 32);
	mix_hash(h, my_pub.b, 32);
	memcpy(eph.b, m + 8, 32);
	mix_hash(h, eph.b, 32);
	kdf(ck, eph.b, 32, ck, NULL, NULL);
	if (!dh(secret, &my_priv, &eph)) return NULL;
	kdf(ck, secret, 32, ck, k, NULL);
	if (!aead_open(sender.b, m + 40, 48, h, 32, 0, k)) return NULL;
	mix_hash(h, m + 40, 48);
	struct wg_peer *p = wg_find_key(&sender);
	if (!p || !peer_static(p)) return NULL;
	kdf(ck, p->static_dh, 32, ck, k, NULL);
	if (!aead_open(t, m + 88, 28, h, 32, 0, k)) return NULL;
	mix_hash(h, m + 88, 28);
	uint64_t now = now_ms();
	if (memcmp(t, p->greatest_time, 12) <= 0 || (p->last_initiation && now - p->last_initiation < 20)) return NULL;
	memcpy(p->greatest_time, t, 12);
	p->last_initiation = now;

	uint8_t r[92] = {2}, tau[32];
	static const uint8_t psk[32];
	uint32_t index = new_index(p);
	put32le(r + 4, index);
	memcpy(r + 8, m + 4, 4);
	key_generate(&my_eph, &my_eph_pub);
	memcpy(r + 12, my_eph_pub.b, 32);
	mix_hash(h, r + 12, 32);
	kdf(ck, r + 12, 32, ck, NULL, NULL);
	if (!dh(secret, &my_eph, &eph)) return NULL;
	kdf(ck, secret, 32, ck, NULL, NULL);
	if (!dh(secret, &my_eph, &p->pub)) return NULL;
	kdf(ck, secret, 32, ck, NULL, NULL);
	kdf(ck, psk, 32, ck, tau, k);
	mix_hash(h, tau, 32);
	aead_seal(r + 44, NULL, 0, h, 32, 0, k);
	add_macs(p, r, sizeof r);
	// The other side proves it has the keys with its first data packet. Until then this waits in next.
	start_session(&p->next, false, index, get32le(m + 4), ck);
	p->last_rx = now;
	crypto_zero(&my_eph, sizeof my_eph);
	crypto_zero(ck, 32);
	wg_output(p, r, sizeof r);
	return p;
}

static struct wg_peer *input_response(const uint8_t *m, size_t n) {
	if (n != 92) return NULL;
	uint32_t index = get32le(m + 8);
	struct wg_peer *p = wg_find_slot(index >> 20);
	uint8_t mac[16], h[32], ck[32], k[32], tau[32], secret[32], none[16];
	static const uint8_t psk[32];
	key32 eph;
	if (!p || !p->hs_active || p->hs_index != index) return NULL;
	mac16(mac, my_mac1_key, 32, m, 60);
	if (!crypto_equal(mac, m + 60, 16)) return NULL;
	memcpy(h, p->hs_h, 32);
	memcpy(ck, p->hs_ck, 32);
	memcpy(eph.b, m + 12, 32);
	mix_hash(h, eph.b, 32);
	kdf(ck, eph.b, 32, ck, NULL, NULL);
	if (!dh(secret, &p->hs_eph, &eph)) return NULL;
	kdf(ck, secret, 32, ck, NULL, NULL);
	if (!dh(secret, &my_priv, &eph)) return NULL;
	kdf(ck, secret, 32, ck, NULL, NULL);
	kdf(ck, psk, 32, ck, tau, k);
	mix_hash(h, tau, 32);
	if (!aead_open(none, m + 44, 16, h, 32, 0, k)) return NULL;

	p->hs_active = false;
	crypto_zero(&p->hs_eph, sizeof p->hs_eph);
	p->prev = p->next.valid ? p->next : p->cur;
	p->next.valid = false;
	start_session(&p->cur, true, index, get32le(m + 4), ck);
	p->last_rx = now_ms();
	session_ready(p);
	if (p->staged_count) flush_staged(p);
	else send_data(p, &p->cur, NULL, 0);   // confirms the session to the other side
	return p;
}

static void input_cookie(const uint8_t *m, size_t n) {
	if (n != 64) return;
	struct wg_peer *p = wg_find_slot(get32le(m + 4) >> 20);
	if (!p || !p->hs_active || p->hs_index != get32le(m + 4)) return;
	uint8_t cookie[16];
	if (!xchacha20poly1305_decrypt(cookie, m + 32, 32, p->last_mac1, 16, m + 8, p->cookie_key)) return;
	memcpy(p->cookie, cookie, 16);
	p->cookie_at = now_ms();
}

// Accepts each counter once, in any order within the window (RFC 6479).
static bool fresh(struct wg_session *s, uint64_t n) {
	const uint32_t words = WG_WINDOW / 32 + 1;
	if (n >= REJECT_MESSAGES || n + WG_WINDOW < s->rx_max) return false;
	uint64_t word = n / 32;
	if (n >= s->rx_max) {
		uint64_t top = s->rx_max ? (s->rx_max - 1) / 32 : 0, clear = word - top;
		if (clear > words) clear = words;
		for (uint64_t i = 1; i <= clear; i++) s->seen[(top + i) % words] = 0;
		s->rx_max = n + 1;
	}
	uint32_t bit = 1u << (n % 32), *w = &s->seen[word % words];
	if (*w & bit) return false;
	*w |= bit;
	return true;
}

static struct wg_peer *input_data(const uint8_t *m, size_t n) {
	if (n < WG_OVERHEAD || n > WG_MAX_PACKET + 16 + WG_OVERHEAD) return NULL;
	uint32_t index = get32le(m + 4);
	struct wg_peer *p = wg_find_slot(index >> 20);
	if (!p) return NULL;
	struct wg_session *s = NULL, *all[3] = {&p->cur, &p->prev, &p->next};
	for (int i = 0; i < 3; i++) if (all[i]->valid && all[i]->local == index) s = all[i];
	uint64_t now = now_ms(), counter = get64le(m + 8);
	if (!s || now - s->born >= REJECT_AFTER) return NULL;
	uint8_t plain[WG_MAX_PACKET + 32];
	size_t len = n - WG_OVERHEAD;
	if (!aead_open(plain, m + 16, n - 16, NULL, 0, counter, s->rx) || !fresh(s, counter)) return NULL;

	if (s == &p->next) {
		p->prev = p->cur;
		p->cur = p->next;
		p->next.valid = false;
		p->cur.confirmed = true;
		s = &p->cur;
		session_ready(p);
		flush_staged(p);
	}
	p->last_rx = now;
	p->unanswered_since = 0;
	if (s->initiator && s == &p->cur && now - s->born > REJECT_AFTER - KEEPALIVE - REKEY_TIMEOUT) send_initiation(p);
	if (len) {
		if (!p->keepalive_due) p->keepalive_due = now + KEEPALIVE;
		wg_deliver(p, plain, len);
	}
	return p;
}

struct wg_peer *wg_input(const uint8_t *m, size_t n) {
	if (n < 4 || m[1] || m[2] || m[3]) return NULL;
	switch (m[0]) {
	case 1: return input_initiation(m, n);
	case 2: return input_response(m, n);
	case 3: input_cookie(m, n); return NULL;
	case 4: return input_data(m, n);
	}
	return NULL;
}

void wg_tick(struct wg_peer *p) {
	uint64_t now = now_ms();
	struct wg_session *all[3] = {&p->cur, &p->prev, &p->next};
	for (int i = 0; i < 3; i++) if (all[i]->valid && now - all[i]->born > REJECT_AFTER * 3) crypto_zero(all[i], sizeof *all[i]);
	if (p->hs_active && now >= p->hs_sent + REKEY_TIMEOUT) {
		if (now - p->hs_first > REKEY_ATTEMPT) {   // nobody there
			p->hs_active = false;
			p->unanswered_since = 0;
			drop_staged(p);
		} else {
			send_initiation(p);
		}
	}
	if (p->keepalive_due && now >= p->keepalive_due) {
		p->keepalive_due = 0;
		if (usable(&p->cur)) send_data(p, &p->cur, NULL, 0);
	}
	if (p->unanswered_since && now - p->unanswered_since > KEEPALIVE + REKEY_TIMEOUT) {
		p->unanswered_since = 0;
		send_initiation(p);
	}
}

bool wg_busy(const struct wg_peer *p) {
	return p->hs_active || p->keepalive_due || p->unanswered_since || p->staged_count;
}
