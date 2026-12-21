#include "engine.h"
#include <arpa/inet.h>
#include <errno.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#include "control.h"
#include "crypt.h"
#include "derp.h"
#include "dns.h"
#include "filter.h"
#include "plat.h"
#include "state.h"
#include "wg.h"

#define MAX_PEERS 4096            // wg.c keeps the peer's number in 12 bits
#define MAX_EPS 24
#define MTU 1280
#define TRUST_MS 6500             // how long an answered ping proves a direct path
#define PING_MS 5000
#define HEARTBEAT_MS 3000
#define ACTIVE_MS 45000
#define UPGRADE_MS 60000
#define STUN_MS 25000

struct endpoint { uint32_t ip; uint16_t port; uint64_t last_ping; };

struct peer {
	struct wg_peer wg;            // must be first
	bool mark, online, disco_ready;
	int64_t id;
	char name[254], os[24];
	key32 disco;
	uint8_t disco_shared[32];
	uint32_t ips[4];
	int nips, derp, neps;
	struct endpoint eps[MAX_EPS];
	uint32_t best_ip;
	uint16_t best_port;           // 0 without a direct path
	int best_rtt;
	uint64_t best_until, last_discover, last_heartbeat, last_active, last_upgrade;
	uint64_t rx, tx;
	uint32_t pongs;               // counts answers, for engine_ping
	int pong_rtt;
	uint32_t pong_ip;
	uint16_t pong_port;
};

struct region {
	int id, rtt, tries;           // rtt is -1 until it answers
	char code[16];
	bool avoid, probing;
	uint32_t stun_ip;
	uint16_t stun_port;
	uint8_t tx[12];
	uint64_t sent;
};

struct ping { uint8_t tx[12]; uint32_t slot, ip; uint16_t port; uint64_t at; };
struct question { bool used; uint16_t id, their_id, port; uint32_t ip, servers[DNS_SERVERS]; int n; uint64_t at; };
struct my_endpoint { uint32_t ip; uint16_t port; int type; };

static struct {
	pthread_mutex_t mu;
	pthread_cond_t down_done;
	struct wake wake;
	bool down_asked;
	int tun, udp, dns, route;
	char tun_name[16];
	uint32_t ip;                  // our address, 0 when down
	uint16_t port;
	char name[254];
	uint64_t key_expiry;
	key32 node_priv, node_pub, disco_priv, disco_pub;
	struct peer *peers[MAX_PEERS];
	int npeers;                   // one more than the highest slot in use
	struct filter *filter;
	cJSON *filters;               // named rule lists, which arrive in parts
	bool shields, want_dns, dns_on;
	cJSON *dns_json;
	struct dns_config dnsc;
	struct region *regions;
	int nregions, home;
	bool stun_running, stun_full, stun_ok, nat_varies;
	uint64_t stun_start, stun_next;
	uint32_t mapped_ip;
	uint16_t mapped_port;
	struct my_endpoint mine[16];
	int nmine;
	struct ping pings[256];
	int next_ping;
	struct question questions[64];
	uint64_t net_check, last_tick, last_now, last_awake;
	uint32_t net_signature;
} E = {.mu = PTHREAD_MUTEX_INITIALIZER, .down_done = PTHREAD_COND_INITIALIZER, .tun = -1, .udp = -1, .dns = -1, .route = -1, .want_dns = true};

static void lock(void) { pthread_mutex_lock(&E.mu); }
static void unlock(void) { pthread_mutex_unlock(&E.mu); }

// ---- Peers

struct wg_peer *wg_find_slot(uint32_t slot) { return slot < (uint32_t)E.npeers && E.peers[slot] ? &E.peers[slot]->wg : NULL; }

struct wg_peer *wg_find_key(const key32 *pub) {
	for (int i = 0; i < E.npeers; i++) if (E.peers[i] && key_equal(&E.peers[i]->wg.pub, pub)) return &E.peers[i]->wg;
	return NULL;
}

static struct peer *peer_by_ip(uint32_t ip) {
	static int last;              // packets come in runs
	for (int k = -1; k < E.npeers; k++) {
		int i = k < 0 ? last : k;
		struct peer *p = i < E.npeers ? E.peers[i] : NULL;
		for (int a = 0; p && a < p->nips; a++) if (p->ips[a] == ip) { last = i; return p; }
	}
	return NULL;
}

static struct peer *peer_by_id(int64_t id) {
	for (int i = 0; i < E.npeers; i++) if (E.peers[i] && E.peers[i]->id == id) return E.peers[i];
	return NULL;
}

static void peer_free(struct peer *p) {
	for (int i = 0; i < p->nips; i++) plat_route(E.tun_name, p->ips[i], false);
	E.peers[p->wg.slot] = NULL;
	while (E.npeers && !E.peers[E.npeers - 1]) E.npeers--;
	wg_peer_reset(&p->wg);
	free(p);
}

static bool direct(const struct peer *p) { return p->best_port && now_ms() < p->best_until; }

static struct endpoint *add_endpoint(struct peer *p, uint32_t ip, uint16_t port) {
	for (int i = 0; i < p->neps; i++) if (p->eps[i].ip == ip && p->eps[i].port == port) return &p->eps[i];
	if (p->neps == MAX_EPS) memmove(p->eps, p->eps + 1, sizeof p->eps[0] * --p->neps);
	p->eps[p->neps] = (struct endpoint){ip, port, 0};
	return &p->eps[p->neps++];
}

// ---- Sending

static bool udp_send(uint32_t ip, uint16_t port, const void *data, size_t n) {
	struct sockaddr_in to = {.sin_len = sizeof to, .sin_family = AF_INET, .sin_port = htons(port), .sin_addr.s_addr = htonl(ip)};
	if (E.udp < 0) return false;
	return sendto(E.udp, data, n, 0, (struct sockaddr *)&to, sizeof to) >= 0 || errno == EAGAIN || errno == ENOBUFS;
}

static bool disco_ready(struct peer *p) {
	if (!p->disco_ready && !key_is_zero(&p->disco)) {
		box_shared(p->disco_shared, &E.disco_priv, &p->disco);
		p->disco_ready = true;
	}
	return p->disco_ready;
}

// A port of 0 sends through the relay.
static void disco_send(struct peer *p, uint32_t ip, uint16_t port, const uint8_t *msg, size_t n) {
	uint8_t out[6 + 32 + BOX_OVERHEAD + 600];
	if (!disco_ready(p) || n > 600) return;
	memcpy(out, "TS\xf0\x9f\x92\xac", 6);
	memcpy(out + 6, E.disco_pub.b, 32);
	box_seal(out + 38, msg, n, p->disco_shared);
	n += 38 + BOX_OVERHEAD;
	if (port) udp_send(ip, port, out, n);
	else if (p->derp) derp_send(p->derp, &p->wg.pub, out, n);
}

static void disco_ping(struct peer *p, uint32_t ip, uint16_t port) {
	struct ping *g = &E.pings[E.next_ping++ % 256];
	uint8_t m[2 + 12 + 32] = {1, 0};
	random_bytes(g->tx, 12);
	g->slot = p->wg.slot;
	g->ip = ip;
	g->port = port;
	g->at = now_ms();
	memcpy(m + 2, g->tx, 12);
	memcpy(m + 14, E.node_pub.b, 32);
	disco_send(p, ip, port, m, sizeof m);
}

static void put_addr(uint8_t out[18], uint32_t ip, uint16_t port) {   // IPv4 inside IPv6
	memset(out, 0, 10);
	out[10] = out[11] = 0xff;
	put32be(out + 12, ip);
	put16be(out + 16, port);
}

static void ping_endpoints(struct peer *p) {
	uint64_t now = now_ms();
	for (int i = 0; i < p->neps; i++) {
		if (p->eps[i].last_ping && now - p->eps[i].last_ping < 1000) continue;
		p->eps[i].last_ping = now;
		disco_ping(p, p->eps[i].ip, p->eps[i].port);
	}
}

static void stun_begin(bool full);

static void discover(struct peer *p) {
	uint8_t m[2 + 18 * 16] = {3, 0};
	uint64_t now = now_ms();
	if (p->last_discover && now - p->last_discover < PING_MS) return;
	p->last_discover = now;
	if (!E.stun_running && now + 5000 > E.stun_next) stun_begin(false);
	ping_endpoints(p);
	// Asks the peer to ping us too, which opens the way through both routers.
	for (int i = 0; i < E.nmine; i++) put_addr(m + 2 + 18 * i, E.mine[i].ip, E.mine[i].port);
	if (E.nmine) disco_send(p, 0, 0, m, 2 + 18 * (size_t)E.nmine);
}

void wg_output(struct wg_peer *w, const uint8_t *pkt, size_t n) {
	struct peer *p = (struct peer *)w;
	bool ok = direct(p);
	if (p->best_port && !udp_send(p->best_ip, p->best_port, pkt, n)) { p->best_port = 0; ok = false; }
	if (!ok && p->derp) derp_send(p->derp, &p->wg.pub, pkt, n);
	if (!ok) discover(p);
	p->tx += n;
}

// ---- MagicDNS

static uint16_t checksum(uint32_t sum, const uint8_t *p, size_t n) {
	for (; n > 1; p += 2, n -= 2) sum += get16be(p);
	if (n) sum += (uint32_t)p[0] << 8;
	while (sum >> 16) sum = (sum & 0xffff) + (sum >> 16);
	return (uint16_t)~sum;
}

static void dns_reply(uint32_t ip, uint16_t port, const uint8_t *data, size_t n) {
	uint8_t p[1500] = {0x45};
	if (n > sizeof p - 28 || E.tun < 0) return;
	put16be(p + 2, (uint16_t)(28 + n));
	p[8] = 64;
	p[9] = 17;
	put32be(p + 12, QUAD100);
	put32be(p + 16, ip);
	put16be(p + 10, checksum(0, p, 20));
	put16be(p + 20, 53);
	put16be(p + 22, port);
	put16be(p + 24, (uint16_t)(8 + n));
	memcpy(p + 28, data, n);
	uint16_t sum = checksum(17 + 8 + (uint32_t)n + (QUAD100 >> 16) + (QUAD100 & 0xffff) + (ip >> 16) + (ip & 0xffff), p + 20, 8 + n);
	put16be(p + 26, sum ? sum : 0xffff);
	plat_tun_write(E.tun, p, 28 + n);
}

uint16_t dns_port = 53;

static void dns_question(uint32_t ip, uint16_t port, const uint8_t *q, size_t n) {
	uint8_t out[DNS_REPLY_MAX], copy[512];
	const uint32_t *servers = NULL;
	int nservers = 0, len = dns_answer(&E.dnsc, q, n, out, &servers, &nservers);
	if (len > 0) dns_reply(ip, port, out, (size_t)len);
	if (len != 0 || n > sizeof copy || E.dns < 0) return;
	struct question *slot = &E.questions[0];
	for (int i = 0; i < 64; i++) {
		if (!E.questions[i].used) { slot = &E.questions[i]; break; }
		if (E.questions[i].at < slot->at) slot = &E.questions[i];
	}
	*slot = (struct question){.used = true, .id = (uint16_t)random_u32(), .their_id = get16be(q), .port = port, .ip = ip, .n = nservers, .at = now_ms()};
	memcpy(slot->servers, servers, sizeof *servers * (size_t)nservers);
	memcpy(copy, q, n);
	put16be(copy, slot->id);
	for (int i = 0; i < nservers && i < 2; i++) {
		struct sockaddr_in to = {.sin_len = sizeof to, .sin_family = AF_INET, .sin_port = htons(dns_port), .sin_addr.s_addr = htonl(servers[i])};
		sendto(E.dns, copy, n, 0, (struct sockaddr *)&to, sizeof to);
	}
}

static void dns_input(void) {
	uint8_t b[1500];
	struct sockaddr_in from;
	socklen_t len = sizeof from;
	ssize_t n;
	while ((n = recvfrom(E.dns, b, sizeof b, 0, (struct sockaddr *)&from, &len)) >= 0) {
		for (int i = 0; n >= 12 && i < 64; i++) {
			struct question *q = &E.questions[i];
			bool asked = false;
			for (int k = 0; k < q->n; k++) asked |= q->servers[k] == ntohl(from.sin_addr.s_addr);
			if (!q->used || !asked || from.sin_port != htons(dns_port) || q->id != get16be(b)) continue;
			put16be(b, q->their_id);
			dns_reply(q->ip, q->port, b, (size_t)n);
			q->used = false;
			break;
		}
		len = sizeof from;
	}
}

static int read_servers(const cJSON *list, uint32_t out[DNS_SERVERS]) {
	const cJSON *e;
	int n = 0;
	cJSON_ArrayForEach(e, list) {   // only plain addresses. DNS over HTTPS isn't supported
		uint32_t ip;
		uint16_t port;
		const char *a = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(e, "Addr"));
		if (n < DNS_SERVERS && (ip4_parse(a, &ip) || (ip4_parse_port(a, &ip, &port) && port == 53))) out[n++] = ip;
	}
	return n;
}

static void dns_rebuild(void) {
	const cJSON *e, *routes = cJSON_GetObjectItemCaseSensitive(E.dns_json, "Routes");
	const char *dot = strchr(E.name, '.');
	struct dns_config c = {0};
	c.nservers = read_servers(cJSON_GetObjectItemCaseSensitive(E.dns_json, "Resolvers"), c.servers);
	c.routes = calloc((size_t)cJSON_GetArraySize(routes) + 1, sizeof *c.routes);
	cJSON_ArrayForEach(e, routes) {
		if (!c.routes) break;
		struct dns_route *r = &c.routes[c.nroutes];
		dns_clean_name(e->string, r->suffix);
		r->n = read_servers(e, r->servers);
		// Leave a domain alone when its servers are all of a kind this can't use.
		if (r->suffix[0] && (r->n || !cJSON_GetArraySize(e))) c.nroutes++;
	}
	if (cJSON_IsTrue(cJSON_GetObjectItemCaseSensitive(E.dns_json, "Proxied")) && dot) {
		dns_clean_name(dot + 1, c.suffix);
		dns_add_host(&c, E.name, E.ip);
		for (int i = 0; i < E.npeers; i++) if (E.peers[i] && E.peers[i]->nips && E.peers[i]->name[0]) dns_add_host(&c, E.peers[i]->name, E.peers[i]->ips[0]);
	}
	cJSON_ArrayForEach(e, cJSON_GetObjectItemCaseSensitive(E.dns_json, "ExtraRecords")) {
		const char *type = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(e, "Type")), *name = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(e, "Name"));
		uint32_t ip;
		if (name && (!type || !*type || strcmp(type, "A") == 0) && ip4_parse(cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(e, "Value")), &ip)) dns_add_host(&c, name, ip);
	}
	dns_config_free(&E.dnsc);
	E.dnsc = c;

	const char *domains[34];
	int n = 0;
	if (E.want_dns && E.ip) {
		if (c.suffix[0]) domains[n++] = c.suffix;    // first, so that short names try it first
		for (int i = 0; i < c.nroutes && n < 32; i++) {
			size_t len = strlen(c.routes[i].suffix);
			bool reverse = len > 5 && strcmp(c.routes[i].suffix + len - 5, ".arpa") == 0;
			if (!reverse && strcmp(c.routes[i].suffix, c.suffix) != 0) domains[n++] = c.routes[i].suffix;
		}
		if (c.nservers) domains[n++] = "";
	}
	E.dns_on = n > 0;
	plat_dns(domains, n, QUAD100);
}

// ---- Packets from the phone and from peers

static void tun_input(void) {
	uint8_t b[2048];
	ssize_t n;
	for (int i = 0; i < 64 && (n = plat_tun_read(E.tun, b, sizeof b)) > 0; i++) {
		if (n < 20 || b[0] >> 4 != 4) continue;
		uint32_t dst = get32be(b + 16);
		size_t head = (size_t)(b[0] & 15) * 4;
		if (dst == QUAD100) {
			bool whole = (get16be(b + 6) & 0x3fff) == 0;
			if (b[9] == 17 && whole && (size_t)n > head + 8 && get16be(b + head + 2) == 53)
				dns_question(get32be(b + 12), get16be(b + head), b + head + 8, (size_t)n - head - 8);
			continue;
		}
		if (dst == E.ip) { plat_tun_write(E.tun, b, (size_t)n); continue; }   // iOS sends even these here
		struct peer *p = peer_by_ip(dst);
		if (!p) continue;
		p->last_active = now_ms();
		filter_sent(b, (size_t)n);
		wg_send(&p->wg, b, (size_t)n);
	}
}

void wg_deliver(struct wg_peer *w, uint8_t *ip, size_t n) {
	struct peer *p = (struct peer *)w;
	bool theirs = false;
	if (n < 20 || ip[0] >> 4 != 4 || get16be(ip + 2) < 20 || get16be(ip + 2) > n || E.tun < 0) return;
	n = get16be(ip + 2);              // the rest is padding
	for (int i = 0; i < p->nips; i++) theirs |= p->ips[i] == get32be(ip + 12);
	if (!theirs || get32be(ip + 16) != E.ip) return;
	if (!filter_allows(E.shields ? NULL : E.filter, ip, n)) return;
	p->last_active = now_ms();
	plat_tun_write(E.tun, ip, n);
}

static void disco_input(const uint8_t *d, size_t n, uint32_t ip, uint16_t port, int region) {
	uint8_t m[2048];
	key32 from;
	struct peer *p = NULL;
	if (n < 38 + BOX_OVERHEAD + 2 || n > sizeof m) return;
	memcpy(from.b, d + 6, 32);
	for (int i = 0; i < E.npeers && !p; i++) if (E.peers[i] && key_equal(&E.peers[i]->disco, &from)) p = E.peers[i];
	if (!p || !disco_ready(p) || !box_open(m, d + 38, n - 38, p->disco_shared)) return;
	n -= 38 + BOX_OVERHEAD;
	uint64_t now = now_ms();

	if (m[0] == 1 && n >= 14) {       // ping
		uint8_t r[2 + 12 + 18] = {2, 0};
		if (n >= 46 && memcmp(m + 14, p->wg.pub.b, 32) != 0) return;
		memcpy(r + 2, m + 2, 12);
		put_addr(r + 14, port ? ip : 0x7f030328, port ? port : (uint16_t)region);
		disco_send(p, ip, port, r, sizeof r);
		if (!port) return;
		struct endpoint *e = add_endpoint(p, ip, port);
		if (!direct(p) && (!e->last_ping || now - e->last_ping > 1000)) {
			e->last_ping = now;
			disco_ping(p, ip, port);
		}
	} else if (m[0] == 2 && n >= 14) {   // pong
		for (int i = 0; i < 256; i++) {
			struct ping *g = &E.pings[i];
			if (!g->at || g->slot != p->wg.slot || memcmp(g->tx, m + 2, 12) != 0) continue;
			int rtt = (int)(now - g->at);
			p->pongs++;
			p->pong_rtt = rtt;
			p->pong_ip = g->ip;
			p->pong_port = g->port;
			g->at = 0;
			if (!g->port) return;     // the relay works, which doesn't change the path
			bool same = p->best_ip == g->ip && p->best_port == g->port;
			if (!same && direct(p) && rtt + 1 >= p->best_rtt * 9 / 10) return;
			if (!same) {
				char a[16];
				log_line("%s: direct path through %s:%u, %d ms", p->name, ip4_format(g->ip, a), g->port, rtt);
			}
			p->best_ip = g->ip;
			p->best_port = g->port;
			p->best_rtt = rtt;
			p->best_until = now + TRUST_MS;
			return;
		}
	} else if (m[0] == 3 && !port) {     // the peer lists its addresses, and wants pings
		for (size_t at = 2; at + 18 <= n; at += 18)
			if (memcmp(m + at, "\0\0\0\0\0\0\0\0\0\0\xff\xff", 12) == 0) add_endpoint(p, get32be(m + at + 12), get16be(m + at + 16));
		ping_endpoints(p);
	}
}

static bool is_disco(const uint8_t *d, size_t n) { return n >= 62 && memcmp(d, "TS\xf0\x9f\x92\xac", 6) == 0; }

void derp_received(int region, const key32 *from, uint8_t *d, size_t n) {
	lock();
	struct peer *p = (struct peer *)wg_find_key(from);
	if (p && !p->derp) p->derp = region;
	if (is_disco(d, n)) disco_input(d, n, 0, 0, region);
	else if (p && (p = (struct peer *)wg_input(d, n))) p->rx += n;
	unlock();
}

// ---- Our own addresses: STUN, and choosing a relay

static uint32_t crc32(const uint8_t *p, size_t n) {
	uint32_t c = ~0u;
	while (n--) {
		c ^= *p++;
		for (int i = 0; i < 8; i++) c = c >> 1 ^ (c & 1 ? 0xedb88320u : 0);
	}
	return ~c;
}

static void stun_send(struct region *r) {
	uint8_t m[40] = {0, 1, 0, 20, 0x21, 0x12, 0xa4, 0x42};
	memcpy(m + 8, r->tx, 12);
	memcpy(m + 20, "\x80\x22\x00\x08tailnode", 12);     // Tailscale's servers only answer this name
	put16be(m + 32, 0x8028);
	put16be(m + 34, 4);
	put32be(m + 36, crc32(m, 32) ^ 0x5354554e);
	r->sent = now_ms();
	r->tries++;
	udp_send(r->stun_ip, r->stun_port, m, sizeof m);
}

static void stun_begin(bool full) {
	uint64_t now = now_ms();
	if (E.udp < 0 || !E.nregions || (E.stun_running && (E.stun_full || !full))) return;
	int others = 0;
	for (int i = 0; i < E.nregions; i++) {
		struct region *r = &E.regions[i];
		// A quick check asks our own relay and one more, which shows whether the router is awkward.
		r->probing = r->stun_ip && (full || r->id == E.home || others++ == 0);
		if (!r->probing) continue;
		random_bytes(r->tx, 12);
		r->tries = 0;
		r->rtt = -1;
		stun_send(r);
	}
	E.stun_running = true;
	E.stun_full = full;
	E.stun_start = now;
	E.stun_next = now + STUN_MS;
	E.stun_ok = E.nat_varies = false;
}

static int list_addresses(struct my_endpoint *out, int max, uint32_t *signature) {
	struct ifaddrs *list = NULL;
	int n = 0;
	uint32_t sum = 0;
	if (getifaddrs(&list) != 0) return 0;
	for (struct ifaddrs *a = list; a; a = a->ifa_next) {
		if (!a->ifa_addr || a->ifa_addr->sa_family != AF_INET || (a->ifa_flags & IFF_LOOPBACK) || !(a->ifa_flags & IFF_UP)) continue;
		if (strncmp(a->ifa_name, "utun", 4) == 0) continue;
		uint32_t ip = ntohl(((struct sockaddr_in *)(void *)a->ifa_addr)->sin_addr.s_addr);
		if (ip >> 16 == 0xa9fe || ip == 0) continue;      // 169.254: no real network
		sum = sum * 31 + ip;
		if (n < max) out[n++] = (struct my_endpoint){ip, E.port, 1};
	}
	freeifaddrs(list);
	if (signature) *signature = sum;
	return n;
}

static void refresh_mine(void) {
	struct my_endpoint m[16];
	memset(m, 0, sizeof m);
	int n = list_addresses(m, 15, NULL);
	bool have = false;
	for (int i = 0; i < n; i++) have |= m[i].ip == E.mapped_ip && m[i].port == E.mapped_port;
	if (E.mapped_ip && !have) m[n++] = (struct my_endpoint){E.mapped_ip, E.mapped_port, 2};
	if (n == E.nmine && memcmp(m, E.mine, sizeof m) == 0) return;
	memcpy(E.mine, m, sizeof m);
	E.nmine = n;
	control_poke();
}

static void set_home(int id) {
	if (id == E.home || !id) return;
	E.home = id;
	derp_set_home(id);
	struct state *s = state_lock();
	s->derp = id;
	state_unlock_save();
	control_poke();
}

static void stun_finish(void) {
	struct region *best = NULL, *cur = NULL;
	E.stun_running = false;
	for (int i = 0; i < E.nregions; i++) {
		struct region *r = &E.regions[i];
		if (r->id == E.home) cur = r;
		if (!r->avoid && r->rtt >= 0 && (!best || r->rtt < best->rtt)) best = r;
	}
	if (!E.stun_ok) {
		E.mapped_ip = 0;
		if (!E.home && E.nregions) {   // UDP is blocked, so any relay will have to do
			best = &E.regions[0];
			for (int i = 1; i < E.nregions; i++) if (E.regions[i].id < best->id) best = &E.regions[i];
			set_home(best->id);
		}
	} else if (E.stun_full && best && (!cur || cur->rtt < 0 || best->rtt < cur->rtt * 2 / 3)) {
		set_home(best->id);            // only move for a clear improvement
	}
	refresh_mine();
}

static void stun_input(const uint8_t *m, size_t n) {
	for (int i = 0; i < E.nregions; i++) {
		struct region *r = &E.regions[i];
		if (!r->probing || r->rtt >= 0 || memcmp(m + 8, r->tx, 12) != 0) continue;
		r->rtt = (int)(now_ms() - r->sent);
		for (size_t at = 20; at + 4 <= n;) {
			uint16_t type = get16be(m + at), len = get16be(m + at + 2);
			if ((type == 0x0020 || type == 0x8020) && len >= 8 && at + 12 <= n && m[at + 5] == 1) {
				uint16_t port = get16be(m + at + 6) ^ 0x2112;
				uint32_t ip = get32be(m + at + 8) ^ 0x2112a442;
				if (E.stun_ok && (ip != E.mapped_ip || port != E.mapped_port)) E.nat_varies = true;
				if (!E.stun_ok) {
					E.mapped_ip = ip;
					E.mapped_port = port;
					E.stun_ok = true;
					refresh_mine();
				}
				return;
			}
			at += 4u + ((len + 3u) & ~3u);
		}
		return;
	}
}

static void stun_step(uint64_t now) {
	bool waiting = false;
	for (int i = 0; i < E.nregions; i++) {
		struct region *r = &E.regions[i];
		if (!r->probing || r->rtt >= 0) continue;
		waiting = true;
		if (r->tries < 3 && now - r->sent > 400) stun_send(r);
	}
	if (!waiting || now - E.stun_start > 2500) stun_finish();
}

static void udp_input(void) {
	uint8_t b[2048];
	struct sockaddr_in from;
	socklen_t len = sizeof from;
	ssize_t n;
	for (int i = 0; i < 64 && (n = recvfrom(E.udp, b, sizeof b, 0, (struct sockaddr *)&from, &len)) >= 0; i++, len = sizeof from) {
		uint32_t ip = ntohl(from.sin_addr.s_addr);
		uint16_t port = ntohs(from.sin_port);
		if (n >= 20 && b[0] == 1 && b[1] == 1 && get32be(b + 4) == 0x2112a442) stun_input(b, (size_t)n);
		else if (is_disco(b, (size_t)n)) disco_input(b, (size_t)n, ip, port, 0);
		else {
			struct peer *p = (struct peer *)wg_input(b, (size_t)n);
			if (p) p->rx += (uint64_t)n;
		}
	}
}

// ---- Sockets and network changes

static int open_udp(uint16_t port) {
	int fd = socket(AF_INET, SOCK_DGRAM, 0), size = 512 * 1024;
	struct sockaddr_in a = {.sin_len = sizeof a, .sin_family = AF_INET, .sin_port = htons(port)};
	if (fd < 0) return -1;
	setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, sizeof size);
	if (!set_nonblocking(fd) || (bind(fd, (struct sockaddr *)&a, sizeof a) != 0 && (a.sin_port = 0, bind(fd, (struct sockaddr *)&a, sizeof a) != 0))) {
		close(fd);
		return -1;
	}
	return fd;
}

static void bind_udp(void) {
	struct sockaddr_in a;
	socklen_t n = sizeof a;
	if (E.udp >= 0) close(E.udp);
	E.udp = open_udp(state_get().port);
	if (E.udp >= 0 && getsockname(E.udp, (struct sockaddr *)&a, &n) == 0) E.port = ntohs(a.sin_port);
	else log_line("can't open a UDP port: %s", strerror(errno));
}

static void network_changed(const char *why) {
	log_line("network: %s", why);
	bind_udp();
	E.mapped_ip = 0;
	E.stun_running = false;
	for (int i = 0; i < E.npeers; i++) {
		struct peer *p = E.peers[i];
		if (!p) continue;
		p->best_port = 0;
		p->last_discover = 0;
	}
	refresh_mine();
	dns_rebuild();                 // in case configd restarted
	derp_reconnect();
	control_reconnect();
	stun_begin(true);
}

static void tear_down(void) {      // only on the engine's thread, which polls these files
	plat_dns(NULL, 0, 0);
	while (E.npeers) if (E.peers[E.npeers - 1]) peer_free(E.peers[E.npeers - 1]); else E.npeers--;
	if (E.tun >= 0) close(E.tun);
	if (E.udp >= 0) close(E.udp);
	if (E.dns >= 0) close(E.dns);
	E.tun = E.udp = E.dns = -1;
	E.ip = 0;
	E.name[0] = 0;
	E.key_expiry = 0;
	E.home = E.nmine = 0;
	E.mapped_ip = 0;
	E.stun_running = E.dns_on = false;
	filter_free(E.filter);
	E.filter = NULL;
	cJSON_Delete(E.filters);
	cJSON_Delete(E.dns_json);
	E.filters = E.dns_json = NULL;
	dns_config_free(&E.dnsc);
	free(E.regions);
	E.regions = NULL;
	E.nregions = 0;
	memset(E.questions, 0, sizeof E.questions);
	memset(E.pings, 0, sizeof E.pings);
	derp_set_home(0);
	derp_stop();
}

// ---- The engine's thread

static bool tick(uint64_t now) {   // true if something needs another tick soon
	bool busy = E.stun_running, active = false;
	if (E.stun_running) stun_step(now);
	for (int i = 0; i < E.npeers; i++) {
		struct peer *p = E.peers[i];
		if (!p) continue;
		wg_tick(&p->wg);
		busy |= wg_busy(&p->wg);
		if (!p->last_active || now - p->last_active > ACTIVE_MS) continue;
		active = busy = true;
		if (p->best_port && now - p->last_heartbeat >= HEARTBEAT_MS) {
			p->last_heartbeat = now;
			disco_ping(p, p->best_ip, p->best_port);
		}
		if (direct(p) && now - p->last_upgrade > UPGRADE_MS) {   // look for a better way
			p->last_upgrade = now;
			ping_endpoints(p);
		}
	}
	// Keeps the router's port open while it matters. Idle, this leaves the radio asleep.
	if (active && !E.stun_running && now > E.stun_next) stun_begin(false);
	for (int i = 0; i < 64; i++) if (E.questions[i].used && now - E.questions[i].at > 8000) E.questions[i].used = false;
	return busy;
}

static void check_network(uint64_t now) {
	uint32_t sig;
	struct my_endpoint m[1];
	E.net_check = 0;
	if (!list_addresses(m, 1, &sig) || sig == E.net_signature) return;   // offline, or nothing new
	bool first = !E.net_signature;
	E.net_signature = sig;
	if (!first) network_changed("the address changed");
	(void)now;
}

static void *engine_main(void *arg) {
	(void)arg;
	bool busy = true;
	for (;;) {
		lock();
		struct pollfd p[5] = {{.fd = E.wake.rd, .events = POLLIN}, {.fd = E.tun, .events = POLLIN}, {.fd = E.udp, .events = POLLIN},
		                      {.fd = E.dns, .events = POLLIN}, {.fd = E.route, .events = POLLIN}};
		unlock();
		for (int i = 0; i < 5; i++) p[i].revents = 0;
		poll(p, 5, busy || E.net_check ? 250 : 15000);

		lock();
		uint64_t now = now_ms(), awake = awake_ms();
		if (p[0].revents) wake_drain(&E.wake);
		if (E.down_asked) {
			tear_down();
			E.down_asked = false;
			pthread_cond_broadcast(&E.down_done);
			unlock();
			continue;
		}
		if (p[4].revents) {
			char b[2048];
			while (read(E.route, b, sizeof b) > 0) {}
			if (!E.net_check) E.net_check = now + 700;
		}
		if (E.ip) {
			// Time that passed without the CPU was sleep. Connections rarely survive it.
			if (E.last_now && now - E.last_now > awake - E.last_awake + 20000) network_changed("woke up");
			else if (E.net_check && now >= E.net_check) check_network(now);
			if (p[1].revents) tun_input();
			if (p[2].revents) udp_input();
			if (p[3].revents) dns_input();
			if (now - E.last_tick >= 200) { E.last_tick = now; busy = tick(now); }
		} else {
			busy = false;
			E.net_check = 0;
		}
		E.last_now = now;
		E.last_awake = awake;
		unlock();
	}
	return NULL;
}

bool engine_init(void) {
	pthread_t t;
	if (!wake_init(&E.wake)) return false;
	key_generate(&E.disco_priv, &E.disco_pub);
	E.route = socket(PF_ROUTE, SOCK_RAW, 0);
	if (E.route >= 0) set_nonblocking(E.route);
	return pthread_create(&t, NULL, engine_main, NULL) == 0;
}

// ---- What the control server says

void engine_set_key(const key32 *priv) {
	lock();
	derp_set_key(priv);
	if (key_equal(&E.node_priv, priv)) { unlock(); return; }
	E.node_priv = *priv;
	key_public(priv, &E.node_pub);
	wg_set_key(priv);
	derp_reconnect();
	// Sessions belong to the old key.
	for (int i = 0; i < E.npeers; i++) {
		if (!E.peers[i]) continue;
		key32 pub = E.peers[i]->wg.pub;
		wg_peer_reset(&E.peers[i]->wg);
		wg_peer_init(&E.peers[i]->wg, (uint32_t)i, &pub);
	}
	unlock();
}

void engine_get_disco(key32 *pub) { *pub = E.disco_pub; }

static const cJSON *get(const cJSON *j, const char *key) { return cJSON_GetObjectItemCaseSensitive(j, key); }
static const char *text(const cJSON *j, const char *key) { const char *s = cJSON_GetStringValue(get(j, key)); return s ? s : ""; }

static int read_ips(const cJSON *list, uint32_t out[4]) {   // "100.64.0.1/32"
	const cJSON *e;
	int n = 0;
	cJSON_ArrayForEach(e, list) {
		char s[32];
		if (!cJSON_IsString(e) || strlen(e->valuestring) >= sizeof s) continue;
		strcpy(s, e->valuestring);
		char *slash = strchr(s, '/');
		if (slash) { if (strcmp(slash, "/32") != 0) continue; *slash = 0; }
		if (n < 4 && ip4_parse(s, &out[n])) n++;
	}
	return n;
}

static int read_derp(const cJSON *node) {
	const cJSON *home = get(node, "HomeDERP");
	int id = 0;
	if (cJSON_IsNumber(home)) return home->valueint;
	sscanf(text(node, "DERP"), "127.3.3.40:%d", &id);
	return id;
}

static void read_endpoints(struct peer *p, const cJSON *list) {
	const cJSON *e;
	uint32_t ip;
	uint16_t port;
	p->neps = 0;
	cJSON_ArrayForEach(e, list) if (ip4_parse_port(cJSON_GetStringValue(e), &ip, &port)) add_endpoint(p, ip, port);
}

static void set_disco(struct peer *p, const key32 *k) {
	if (key_equal(&p->disco, k)) return;
	p->disco = *k;                    // the peer restarted, so what we knew of its path is old
	p->disco_ready = false;
	p->best_port = 0;
	p->last_discover = 0;
}

static void set_node_key(struct peer *p, const key32 *k) {
	if (key_equal(&p->wg.pub, k)) return;
	uint32_t slot = p->wg.slot;
	wg_peer_reset(&p->wg);
	wg_peer_init(&p->wg, slot, k);
}

static void apply_peer(const cJSON *j) {
	int64_t id = (int64_t)cJSON_GetNumberValue(get(j, "ID"));
	key32 key, disco = {{0}};
	uint32_t ips[4] = {0};
	if (!cJSON_IsNumber(get(j, "ID")) || !key_parse(text(j, "Key"), "nodekey:", &key)) return;
	key_parse(text(j, "DiscoKey"), "discokey:", &disco);
	struct peer *p = peer_by_id(id);
	if (!p) {
		int slot = 0;
		while (slot < MAX_PEERS && E.peers[slot]) slot++;
		if (slot == MAX_PEERS || !(p = calloc(1, sizeof *p))) return;
		wg_peer_init(&p->wg, (uint32_t)slot, &key);
		p->id = id;
		E.peers[slot] = p;
		if (slot >= E.npeers) E.npeers = slot + 1;
	}
	set_node_key(p, &key);
	set_disco(p, &disco);
	dns_clean_name(text(j, "Name"), p->name);
	snprintf(p->os, sizeof p->os, "%s", text(get(j, "Hostinfo"), "OS"));
	p->derp = read_derp(j);
	p->online = cJSON_IsTrue(get(j, "Online"));
	p->mark = true;
	read_endpoints(p, get(j, "Endpoints"));
	int n = read_ips(get(j, "Addresses"), ips);
	if (n != p->nips || memcmp(ips, p->ips, sizeof ips) != 0) {
		for (int i = 0; i < p->nips; i++) plat_route(E.tun_name, p->ips[i], false);
		memcpy(p->ips, ips, sizeof ips);
		p->nips = n;
		for (int i = 0; i < n && E.tun >= 0; i++) plat_route(E.tun_name, ips[i], true);
	}
}

static void apply_patch(const cJSON *j) {
	struct peer *p = peer_by_id((int64_t)cJSON_GetNumberValue(get(j, "NodeID")));
	key32 k;
	if (!p) return;
	if (cJSON_IsNumber(get(j, "DERPRegion"))) p->derp = get(j, "DERPRegion")->valueint;
	if (get(j, "Endpoints")) read_endpoints(p, get(j, "Endpoints"));
	if (key_parse(text(j, "Key"), "nodekey:", &k)) set_node_key(p, &k);
	if (key_parse(text(j, "DiscoKey"), "discokey:", &k)) set_disco(p, &k);
	if (cJSON_IsBool(get(j, "Online"))) p->online = cJSON_IsTrue(get(j, "Online"));
}

static void apply_derp_map(const cJSON *map) {
	const cJSON *list = get(map, "Regions"), *e, *node;
	int count = cJSON_GetArraySize(list);
	if (!count) return;                // only other details changed
	struct region *r = calloc((size_t)count, sizeof *r);
	if (!r) return;
	int n = 0;
	cJSON_ArrayForEach(e, list) {
		const cJSON *nodes = get(e, "Nodes");
		struct derp_node server = {.port = 0};
		if (!cJSON_IsNumber(get(e, "RegionID"))) continue;
		r[n] = (struct region){.id = get(e, "RegionID")->valueint, .rtt = -1};
		r[n].avoid = cJSON_IsTrue(get(e, "Avoid")) || cJSON_IsTrue(get(e, "NoMeasureNoHome"));
		snprintf(r[n].code, sizeof r[n].code, "%s", text(e, "RegionCode"));
		cJSON_ArrayForEach(node, nodes) {
			const cJSON *stun = get(node, "STUNPort"), *port = get(node, "DERPPort");
			int sp = cJSON_IsNumber(stun) ? stun->valueint : 0;
			uint32_t ip;
			if (!r[n].stun_ip && sp >= 0 && ip4_parse(text(node, "IPv4"), &ip)) {
				r[n].stun_ip = ip;
				r[n].stun_port = sp ? (uint16_t)sp : 3478;
			}
			if (server.port || cJSON_IsTrue(get(node, "STUNOnly"))) continue;
			snprintf(server.host, sizeof server.host, "%s", text(node, "HostName"));
			snprintf(server.ip, sizeof server.ip, "%s", ip4_parse(text(node, "IPv4"), &ip) ? text(node, "IPv4") : "");
			server.port = cJSON_IsNumber(port) && port->valueint ? port->valueint : 443;
		}
		if (!server.port) continue;
		derp_region(r[n].id, &server);
		n++;
	}
	free(E.regions);
	E.regions = r;
	E.nregions = n;
	E.stun_running = false;
	int last = E.home ? E.home : state_get().derp;
	E.home = 0;
	for (int i = 0; i < n; i++) if (r[i].id == last) set_home(last);
	stun_begin(true);
}

static void apply_filters(const cJSON *map) {
	const cJSON *whole = get(map, "PacketFilter"), *parts = get(map, "PacketFilters"), *e, *rule;
	if (!whole && !parts) return;
	if (!E.filters) E.filters = cJSON_CreateObject();
	if (whole) {
		cJSON_DeleteItemFromObjectCaseSensitive(E.filters, "base");
		cJSON_AddItemToObject(E.filters, "base", cJSON_Duplicate(whole, true));
	}
	cJSON_ArrayForEach(e, parts) {
		if (strcmp(e->string, "*") == 0 && cJSON_IsNull(e)) {   // clears everything before it
			cJSON_Delete(E.filters);
			E.filters = cJSON_CreateObject();
			continue;
		}
		cJSON_DeleteItemFromObjectCaseSensitive(E.filters, e->string);
		if (cJSON_IsArray(e)) cJSON_AddItemToObject(E.filters, e->string, cJSON_Duplicate(e, true));
	}
	cJSON *all = cJSON_CreateArray();
	cJSON_ArrayForEach(e, E.filters) cJSON_ArrayForEach(rule, e) cJSON_AddItemReferenceToArray(all, (cJSON *)(uintptr_t)rule);
	filter_free(E.filter);
	E.filter = filter_parse(all);
	cJSON_Delete(all);
}

static void apply_self(const cJSON *node) {
	uint32_t ips[4] = {0};
	struct tm tm = {0};
	if (!read_ips(get(node, "Addresses"), ips)) return;
	dns_clean_name(text(node, "Name"), E.name);
	E.key_expiry = 0;
	if (strptime(text(node, "KeyExpiry"), "%Y-%m-%dT%H:%M:%S", &tm) && tm.tm_year > 70) E.key_expiry = (uint64_t)timegm(&tm);
	if (E.ip == ips[0]) return;
	if (E.tun < 0) {
		E.tun = plat_tun_open(E.tun_name);
		if (E.tun < 0) { log_line("can't open a tunnel: %s", strerror(errno)); return; }
		set_nonblocking(E.tun);
	}
	if (!plat_tun_address(E.tun_name, ips[0], MTU)) log_line("can't set up %s: %s", E.tun_name, strerror(errno));
	if (E.udp < 0) bind_udp();
	if (E.dns < 0) E.dns = open_udp(0);
	E.ip = ips[0];
	E.net_signature = 0;
	struct my_endpoint m[1];
	list_addresses(m, 1, &E.net_signature);
	plat_route(E.tun_name, QUAD100, true);
	for (int i = 0; i < E.npeers; i++) for (int k = 0; E.peers[i] && k < E.peers[i]->nips; k++) plat_route(E.tun_name, E.peers[i]->ips[k], true);
	char a[16];
	log_line("up: %s is %s on %s", E.name, ip4_format(E.ip, a), E.tun_name);
	refresh_mine();
}

void engine_apply_map(const cJSON *map) {
	const cJSON *e, *peers = get(map, "Peers");
	lock();
	if (get(map, "Node")) apply_self(get(map, "Node"));
	if (get(map, "DERPMap")) apply_derp_map(get(map, "DERPMap"));
	if (cJSON_GetArraySize(peers)) {   // the whole list, so anyone missing is gone
		for (int i = 0; i < E.npeers; i++) if (E.peers[i]) E.peers[i]->mark = false;
		cJSON_ArrayForEach(e, peers) apply_peer(e);
		for (int i = E.npeers - 1; i >= 0; i--) if (i < E.npeers && E.peers[i] && !E.peers[i]->mark) peer_free(E.peers[i]);
	}
	cJSON_ArrayForEach(e, get(map, "PeersChanged")) apply_peer(e);
	cJSON_ArrayForEach(e, get(map, "PeersRemoved")) {
		struct peer *p = peer_by_id((int64_t)cJSON_GetNumberValue(e));
		if (p) peer_free(p);
	}
	cJSON_ArrayForEach(e, get(map, "PeersChangedPatch")) apply_patch(e);
	cJSON_ArrayForEach(e, get(map, "OnlineChange")) {
		struct peer *p = peer_by_id(strtoll(e->string, NULL, 10));
		if (p) p->online = cJSON_IsTrue(e);
	}
	apply_filters(map);
	if (cJSON_IsObject(get(map, "DNSConfig"))) {
		cJSON_Delete(E.dns_json);
		E.dns_json = cJSON_Duplicate(get(map, "DNSConfig"), true);
	}
	if (get(map, "Node") || peers || get(map, "PeersChanged") || get(map, "PeersRemoved") || get(map, "DNSConfig")) dns_rebuild();
	unlock();
	wake_signal(&E.wake);
}

void engine_options(bool dns, bool shields) {
	lock();
	E.shields = shields;
	if (E.want_dns != dns) { E.want_dns = dns; dns_rebuild(); }
	unlock();
}

void engine_down(void) {
	lock();
	E.down_asked = true;
	wake_signal(&E.wake);
	while (E.down_asked) pthread_cond_wait(&E.down_done, &E.mu);
	unlock();
}

void derp_changed(void) { plat_status(-1); }

uint64_t engine_key_expiry(void) { lock(); uint64_t t = E.key_expiry; unlock(); return t; }

void engine_fill_request(cJSON *request, cJSON *hostinfo) {
	lock();
	cJSON *eps = cJSON_AddArrayToObject(request, "Endpoints"), *types = cJSON_AddArrayToObject(request, "EndpointTypes");
	for (int i = 0; i < E.nmine; i++) {
		char a[16], s[24];
		snprintf(s, sizeof s, "%s:%u", ip4_format(E.mine[i].ip, a), E.mine[i].port);
		cJSON_AddItemToArray(eps, cJSON_CreateString(s));
		cJSON_AddItemToArray(types, cJSON_CreateNumber(E.mine[i].type));
	}
	cJSON *net = cJSON_AddObjectToObject(hostinfo, "NetInfo");
	if (E.home) cJSON_AddNumberToObject(net, "PreferredDERP", E.home);
	cJSON_AddBoolToObject(net, "WorkingUDP", E.mapped_ip != 0);
	if (E.mapped_ip) cJSON_AddBoolToObject(net, "MappingVariesByDestIP", E.nat_varies);
	unlock();
}

// ---- Status

static const char *region_code(int id) {
	for (int i = 0; i < E.nregions; i++) if (E.regions[i].id == id) return E.regions[i].code;
	return "";
}

static void first_label(const char *name, char out[64]) {
	size_t n = strcspn(name, ".");
	if (n > 63) n = 63;
	memcpy(out, name, n);
	out[n] = 0;
}

static void describe_path(const struct peer *p, char out[64]) {
	char a[16];
	if (direct(p)) snprintf(out, 64, "direct %s:%u", ip4_format(p->best_ip, a), p->best_port);
	else snprintf(out, 64, "relay %s", region_code(p->derp));
}

void engine_status(cJSON *out) {
	char a[16], s[64];
	uint64_t now = now_ms();
	lock();
	if (E.ip) {
		first_label(E.name, s);
		cJSON_AddStringToObject(out, "ip", ip4_format(E.ip, a));
		cJSON_AddStringToObject(out, "name", s);
		cJSON_AddStringToObject(out, "full_name", E.name);
		cJSON_AddBoolToObject(out, "magic_dns", E.dnsc.suffix[0] != 0);     // on in the admin console
		cJSON_AddBoolToObject(out, "dns_active", E.dns_on);
		cJSON_AddStringToObject(out, "relay", region_code(E.home));
		cJSON_AddBoolToObject(out, "relay_up", derp_connected(E.home));
		cJSON_AddBoolToObject(out, "udp", E.mapped_ip != 0);
	}
	cJSON *peers = cJSON_AddArrayToObject(out, "peers");
	for (int i = 0; i < E.npeers; i++) {
		struct peer *p = E.peers[i];
		if (!p || !p->nips) continue;
		cJSON *j = cJSON_CreateObject();
		first_label(p->name, s);
		cJSON_AddStringToObject(j, "name", s);
		cJSON_AddStringToObject(j, "full_name", p->name);
		cJSON_AddStringToObject(j, "ip", ip4_format(p->ips[0], a));
		cJSON_AddStringToObject(j, "os", p->os);
		cJSON_AddBoolToObject(j, "online", p->online);
		if (p->last_active && now - p->last_active < ACTIVE_MS) {
			describe_path(p, s);
			cJSON_AddStringToObject(j, "path", s);
		}
		cJSON_AddNumberToObject(j, "rx", (double)p->rx);
		cJSON_AddNumberToObject(j, "tx", (double)p->tx);
		if (p->wg.last_handshake) cJSON_AddNumberToObject(j, "handshake", (double)((now - p->wg.last_handshake) / 1000));
		cJSON_AddItemToArray(peers, j);
	}
	unlock();
}

double engine_ping(const char *who, char via[64], char err[160]) {
	char clean[254], label[64];
	uint32_t ip = 0;
	struct peer *p = NULL;
	dns_clean_name(who, clean);
	lock();
	if (ip4_parse(clean, &ip)) p = peer_by_ip(ip);
	for (int i = 0; i < E.npeers && !p; i++) {
		if (!E.peers[i]) continue;
		first_label(E.peers[i]->name, label);
		if (strcmp(label, clean) == 0 || strcmp(E.peers[i]->name, clean) == 0) p = E.peers[i];
	}
	if (!p) { unlock(); snprintf(err, 160, "There is no machine called %s.", who); return -1; }
	int64_t id = p->id;
	uint32_t before = p->pongs;
	int best = -1;
	p->last_active = now_ms();
	p->last_discover = 0;
	discover(p);
	disco_ping(p, 0, 0);
	unlock();
	wake_signal(&E.wake);
	uint64_t start = now_ms(), until = start + 5000;
	while (now_ms() < until) {
		usleep(20000);
		lock();
		p = peer_by_id(id);
		if (p && p->pongs != before) {
			before = p->pongs;
			best = p->pong_rtt;
			describe_path(p, via);
			if (direct(p)) { best = p->best_rtt; until = 0; }
			else if (until > now_ms() + 1500) until = now_ms() + 1500;   // a direct path may take a moment more
		}
		unlock();
		if (!p) break;
	}
	if (best < 0) snprintf(err, 160, "%s didn't answer.", who);
	return best;
}
