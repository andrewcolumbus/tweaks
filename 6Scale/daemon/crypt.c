#include "crypt.h"
#include <stdlib.h>
#include <string.h>
#include "../vendor/wireguard-lwip/crypto.h"
#include "../vendor/wireguard-lwip/crypto/refc/poly1305-donna.h"

void key_public(const key32 *priv, key32 *pub) { x25519_base(pub->b, priv->b, 1); }

void key_generate(key32 *priv, key32 *pub) {
	random_bytes(priv->b, 32);
	priv->b[0] &= 248;
	priv->b[31] = (uint8_t)((priv->b[31] & 127) | 64);
	key_public(priv, pub);
}

bool dh(uint8_t out[32], const key32 *priv, const key32 *pub) { return x25519(out, priv->b, pub->b, 1) == 0; }

void hash2(uint8_t out[32], const void *a, size_t an, const void *b, size_t bn) {
	blake2s_ctx c;
	blake2s_init(&c, 32, NULL, 0);
	blake2s_update(&c, a, an);
	if (bn) blake2s_update(&c, b, bn);
	blake2s_final(&c, out);
}

void mac16(uint8_t out[16], const uint8_t *key, size_t keylen, const void *data, size_t n) {
	blake2s(out, 16, key, keylen, data, n);
}

static void hmac(uint8_t out[32], const uint8_t key[32], const void *data, size_t n) {
	uint8_t pad[64], inner[32];
	blake2s_ctx c;
	for (int i = 0; i < 64; i++) pad[i] = (i < 32 ? key[i] : 0) ^ 0x36;
	blake2s_init(&c, 32, NULL, 0);
	blake2s_update(&c, pad, 64);
	if (n) blake2s_update(&c, data, n);
	blake2s_final(&c, inner);
	for (int i = 0; i < 64; i++) pad[i] ^= 0x36 ^ 0x5c;
	hash2(out, pad, 64, inner, 32);
	crypto_zero(pad, sizeof pad);
}

void kdf(const uint8_t ck[32], const void *input, size_t n, uint8_t out1[32], uint8_t *out2, uint8_t *out3) {
	uint8_t prk[32], t[33];
	hmac(prk, ck, input, n);
	hmac(t, prk, "\x01", 1);
	memcpy(out1, t, 32);
	if (out2) {
		t[32] = 2;
		hmac(t, prk, t, 33);
		memcpy(out2, t, 32);
	}
	if (out3) {
		t[32] = 3;
		hmac(t, prk, t, 33);
		memcpy(out3, t, 32);
	}
	crypto_zero(prk, sizeof prk);
	crypto_zero(t, sizeof t);
}

void aead_seal(uint8_t *out, const uint8_t *in, size_t n, const void *ad, size_t adn, uint64_t nonce, const uint8_t key[32]) {
	chacha20poly1305_encrypt(out, in, n, ad, adn, nonce, key);
}
bool aead_open(uint8_t *out, const uint8_t *in, size_t n, const void *ad, size_t adn, uint64_t nonce, const uint8_t key[32]) {
	return n >= 16 && chacha20poly1305_decrypt(out, in, n, ad, adn, nonce, key);
}

// Salsa20, from the specification: https://cr.yp.to/snuffle/spec.pdf
static uint32_t rotl(uint32_t v, int n) { return v << n | v >> (32 - n); }
static void salsa_rounds(uint32_t x[16]) {
	for (int i = 0; i < 10; i++) {
#define QR(a, b, c, d) x[b] ^= rotl(x[a] + x[d], 7); x[c] ^= rotl(x[b] + x[a], 9); x[d] ^= rotl(x[c] + x[b], 13); x[a] ^= rotl(x[d] + x[c], 18)
		QR(0, 4, 8, 12); QR(5, 9, 13, 1); QR(10, 14, 2, 6); QR(15, 3, 7, 11);
		QR(0, 1, 2, 3); QR(5, 6, 7, 4); QR(10, 11, 8, 9); QR(15, 12, 13, 14);
#undef QR
	}
}
static void salsa_state(uint32_t x[16], const uint8_t key[32], const uint8_t in[16]) {
	static const uint8_t sigma[] = "expand 32-byte k";
	for (int i = 0; i < 4; i++) {
		x[5 * i] = get32le(sigma + 4 * i);
		x[1 + i] = get32le(key + 4 * i);
		x[11 + i] = get32le(key + 16 + 4 * i);
		x[6 + i] = get32le(in + 4 * i);
	}
}
static void hsalsa(uint8_t out[32], const uint8_t key[32], const uint8_t in[16]) {
	uint32_t x[16];
	salsa_state(x, key, in);
	salsa_rounds(x);
	for (int i = 0; i < 4; i++) {
		put32le(out + 4 * i, x[5 * i]);
		put32le(out + 16 + 4 * i, x[6 + i]);
	}
}
static void salsa_block(uint8_t out[64], const uint8_t key[32], const uint8_t nonce[8], uint64_t counter) {
	uint8_t in[16];
	uint32_t s[16], x[16];
	memcpy(in, nonce, 8);
	put64le(in + 8, counter);
	salsa_state(s, key, in);
	memcpy(x, s, sizeof x);
	salsa_rounds(x);
	for (int i = 0; i < 16; i++) put32le(out + 4 * i, x[i] + s[i]);
}

// XORs with the XSalsa20 stream. The first 32 bytes of the stream become the Poly1305 key.
static void secretbox_stream(uint8_t *out, const uint8_t *in, size_t n, const uint8_t sub[32], const uint8_t nonce[8], uint8_t polykey[32]) {
	uint8_t block[64];
	salsa_block(block, sub, nonce, 0);
	memcpy(polykey, block, 32);
	for (size_t i = 0; i < n; i++) {
		size_t at = i + 32;
		if (at % 64 == 0) salsa_block(block, sub, nonce, at / 64);
		out[i] = in[i] ^ block[at % 64];
	}
	crypto_zero(block, sizeof block);
}
static void poly(uint8_t tag[16], const uint8_t *data, size_t n, const uint8_t key[32]) {
	poly1305_context p;
	poly1305_init(&p, key);
	poly1305_update(&p, data, n);
	poly1305_finish(&p, tag);
}

void box_shared(uint8_t shared[32], const key32 *priv, const key32 *pub) {
	static const uint8_t zero[16];
	uint8_t s[32];
	dh(s, priv, pub);
	hsalsa(shared, s, zero);
	crypto_zero(s, sizeof s);
}

void box_seal(uint8_t *out, const uint8_t *in, size_t n, const uint8_t shared[32]) {
	uint8_t sub[32], polykey[32];
	random_bytes(out, 24);
	hsalsa(sub, shared, out);
	secretbox_stream(out + 40, in, n, sub, out + 16, polykey);
	poly(out + 24, out + 40, n, polykey);
	crypto_zero(sub, sizeof sub);
}

bool box_open(uint8_t *out, const uint8_t *in, size_t n, const uint8_t shared[32]) {
	uint8_t sub[32], polykey[32], tag[16];
	if (n < BOX_OVERHEAD) return false;
	hsalsa(sub, shared, in);
	secretbox_stream(NULL, NULL, 0, sub, in + 16, polykey);
	poly(tag, in + 40, n - 40, polykey);
	if (!crypto_equal(tag, in + 24, 16)) return false;
	secretbox_stream(out, in + 40, n - 40, sub, in + 16, polykey);
	crypto_zero(sub, sizeof sub);
	return true;
}
