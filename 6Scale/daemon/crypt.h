// The cryptography that WireGuard, the control protocol and disco messages share.
// The ciphers themselves are in vendor/wireguard-lwip.
#pragma once
#include "util.h"

void key_generate(key32 *priv, key32 *pub);
void key_public(const key32 *priv, key32 *pub);
bool dh(uint8_t out[32], const key32 *priv, const key32 *pub);   // false for a bad public key

void hash2(uint8_t out[32], const void *a, size_t an, const void *b, size_t bn);   // BLAKE2s(a || b)
void mac16(uint8_t out[16], const uint8_t *key, size_t keylen, const void *data, size_t n);
// HKDF with BLAKE2s. out2 and out3 may be NULL.
void kdf(const uint8_t ck[32], const void *input, size_t n, uint8_t out1[32], uint8_t *out2, uint8_t *out3);

// ChaCha20-Poly1305. The output of seal is n + 16 bytes. in and out may be the same.
void aead_seal(uint8_t *out, const uint8_t *in, size_t n, const void *ad, size_t adn, uint64_t nonce, const uint8_t key[32]);
bool aead_open(uint8_t *out, const uint8_t *in, size_t n, const void *ad, size_t adn, uint64_t nonce, const uint8_t key[32]);

// NaCl boxes, used by disco and DERP. Output is nonce(24) || tag(16) || ciphertext.
#define BOX_OVERHEAD 40
void box_shared(uint8_t shared[32], const key32 *priv, const key32 *pub);
void box_seal(uint8_t *out, const uint8_t *in, size_t n, const uint8_t shared[32]);
bool box_open(uint8_t *out, const uint8_t *in, size_t n, const uint8_t shared[32]);   // writes n - 40 bytes
