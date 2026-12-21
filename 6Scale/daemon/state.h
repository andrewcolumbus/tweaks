// Settings and keys, kept in one file that only root can read.
#pragma once
#include "util.h"

struct state {
	bool on, dns, shields;
	char server[200];            // such as https://controlplane.tailscale.com
	char hostname[64];           // "" uses the phone's name
	char auth_key[200];          // used once, for a login without a browser
	char server_ip[16];          // the last address that worked, in case DNS doesn't
	key32 machine, node, old_node;   // private keys. node is zero when logged out
	uint16_t port;
	int derp;
};

bool state_load(const char *path);
struct state state_get(void);
// To change something: lock, edit through the pointer, then unlock and save.
struct state *state_lock(void);
void state_unlock_save(void);
