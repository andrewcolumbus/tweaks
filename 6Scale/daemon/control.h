// Talks to the control server: logging in, and following the list of machines.
#pragma once
#include "../vendor/cjson/cJSON.h"
#include "util.h"

enum { STATE_OFF, STATE_STARTING, STATE_LOGIN, STATE_APPROVAL, STATE_ON };

bool control_init(void);         // starts its thread
void control_poke(void);         // our addresses changed, so tell the server
void control_reconnect(void);    // the network changed, or settings did
void control_logout(void);       // also removes this machine from the tailnet
void control_status(cJSON *out);
