// Moves packets between the phone and the tailnet: peers, paths, the tunnel and DNS.
// One lock guards everything here. Functions take it themselves.
#pragma once
#include "../vendor/cjson/cJSON.h"
#include "util.h"

#define QUAD100 0x64646464u      // 100.100.100.100, where MagicDNS answers

bool engine_init(void);          // starts the engine's thread
void engine_set_key(const key32 *node_priv);
void engine_get_disco(key32 *pub);
void engine_apply_map(const cJSON *map);   // a full or partial MapResponse
void engine_fill_request(cJSON *request, cJSON *hostinfo);   // our addresses and relay
void engine_options(bool dns, bool shields);
void engine_down(void);          // closes the tunnel and forgets the tailnet
void engine_status(cJSON *out);
uint64_t engine_key_expiry(void);   // Unix time, or 0

// Finds the way to a peer, by name or address. Fills via and returns milliseconds, or -1.
double engine_ping(const char *who, char via[64], char err[160]);

extern uint16_t dns_port;          // where other DNS servers listen: 53, except in tests
