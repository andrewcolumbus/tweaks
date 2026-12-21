// Applies the tailnet's access rules to packets coming in. Tailscale expects each device to do this.
#pragma once
#include "../vendor/cjson/cJSON.h"
#include "util.h"

struct filter;
// rules is a FilterRule list. Returns NULL only when out of memory. Anything it can't read allows nothing.
struct filter *filter_parse(const cJSON *rules);
void filter_free(struct filter *f);

// Notes an outgoing packet, so that replies to it are let in.
void filter_sent(const uint8_t *ip, size_t n);
// f may be NULL, which only allows replies.
bool filter_allows(const struct filter *f, const uint8_t *ip, size_t n);
