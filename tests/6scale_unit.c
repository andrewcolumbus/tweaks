// Checks 6Scale's own code against published test vectors and awkward input. Run by test_6scale.py.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../6Scale/daemon/crypt.h"
#include "../6Scale/daemon/dns.h"
#include "../6Scale/daemon/filter.h"
#include "../6Scale/daemon/h2.h"
#include "../6Scale/daemon/state.h"
#include "../6Scale/daemon/wg.h"

static int failures;
#define CHECK(x) do { if (!(x)) { printf("line %d: %s\n", __LINE__, #x); failures++; } } while (0)

static key32 hexkey(const char *s) { key32 k = {{0}}; CHECK(key_parse(s, "", &k)); return k; }

static void test_crypto(void) {
	// RFC 7748, section 6.1
	key32 a = hexkey("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"), pub;
	key32 b = hexkey("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb");
	key_public(&a, &pub);
	key32 want = hexkey("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a");
	CHECK(key_equal(&pub, &want));
	uint8_t secret[32], zero_out[32];
	key32 bpub;
	key_public(&b, &bpub);
	CHECK(dh(secret, &a, &bpub));
	want = hexkey("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");
	CHECK(memcmp(secret, want.b, 32) == 0);
	key32 zero = {{0}};
	CHECK(!dh(zero_out, &a, &zero));       // a key that gives away the secret must be refused

	// The shared key from NaCl's own tests (core1 and core2)
	uint8_t shared[32], box[200], open[200];
	box_shared(shared, &a, &bpub);
	want = hexkey("1b27556473e985d462cd51197a9a46c76009549eac6474f206c4ee0844f68389");
	CHECK(memcmp(shared, want.b, 32) == 0);
	// Sealed by Go's nacl/box, which Tailscale uses: 70 bytes counting up, with the same two keys.
	static const char sealed[] = "0102030405060708090a0b0c0d0e0f101112131415161718341617d011532062919199e6d814d7233d30bd5729d6cae4"
		"e1ed61d3b8a1a2e749a2617dfe9d8d234ff36b4707d9f0c0dc5f33d2b2c7972216aab96f742de6ba90a850a518e3e471"
		"6a57d04152caf227ec4794823a15";
	for (size_t i = 0; i < sizeof box && sealed[2 * i]; i++) { unsigned v; sscanf(sealed + 2 * i, "%2x", &v); box[i] = (uint8_t)v; }
	CHECK(strlen(sealed) == 2 * (70 + BOX_OVERHEAD) && box_open(open, box, 70 + BOX_OVERHEAD, shared));
	for (int i = 0; i < 70; i++) CHECK(open[i] == i);
	for (size_t n = 0; n < 150; n += 7) {  // crosses the 32 and 64 byte edges
		uint8_t msg[150];
		random_bytes(msg, sizeof msg);
		box_seal(box, msg, n, shared);
		CHECK(box_open(open, box, n + BOX_OVERHEAD, shared) && memcmp(open, msg, n) == 0);
		box[30] ^= 1;
		CHECK(!box_open(open, box, n + BOX_OVERHEAD, shared));
	}
	CHECK(!box_open(open, box, 39, shared));

	char b64[16];
	base64_encode((const uint8_t *)"foob", 4, b64);
	CHECK(strcmp(b64, "Zm9vYg==") == 0);
	uint32_t ip;
	uint16_t port;
	CHECK(ip4_parse_port("1.2.3.4:41641", &ip, &port) && ip == 0x01020304 && port == 41641);
	CHECK(!ip4_parse_port("[fd7a::1]:1", &ip, &port) && !ip4_parse_port("1.2.3.4", &ip, &port) && !ip4_parse_port("1.2.3.4:0", &ip, &port));
}

static void test_status(void) {
	CHECK(h2_parse_status((const uint8_t *)"\x88", 1) == 200);
	CHECK(h2_parse_status((const uint8_t *)"\x20\x88", 2) == 200);
	CHECK(h2_parse_status((const uint8_t *)"\x8d", 1) == 404);
	CHECK(h2_parse_status((const uint8_t *)"\x08\x03" "403", 5) == 403);
	CHECK(h2_parse_status((const uint8_t *)"\x48\x82\x68\x01", 4) == 401);   // Huffman: 011010 00000 00001
	CHECK(h2_parse_status((const uint8_t *)"\x48\x82\x68", 3) == -1);
	CHECK(h2_parse_status((const uint8_t *)"", 0) == -1);
}

// ---- Access rules

static size_t packet(uint8_t *p, const char *src, const char *dst, uint8_t proto, uint16_t sport, uint16_t dport, uint8_t flags) {
	uint32_t a = 0, b = 0;
	memset(p, 0, 60);
	ip4_parse(src, &a);
	ip4_parse(dst, &b);
	p[0] = 0x45;
	p[3] = 40;
	p[9] = proto;
	put32be(p + 12, a);
	put32be(p + 16, b);
	put16be(p + 20, sport);
	put16be(p + 22, dport);
	if (proto == 6) p[33] = flags;
	if (proto == 1) p[20] = flags;
	return 40;
}

static void test_filter(void) {
	cJSON *j = cJSON_Parse("[{\"SrcIPs\":[\"100.64.0.2\",\"100.64.1.0/24\",\"100.64.2.5-100.64.2.7\",\"cap:x\",\"fd7a::/48\"],"
		"\"DstPorts\":[{\"IP\":\"100.64.0.1/32\",\"Ports\":{\"First\":22,\"Last\":23}}]},"
		"{\"SrcIPs\":[\"*\"],\"IPProto\":[17],\"DstPorts\":[{\"IP\":\"*\",\"Ports\":{\"First\":5000,\"Last\":5000}}]},"
		"{\"SrcIPs\":[\"100.64.0.99\"],\"CapGrant\":[{\"Dsts\":[\"100.64.0.1/32\"]}]}]");
	struct filter *f = filter_parse(j);
	uint8_t p[60];
	const char *me = "100.64.0.1";
	const uint8_t SYN = 2, ACK = 0x10, SYNACK = 0x12;
	CHECK(filter_allows(f, p, packet(p, "100.64.0.2", me, 6, 999, 22, SYN)));
	CHECK(filter_allows(f, p, packet(p, "100.64.1.200", me, 6, 999, 23, SYN)));
	CHECK(filter_allows(f, p, packet(p, "100.64.2.6", me, 6, 999, 22, SYN)));
	CHECK(!filter_allows(f, p, packet(p, "100.64.2.8", me, 6, 999, 22, SYN)));
	CHECK(!filter_allows(f, p, packet(p, "100.64.0.2", me, 6, 999, 80, SYN)));
	CHECK(!filter_allows(f, p, packet(p, "100.64.0.3", me, 6, 999, 22, SYN)));
	CHECK(!filter_allows(f, p, packet(p, "100.64.0.99", me, 6, 999, 22, SYN)));      // a grant isn't network access
	CHECK(!filter_allows(f, p, packet(p, "100.64.0.3", me, 6, 999, 5000, SYN)));     // that rule is for UDP
	CHECK(filter_allows(f, p, packet(p, "100.64.0.3", me, 17, 999, 5000, 0)));
	CHECK(filter_allows(f, p, packet(p, "100.64.0.3", me, 6, 80, 999, SYNACK)));     // a reply
	CHECK(filter_allows(f, p, packet(p, "100.64.0.3", me, 6, 80, 999, ACK)));
	CHECK(filter_allows(f, p, packet(p, "100.64.0.2", me, 1, 0, 0, 8)));             // ping from someone allowed in
	CHECK(!filter_allows(f, p, packet(p, "100.64.0.3", me, 1, 0, 0, 8)));
	CHECK(filter_allows(f, p, packet(p, "100.64.0.3", me, 1, 0, 0, 0)));             // ping reply
	// UDP replies need a question first.
	CHECK(!filter_allows(f, p, packet(p, "100.64.0.3", me, 17, 53, 1234, 0)));
	filter_sent(p, packet(p, me, "100.64.0.3", 17, 1234, 53, 0));
	CHECK(filter_allows(f, p, packet(p, "100.64.0.3", me, 17, 53, 1234, 0)));
	CHECK(!filter_allows(f, p, packet(p, "100.64.0.4", me, 17, 53, 1234, 0)));
	// Without rules, only replies.
	CHECK(!filter_allows(NULL, p, packet(p, "100.64.0.2", me, 6, 999, 22, SYN)));
	CHECK(filter_allows(NULL, p, packet(p, "100.64.0.2", me, 6, 22, 999, SYNACK)));
	CHECK(!filter_allows(f, p, 10));
	filter_free(f);
	cJSON_Delete(j);
}

// ---- MagicDNS

static size_t question(uint8_t *q, const char *name, uint16_t type) {
	size_t at = 12;
	memset(q, 0, 12);
	q[0] = 0xab; q[1] = 0xcd; q[2] = 1; q[5] = 1;
	while (*name) {
		size_t n = strcspn(name, ".");
		q[at++] = (uint8_t)n;
		memcpy(q + at, name, n);
		at += n;
		name += n + (name[n] == '.');
	}
	q[at++] = 0;
	put16be(q + at, type);
	put16be(q + at + 2, 1);
	return at + 4;
}

static void test_dns(void) {
	struct dns_config c = {.suffix = "tail1.ts.net"};
	struct dns_route routes[2] = {{"ts.net", {0x01010101}, 1}, {"corp.example", {0}, 0}};
	uint8_t q[600], out[DNS_REPLY_MAX];
	const uint32_t *servers = NULL;
	int count = 0, n;
	c.routes = routes;
	c.nroutes = 2;
	dns_add_host(&c, "Mac-Mini.tail1.ts.net.", 0x64400002);
	dns_add_host(&c, "friend.tail2.ts.net", 0x64400003);
	dns_add_host(&c, "db.corp.example", 0x64400004);
#define ASK(name, type) (n = dns_answer(&c, q, question(q, name, type), out, &servers, &count))
	CHECK(ASK("mac-mini.tail1.ts.net", 1) > 0 && out[0] == 0xab && out[1] == 0xcd && (out[3] & 15) == 0 && out[7] == 1 && get32be(out + n - 4) == 0x64400002);
	CHECK(ASK("MAC-mini.Tail1.ts.NET", 1) > 0 && out[7] == 1);
	CHECK(ASK("mac-mini", 1) > 0 && out[7] == 1);
	CHECK(ASK("mac-mini.tail1.ts.net", 28) > 0 && (out[3] & 15) == 0 && out[7] == 0);    // no IPv6, but the name exists
	CHECK(ASK("nobody.tail1.ts.net", 1) > 0 && (out[3] & 15) == 3);
	CHECK(ASK("tail1.ts.net", 1) > 0 && (out[3] & 15) == 0 && out[7] == 0);
	CHECK(ASK("friend.tail2.ts.net", 1) > 0 && get32be(out + n - 4) == 0x64400003);
	CHECK(ASK("other.tail3.ts.net", 1) == 0 && count == 1 && servers[0] == 0x01010101);
	CHECK(ASK("db.corp.example", 1) > 0 && out[7] == 1);
	CHECK(ASK("none.corp.example", 1) > 0 && (out[3] & 15) == 3);
	CHECK(ASK("notcorp.example", 1) > 0 && (out[3] & 15) == 2);                          // nowhere to send it
	c.servers[0] = 0x08080808;
	c.nservers = 1;
	CHECK(ASK("example.com", 1) == 0 && servers[0] == 0x08080808);
	CHECK(ASK("2.0.64.100.in-addr.arpa", 12) > 0 && out[7] == 1);
	// Malformed questions are ignored.
	size_t whole = question(q, "mac-mini.tail1.ts.net", 1);
	for (size_t cut = 0; cut < whole; cut++) CHECK(dns_answer(&c, q, cut, out, &servers, &count) == -1);
	q[12] = 0xc0;
	CHECK(dns_answer(&c, q, whole, out, &servers, &count) == -1);
	for (int i = 0; i < 200000; i++) {
		size_t len = random_u32() % 64;
		random_bytes(q, len);
		if (len > 6) { q[2] = 1; q[4] = 0; q[5] = 1; }
		dns_answer(&c, q, len, out, &servers, &count);
	}
	free(c.hosts);
}

int main(void) {
	test_crypto();
	test_status();
	test_filter();
	test_dns();
	printf(failures ? "%d failed\n" : "ok\n", failures);
	return failures != 0;
}
