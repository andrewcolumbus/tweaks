// MagicDNS: answers for the names in the tailnet. Other questions go to the tailnet's DNS servers.
#pragma once
#include "util.h"

#define DNS_SERVERS 4
#define DNS_REPLY_MAX 512

struct dns_host { char name[254]; uint32_t ip; };            // lower case, without the last dot
struct dns_route { char suffix[254]; uint32_t servers[DNS_SERVERS]; int n; };
struct dns_config {
	char suffix[254];                                        // the tailnet's own domain, or ""
	struct dns_host *hosts;
	int nhosts;
	struct dns_route *routes;
	int nroutes;
	uint32_t servers[DNS_SERVERS];                           // for everything else
	int nservers;
};

void dns_config_free(struct dns_config *c);
void dns_clean_name(const char *in, char out[254]);          // lower case, no last dot
void dns_add_host(struct dns_config *c, const char *name, uint32_t ip);

// Handles one question. Returns the reply's length, or 0 when it should go to the servers
// in *servers instead, or -1 to ignore it.
int dns_answer(const struct dns_config *c, const uint8_t *q, size_t n, uint8_t out[DNS_REPLY_MAX], const uint32_t **servers, int *nservers);
