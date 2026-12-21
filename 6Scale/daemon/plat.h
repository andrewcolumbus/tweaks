// What differs between a real device (plat_ios.c) and the tests on a Mac (tests/plat_test.c).
#pragma once
#include "util.h"

int plat_tun_open(char name[16]);   // -1 on failure
bool plat_tun_address(const char *name, uint32_t ip, int mtu);
ssize_t plat_tun_read(int fd, uint8_t *ip, size_t n);
void plat_tun_write(int fd, const uint8_t *ip, size_t n);
void plat_route(const char *name, uint32_t ip, bool add);
// Sends these domains to server, and searches them for short names. "" means every name.
// n of 0 puts DNS back to normal.
void plat_dns(const char *const *domains, int n, uint32_t server);
void plat_info(char model[32], char os_version[32]);
void plat_status(int state);        // tells Settings and SpringBoard that something changed
