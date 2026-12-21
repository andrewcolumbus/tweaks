#include "filter.h"
#include <stdlib.h>
#include <string.h>

struct range { uint32_t lo, hi; };
struct dest { struct range ip; uint16_t first, last; };
struct rule {
	struct range *src;
	struct dest *dst;
	int nsrc, ndst, nproto;
	uint8_t proto[16];
};
struct filter { int n; struct rule *rules; };

// Reads "*", "1.2.3.4", "1.2.3.0/24" or "1.2.3.4-1.2.3.9". IPv6 and anything unknown is false.
static bool parse_range(const char *s, int bits, struct range *r) {
	char copy[64];
	if (!s || strlen(s) >= sizeof copy) return false;
	if (strcmp(s, "*") == 0) { r->lo = 0; r->hi = UINT32_MAX; return true; }
	strcpy(copy, s);
	char *dash = strchr(copy, '-'), *slash = strchr(copy, '/');
	if (dash) {
		*dash = 0;
		return ip4_parse(copy, &r->lo) && ip4_parse(dash + 1, &r->hi) && r->lo <= r->hi;
	}
	if (slash) { *slash = 0; bits = atoi(slash + 1); }
	if (bits < 0 || bits > 32 || !ip4_parse(copy, &r->lo)) return false;
	uint32_t mask = bits ? UINT32_MAX << (32 - bits) : 0;
	r->lo &= mask;
	r->hi = r->lo | ~mask;
	return true;
}

static void parse_rule(const cJSON *j, struct rule *r) {
	const cJSON *src = cJSON_GetObjectItemCaseSensitive(j, "SrcIPs"), *bits = cJSON_GetObjectItemCaseSensitive(j, "SrcBits");
	const cJSON *dst = cJSON_GetObjectItemCaseSensitive(j, "DstPorts"), *proto = cJSON_GetObjectItemCaseSensitive(j, "IPProto"), *e;
	r->src = calloc((size_t)cJSON_GetArraySize(src) + 1, sizeof *r->src);
	r->dst = calloc((size_t)cJSON_GetArraySize(dst) + 1, sizeof *r->dst);
	if (!r->src || !r->dst) return;
	int i = 0;
	cJSON_ArrayForEach(e, src) {
		const cJSON *b = cJSON_GetArrayItem(bits, i++);
		if (parse_range(e->valuestring, cJSON_IsNumber(b) ? b->valueint : 32, &r->src[r->nsrc])) r->nsrc++;
	}
	cJSON_ArrayForEach(e, dst) {
		struct dest *d = &r->dst[r->ndst];
		const cJSON *b = cJSON_GetObjectItemCaseSensitive(e, "Bits"), *ports = cJSON_GetObjectItemCaseSensitive(e, "Ports");
		const cJSON *first = cJSON_GetObjectItemCaseSensitive(ports, "First"), *last = cJSON_GetObjectItemCaseSensitive(ports, "Last");
		if (!cJSON_IsNumber(first) || !cJSON_IsNumber(last)) continue;
		d->first = (uint16_t)first->valueint;
		d->last = (uint16_t)last->valueint;
		if (parse_range(cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(e, "IP")), cJSON_IsNumber(b) ? b->valueint : 32, &d->ip)) r->ndst++;
	}
	if (!cJSON_GetArraySize(proto)) {   // the default: ICMP, TCP and UDP
		memcpy(r->proto, "\x01\x06\x11", 3);
		r->nproto = 3;
	}
	cJSON_ArrayForEach(e, proto)
		if (r->nproto < (int)sizeof r->proto && e->valueint > 0 && e->valueint < 256) r->proto[r->nproto++] = (uint8_t)e->valueint;
}

struct filter *filter_parse(const cJSON *rules) {
	struct filter *f = calloc(1, sizeof *f);
	if (!f) return NULL;
	f->rules = calloc((size_t)cJSON_GetArraySize(rules) + 1, sizeof *f->rules);
	if (!f->rules) { free(f); return NULL; }
	const cJSON *e;
	cJSON_ArrayForEach(e, rules) parse_rule(e, &f->rules[f->n++]);
	return f;
}

void filter_free(struct filter *f) {
	if (!f) return;
	for (int i = 0; i < f->n; i++) { free(f->rules[i].src); free(f->rules[i].dst); }
	free(f->rules);
	free(f);
}

// Conversations this device started, so that their replies come back in.
struct flow { uint8_t proto; uint32_t them; uint16_t mine, theirs; uint64_t at; };
#define FLOWS 512
#define FLOW_LIFE 300000
static struct flow flows[FLOWS];

struct parsed { uint8_t proto; uint32_t src, dst; uint16_t sport, dport; const uint8_t *body; size_t len; bool fragment; };
static bool parse_ip(const uint8_t *p, size_t n, struct parsed *o) {
	size_t head;
	if (n < 20 || p[0] >> 4 != 4 || (head = (size_t)(p[0] & 15) * 4) < 20 || n < head) return false;
	memset(o, 0, sizeof *o);
	o->proto = p[9];
	o->src = get32be(p + 12);
	o->dst = get32be(p + 16);
	o->fragment = (get16be(p + 6) & 0x1fff) != 0;
	o->body = p + head;
	o->len = n - head;
	if (!o->fragment && (o->proto == 6 || o->proto == 17 || o->proto == 132) && o->len >= 4) {
		o->sport = get16be(o->body);
		o->dport = get16be(o->body + 2);
	}
	return true;
}

static struct flow *flow_find(uint8_t proto, uint32_t them, uint16_t mine, uint16_t theirs) {
	uint32_t h = (them * 2654435761u) ^ ((uint32_t)mine << 16 | theirs) * 40503u ^ proto;
	struct flow *base = &flows[(h >> 8) % (FLOWS / 4) * 4], *oldest = base;
	for (int i = 0; i < 4; i++) {
		struct flow *f = &base[i];
		if (f->at && f->proto == proto && f->them == them && f->mine == mine && f->theirs == theirs) return f;
		if (f->at < oldest->at) oldest = f;
	}
	return oldest;
}

void filter_sent(const uint8_t *ip, size_t n) {
	struct parsed p;
	if (!parse_ip(ip, n, &p) || p.fragment || p.proto != 17) return;
	struct flow *f = flow_find(p.proto, p.dst, p.sport, p.dport);
	*f = (struct flow){p.proto, p.dst, p.sport, p.dport, now_ms()};
}

static bool is_reply(const struct parsed *p) {
	if (p->fragment) return true;   // useless without its first part, which is checked
	if (p->proto == 6) return p->len >= 14 && (p->body[13] & 0x12) != 0x02;   // anything but a new connection
	if (p->proto == 1) return p->len >= 1 && (p->body[0] == 0 || p->body[0] == 3 || p->body[0] == 11);
	if (p->proto != 17) return false;
	const struct flow *f = flow_find(17, p->src, p->dport, p->sport);
	return f->at && f->proto == 17 && f->them == p->src && f->mine == p->dport && f->theirs == p->sport && now_ms() - f->at < FLOW_LIFE;
}

bool filter_allows(const struct filter *f, const uint8_t *ip, size_t n) {
	struct parsed p;
	if (!parse_ip(ip, n, &p)) return false;
	if (is_reply(&p)) return true;
	for (int i = 0; f && i < f->n; i++) {
		const struct rule *r = &f->rules[i];
		bool ok = false;
		for (int k = 0; k < r->nproto && !ok; k++) ok = r->proto[k] == p.proto;
		if (!ok) continue;
		ok = false;
		for (int k = 0; k < r->nsrc && !ok; k++) ok = p.src >= r->src[k].lo && p.src <= r->src[k].hi;
		for (int k = 0; k < r->ndst && ok; k++) {
			const struct dest *d = &r->dst[k];
			bool ports = p.proto == 6 || p.proto == 17 || p.proto == 132;
			// A ping is allowed to any device that some port of is.
			bool port_ok = ports ? p.dport >= d->first && p.dport <= d->last
			                     : p.proto == 1 || (d->first == 0 && d->last == 65535);
			if (p.dst >= d->ip.lo && p.dst <= d->ip.hi && port_ok) return true;
		}
	}
	return false;
}
