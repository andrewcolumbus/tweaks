// WireGuard: the handshake, sessions and timers for each peer.
// See https://www.wireguard.com/papers/wireguard.pdf. The caller holds the engine's lock.
#pragma once
#include "util.h"

#define WG_MAX_PACKET 1500      // the largest IP packet in the tunnel
#define WG_OVERHEAD 32
#define WG_STAGED 16
#define WG_WINDOW 1024          // how far packets may arrive out of order

struct wg_session {
	bool valid, initiator, confirmed;
	uint32_t local, remote;
	uint8_t tx[32], rx[32];
	uint64_t tx_n, born;
	uint64_t rx_max;                      // one more than the highest counter seen
	uint32_t seen[WG_WINDOW / 32 + 1];
};

struct wg_peer {
	uint32_t slot;
	key32 pub;
	bool have_static;
	uint8_t static_dh[32], mac1_key[32], cookie_key[32];

	bool hs_active;                       // a handshake we started is waiting for its reply
	uint32_t hs_index;
	uint8_t hs_h[32], hs_ck[32];
	key32 hs_eph;
	uint64_t hs_sent, hs_first;
	uint8_t last_mac1[16], cookie[16];
	uint64_t cookie_at;

	uint8_t greatest_time[12];
	uint64_t last_initiation;
	struct wg_session cur, prev, next;
	uint64_t last_handshake;              // 0 if there has never been one
	uint64_t last_tx, last_rx;            // any packet
	uint64_t unanswered_since;            // when data went out with nothing back since, or 0
	uint64_t keepalive_due;               // when to answer data with an empty packet, or 0
	uint8_t *staged[WG_STAGED];           // waiting for a session
	size_t staged_len[WG_STAGED];
	int staged_count;
};

void wg_set_key(const key32 *priv);
void wg_peer_init(struct wg_peer *p, uint32_t slot, const key32 *pub);
void wg_peer_reset(struct wg_peer *p);    // forgets sessions and frees memory

void wg_send(struct wg_peer *p, const uint8_t *ip, size_t n);   // encrypts now, or after a handshake
// Handles a packet. Returns the peer that sent it, once proven, or NULL.
struct wg_peer *wg_input(const uint8_t *pkt, size_t n);
void wg_tick(struct wg_peer *p);
bool wg_busy(const struct wg_peer *p);    // needs wg_tick soon

// Provided by the engine.
struct wg_peer *wg_find_slot(uint32_t slot);
struct wg_peer *wg_find_key(const key32 *pub);
void wg_output(struct wg_peer *p, const uint8_t *pkt, size_t n);
void wg_deliver(struct wg_peer *p, uint8_t *ip, size_t n);
