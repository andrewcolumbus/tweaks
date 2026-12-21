// Stands in for the iOS parts of 6Scale, so the daemon can run on a Mac without touching its network.
// The tunnel is a Unix socket, and routes and DNS settings are written to files.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include "../6Scale/daemon/derp.h"
#include "../6Scale/daemon/engine.h"
#include "../6Scale/daemon/plat.h"

static struct sockaddr_un far_end;

static void in_dir(char out[104], const char *name) { snprintf(out, 104, "%s/%s", getenv("SIXSCALE_TEST_DIR"), name); }

int plat_tun_open(char name[16]) {
	struct sockaddr_un a = {.sun_family = AF_UNIX};
	int fd = socket(AF_UNIX, SOCK_DGRAM, 0);
	strcpy(name, "test0");
	derp_plain_http = getenv("SIXSCALE_DERP_HTTP") != NULL;
	if (getenv("SIXSCALE_DNS_PORT")) dns_port = (uint16_t)atoi(getenv("SIXSCALE_DNS_PORT"));
	in_dir(a.sun_path, "tun.daemon");
	far_end.sun_family = AF_UNIX;
	in_dir(far_end.sun_path, "tun.phone");
	unlink(a.sun_path);
	return bind(fd, (struct sockaddr *)&a, sizeof a) == 0 ? fd : -1;
}
bool plat_tun_address(const char *name, uint32_t ip, int mtu) { (void)name; (void)ip; (void)mtu; return true; }
ssize_t plat_tun_read(int fd, uint8_t *ip, size_t n) { return recv(fd, ip, n, 0); }
void plat_tun_write(int fd, const uint8_t *ip, size_t n) { sendto(fd, ip, n, 0, (struct sockaddr *)&far_end, sizeof far_end); }

static void note(const char *file, const char *mode, const char *line) {
	char path[104];
	in_dir(path, file);
	FILE *f = fopen(path, mode);
	if (f) { fputs(line, f); fclose(f); }
}
void plat_route(const char *name, uint32_t ip, bool add) {
	char a[16], line[64];
	(void)name;
	snprintf(line, sizeof line, "%s %s\n", add ? "add" : "del", ip4_format(ip, a));
	note("routes", "a", line);
}
void plat_dns(const char *const *domains, int n, uint32_t server) {
	char line[4096] = "";
	(void)server;
	for (int i = 0; i < n; i++) { strlcat(line, domains[i], sizeof line); strlcat(line, "\n", sizeof line); }
	note("dns", "w", line);
}
void plat_info(char model[32], char version[32]) { strcpy(model, "iPhone5,2"); strcpy(version, "6.1.4"); }
void plat_status(int state) { (void)state; }
