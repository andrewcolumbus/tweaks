// Small helpers shared by the whole daemon.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

typedef struct { uint8_t b[32]; } key32;

void log_line(const char *fmt, ...) __attribute__((format(printf, 1, 2)));

// Milliseconds since boot. Counts time asleep, and ignores changes to the clock.
uint64_t now_ms(void);
// Milliseconds the CPU has been awake. The gap to now_ms() shows that the device slept.
uint64_t awake_ms(void);
void random_bytes(void *out, size_t n);
uint32_t random_u32(void);

// A growable byte buffer. buf_add returns false only when out of memory.
struct buf { uint8_t *p; size_t len, cap; };
bool buf_add(struct buf *b, const void *data, size_t n);
void buf_drop(struct buf *b, size_t n);   // removes n bytes from the front
void buf_free(struct buf *b);

void hex_encode(const uint8_t *in, size_t n, char *out);   // writes 2n+1 chars
// Reads a key such as "nodekey:0123...". Returns false if it doesn't match.
bool key_parse(const char *s, const char *prefix, key32 *out);
void key_format(const key32 *k, const char *prefix, char out[96]);
bool key_is_zero(const key32 *k);
bool key_equal(const key32 *a, const key32 *b);
void base64_encode(const uint8_t *in, size_t n, char *out);

static inline void put16be(uint8_t *p, uint16_t v) { p[0] = (uint8_t)(v >> 8); p[1] = (uint8_t)v; }
static inline void put32be(uint8_t *p, uint32_t v) { put16be(p, (uint16_t)(v >> 16)); put16be(p + 2, (uint16_t)v); }
static inline uint16_t get16be(const uint8_t *p) { return (uint16_t)(p[0] << 8 | p[1]); }
static inline uint32_t get32be(const uint8_t *p) { return (uint32_t)get16be(p) << 16 | get16be(p + 2); }
static inline void put32le(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static inline void put64le(uint8_t *p, uint64_t v) { for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (8 * i)); }
static inline uint32_t get32le(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static inline uint64_t get64le(const uint8_t *p) { return get32le(p) | (uint64_t)get32le(p + 4) << 32; }

// IPv4 addresses are kept as host-order numbers throughout: 100.64.0.1 is 0x64400001.
bool ip4_parse(const char *s, uint32_t *out);
const char *ip4_format(uint32_t ip, char out[16]);
bool ip4_parse_port(const char *s, uint32_t *ip, uint16_t *port);   // "1.2.3.4:5"

// A pipe that wakes a thread waiting in poll().
struct wake { int rd, wr; };
bool wake_init(struct wake *w);
void wake_signal(struct wake *w);
void wake_drain(struct wake *w);
bool set_nonblocking(int fd);
