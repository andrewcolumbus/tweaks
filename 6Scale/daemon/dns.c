#include "dns.h"
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { A = 1, PTR = 12, AAAA = 28, ANY = 255 };
enum { OK = 0, SERVFAIL = 2, NXDOMAIN = 3, NOTIMP = 4 };
#define TTL 600

void dns_config_free(struct dns_config *c) {
	free(c->hosts);
	free(c->routes);
	memset(c, 0, sizeof *c);
}

void dns_clean_name(const char *in, char out[254]) {
	size_t n = 0;
	for (; in && in[n] && n < 253; n++) out[n] = (char)tolower((unsigned char)in[n]);
	if (n && out[n - 1] == '.') n--;
	out[n] = 0;
}

void dns_add_host(struct dns_config *c, const char *name, uint32_t ip) {
	struct dns_host *h = realloc(c->hosts, (size_t)(c->nhosts + 1) * sizeof *h);
	if (!h) return;
	c->hosts = h;
	dns_clean_name(name, h[c->nhosts].name);
	h[c->nhosts++].ip = ip;
}

static bool in_domain(const char *name, const char *domain) {
	size_t n = strlen(name), d = strlen(domain);
	if (!d || n < d || strcmp(name + n - d, domain) != 0) return false;
	return n == d || name[n - d - 1] == '.';
}

// Reads the question's name. Returns the offset after it, or 0 if it's malformed.
static size_t read_name(const uint8_t *q, size_t n, char out[254]) {
	size_t at = 12, len = 0;
	while (at < n && q[at]) {
		size_t part = q[at++];
		if (part > 63 || at + part > n || len + part + 1 > 253) return 0;
		if (len) out[len++] = '.';
		for (size_t i = 0; i < part; i++) {
			char ch = (char)tolower(q[at + i]);
			if (ch == 0) return 0;
			out[len++] = ch;
		}
		at += part;
	}
	out[len] = 0;
	return at < n ? at + 1 : 0;
}

static size_t put_name(uint8_t *out, const char *name) {
	size_t at = 0;
	while (*name) {
		size_t part = strcspn(name, ".");
		out[at++] = (uint8_t)part;
		memcpy(out + at, name, part);
		at += part;
		name += part + (name[part] == '.');
	}
	out[at++] = 0;
	return at;
}

int dns_answer(const struct dns_config *c, const uint8_t *q, size_t n, uint8_t out[DNS_REPLY_MAX], const uint32_t **servers, int *nservers) {
	char name[254], full[254];
	if (n < 17 || (q[2] & 0x80)) return -1;
	int rcode = OK, answers = 0;
	size_t end = get16be(q + 4) == 1 ? read_name(q, n, name) : 0;
	if (!end || end + 4 > n || end + 4 > DNS_REPLY_MAX) return -1;
	uint16_t type = get16be(q + end), class = get16be(q + end + 2);
	size_t at = end += 4;
	memcpy(out, q, end);

	if ((q[2] & 0x78) != 0 || class != 1) {
		rcode = NOTIMP;
	} else {
		// A short name, if the phone didn't add the domain itself.
		if (!strchr(name, '.') && c->suffix[0] && strlen(name) + strlen(c->suffix) < 252)
			snprintf(full, sizeof full, "%s.%s", name, c->suffix);
		else
			strcpy(full, name);
		bool known = false;
		unsigned a, b, d, e;
		int used = 0;
		if (type == PTR && sscanf(name, "%u.%u.%u.%u.in-addr.arpa%n", &a, &b, &d, &e, &used) == 4 && used > 0 && !name[used]) {
			uint32_t ip = (e & 255) << 24 | (d & 255) << 16 | (b & 255) << 8 | (a & 255);
			for (int i = 0; i < c->nhosts && !answers; i++) {
				if (c->hosts[i].ip != ip) continue;
				known = true;
				size_t len = strlen(c->hosts[i].name) + 2;
				if (at + 12 + len > DNS_REPLY_MAX) break;
				memcpy(out + at, "\xc0\x0c\x00\x0c\x00\x01\x00\x00", 8);
				put16be(out + at + 8, TTL);
				put16be(out + at + 10, (uint16_t)len);
				put_name(out + at + 12, c->hosts[i].name);
				at += 12 + len;
				answers++;
			}
		}
		for (int i = 0; i < c->nhosts; i++) {
			if (strcmp(c->hosts[i].name, full) != 0) continue;
			known = true;   // so AAAA gets an empty answer rather than "no such name"
			if ((type != A && type != ANY) || at + 16 > DNS_REPLY_MAX || answers >= 8) continue;
			memcpy(out + at, "\xc0\x0c\x00\x01\x00\x01\x00\x00", 8);
			put16be(out + at + 8, TTL);
			put16be(out + at + 10, 4);
			put32be(out + at + 12, c->hosts[i].ip);
			at += 16;
			answers++;
		}
		if (!known) {
			const struct dns_route *best = NULL;
			for (int i = 0; i < c->nroutes; i++)
				if (in_domain(full, c->routes[i].suffix) && (!best || strlen(c->routes[i].suffix) > strlen(best->suffix))) best = &c->routes[i];
			bool ours = in_domain(full, c->suffix) && (!best || strlen(best->suffix) <= strlen(c->suffix));
			if (ours || (best && !best->n)) {
				rcode = strcmp(full, ours ? c->suffix : best->suffix) == 0 ? OK : NXDOMAIN;
			} else {
				*servers = best ? best->servers : c->servers;
				*nservers = best ? best->n : c->nservers;
				if (*nservers) return 0;
				rcode = SERVFAIL;
			}
		}
	}
	out[2] = (uint8_t)(0x84 | (q[2] & 0x79));      // a reply, authoritative, same opcode and RD
	out[3] = (uint8_t)(0x80 | rcode);
	put16be(out + 6, (uint16_t)answers);
	memset(out + 8, 0, 4);
	return (int)at;
}
