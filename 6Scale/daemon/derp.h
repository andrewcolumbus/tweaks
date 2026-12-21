// Tailscale's relays (DERP), which carry packets when there is no direct path.
#pragma once
#include "util.h"

struct derp_node { char host[128], ip[16]; int port; };

// Points a region at its server. Takes effect the next time it connects.
void derp_region(int region, const struct derp_node *node);
void derp_set_key(const key32 *node_private);
void derp_set_home(int region);     // stays connected to this one. 0 for none
void derp_send(int region, const key32 *to, const void *data, size_t n);
void derp_reconnect(void);          // after the network changes
void derp_stop(void);               // disconnects from everything
bool derp_connected(int region);

// Provided by the engine, called without its lock held.
void derp_received(int region, const key32 *from, uint8_t *data, size_t n);
void derp_changed(void);            // home went up or down

extern bool derp_plain_http;        // for tests against a local server
