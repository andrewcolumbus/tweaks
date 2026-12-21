#include "plat.h"
#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <sys/socket.h>   // before net/if.h, which needs it in this SDK
#include <net/if.h>
#include <net/if_dl.h>
#include <net/if_utun.h>
#include <net/route.h>
#include <netinet/in.h>
#include <notify.h>
#include <pthread.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/kern_control.h>
#include <sys/sockio.h>
#include <sys/sys_domain.h>
#include <sys/sysctl.h>
#include <sys/uio.h>
#include <unistd.h>

// These are in iOS 6's SystemConfiguration, but its headers only offer them to Macs.
typedef const struct __SCDynamicStore *SCDynamicStoreRef;
extern SCDynamicStoreRef SCDynamicStoreCreate(CFAllocatorRef, CFStringRef name, void *callback, void *context);
extern Boolean SCDynamicStoreAddTemporaryValue(SCDynamicStoreRef, CFStringRef key, CFPropertyListRef value);
extern Boolean SCDynamicStoreRemoveValue(SCDynamicStoreRef, CFStringRef key);
extern CFPropertyListRef SCDynamicStoreCopyValue(SCDynamicStoreRef, CFStringRef key);

int plat_tun_open(char name[16]) {
	int fd = socket(PF_SYSTEM, SOCK_DGRAM, SYSPROTO_CONTROL);
	struct ctl_info info = {.ctl_id = 0};
	struct sockaddr_ctl a = {.sc_len = sizeof a, .sc_family = AF_SYSTEM, .ss_sysaddr = AF_SYS_CONTROL};
	socklen_t n = 16;
	strlcpy(info.ctl_name, UTUN_CONTROL_NAME, sizeof info.ctl_name);
	if (fd >= 0 && ioctl(fd, CTLIOCGINFO, &info) == 0) {
		a.sc_id = info.ctl_id;       // a unit of 0 takes the next free utun
		if (connect(fd, (struct sockaddr *)&a, sizeof a) == 0 && getsockopt(fd, SYSPROTO_CONTROL, UTUN_OPT_IFNAME, name, &n) == 0) return fd;
	}
	int e = errno;
	if (fd >= 0) close(fd);
	errno = e;
	return -1;
}

static struct sockaddr_in inet(uint32_t ip) {
	return (struct sockaddr_in){.sin_len = sizeof(struct sockaddr_in), .sin_family = AF_INET, .sin_addr.s_addr = htonl(ip)};
}

bool plat_tun_address(const char *name, uint32_t ip, int mtu) {
	int s = socket(AF_INET, SOCK_DGRAM, 0);
	struct ifaliasreq alias;
	struct ifreq r;
	struct sockaddr_in addr = inet(ip), mask = inet(UINT32_MAX);
	memset(&alias, 0, sizeof alias);
	memset(&r, 0, sizeof r);
	strlcpy(alias.ifra_name, name, sizeof alias.ifra_name);
	strlcpy(r.ifr_name, name, sizeof r.ifr_name);
	memcpy(&alias.ifra_addr, &addr, sizeof addr);
	memcpy(&alias.ifra_broadaddr, &addr, sizeof addr);    // the far end of a point-to-point link
	memcpy(&alias.ifra_mask, &mask, sizeof mask);
	r.ifr_mtu = mtu;
	bool ok = s >= 0 && ioctl(s, SIOCSIFMTU, &r) == 0 && ioctl(s, SIOCAIFADDR, &alias) == 0;
	if (ok && ioctl(s, SIOCGIFFLAGS, &r) == 0) {
		r.ifr_flags |= IFF_UP;
		ok = ioctl(s, SIOCSIFFLAGS, &r) == 0;
	}
	int e = errno;
	if (s >= 0) close(s);
	errno = e;
	return ok;
}

// utun puts the address family in front of each packet.
ssize_t plat_tun_read(int fd, uint8_t *ip, size_t n) {
	uint32_t family;
	struct iovec v[2] = {{&family, 4}, {ip, n}};
	ssize_t r = readv(fd, v, 2);
	return r < 4 ? -1 : r - 4;
}
void plat_tun_write(int fd, const uint8_t *ip, size_t n) {
	uint32_t family = htonl(AF_INET);
	struct iovec v[2] = {{&family, 4}, {(void *)(uintptr_t)ip, n}};
	ssize_t r = writev(fd, v, 2);
	(void)r;                         // a full queue drops the packet, as any network does
}

void plat_route(const char *name, uint32_t ip, bool add) {
	static int seq;
	struct { struct rt_msghdr h; struct sockaddr_in to; struct sockaddr_dl via; } m;
	unsigned index = if_nametoindex(name);
	int s = socket(PF_ROUTE, SOCK_RAW, 0);
	if (s < 0 || !index) { if (s >= 0) close(s); return; }
	memset(&m, 0, sizeof m);
	m.h.rtm_msglen = sizeof m;
	m.h.rtm_version = RTM_VERSION;
	m.h.rtm_type = add ? RTM_ADD : RTM_DELETE;
	m.h.rtm_flags = RTF_UP | RTF_HOST | RTF_STATIC;
	m.h.rtm_addrs = RTA_DST | RTA_GATEWAY;
	m.h.rtm_seq = ++seq;
	m.to = inet(ip);
	m.via.sdl_len = sizeof m.via;
	m.via.sdl_family = AF_LINK;
	m.via.sdl_index = (u_short)index;
	shutdown(s, SHUT_RD);
	char a[16];
	if (write(s, &m, sizeof m) < 0 && errno != EEXIST && errno != ESRCH) log_line("route %s: %s", ip4_format(ip, a), strerror(errno));
	close(s);
}

static CFStringRef string(const char *s) { return CFStringCreateWithCString(NULL, s, kCFStringEncodingUTF8); }

void plat_dns(const char *const *domains, int n, uint32_t server) {
	// configd treats this like a VPN's DNS. SupplementalMatchDomains sends only those names here, and
	// also searches them for short names. A temporary value goes away by itself if the daemon stops.
	static SCDynamicStoreRef store;
	static CFDictionaryRef current;
	CFStringRef key = CFSTR("State:/Network/Service/com.andrewcolumbus.6scale/DNS");
	if (!store) store = SCDynamicStoreCreate(NULL, CFSTR("6scale"), NULL, NULL);
	if (!store) { if (n) log_line("dns: can't reach configd"); return; }

	CFMutableDictionaryRef want = NULL;
	if (n) {
		char a[16];
		CFStringRef address = string(ip4_format(server, a));
		CFArrayRef servers = CFArrayCreate(NULL, (const void **)&address, 1, &kCFTypeArrayCallBacks);
		CFMutableArrayRef match = CFArrayCreateMutable(NULL, n, &kCFTypeArrayCallBacks);
		for (int i = 0; i < n; i++) {
			CFStringRef d = string(domains[i]);
			if (d) { CFArrayAppendValue(match, d); CFRelease(d); }
		}
		want = CFDictionaryCreateMutable(NULL, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		CFDictionarySetValue(want, CFSTR("ServerAddresses"), servers);
		CFDictionarySetValue(want, CFSTR("SupplementalMatchDomains"), match);
		CFRelease(match);
		CFRelease(servers);
		CFRelease(address);
	}
	CFPropertyListRef there = SCDynamicStoreCopyValue(store, key);
	bool same = want ? there && current && CFEqual(want, current) : !there;
	if (!same) {
		SCDynamicStoreRemoveValue(store, key);
		if (want && !SCDynamicStoreAddTemporaryValue(store, key, want)) log_line("dns: configd refused the settings");
		else log_line("dns: %s", n ? "MagicDNS on" : "back to normal");
	}
	if (there) CFRelease(there);
	if (current) CFRelease(current);
	current = want;
}

void plat_info(char model[32], char version[32]) {
	size_t n = 32;
	sysctlbyname("hw.machine", model, &n, NULL, 0);
	CFURLRef url = CFURLCreateWithFileSystemPath(NULL, CFSTR("/System/Library/CoreServices/SystemVersion.plist"), kCFURLPOSIXPathStyle, false);
	CFReadStreamRef in = CFReadStreamCreateWithFile(NULL, url);
	if (in && CFReadStreamOpen(in)) {
		CFDictionaryRef d = CFPropertyListCreateWithStream(NULL, in, 0, kCFPropertyListImmutable, NULL, NULL);
		CFStringRef v = d && CFGetTypeID(d) == CFDictionaryGetTypeID() ? CFDictionaryGetValue(d, CFSTR("ProductVersion")) : NULL;
		if (v) CFStringGetCString(v, version, 32, kCFStringEncodingUTF8);
		if (d) CFRelease(d);
	}
	if (in) { CFReadStreamClose(in); CFRelease(in); }
	CFRelease(url);
}

static int status_token;
static void status_setup(void) { notify_register_check("com.andrewcolumbus.6scale/status", &status_token); }
void plat_status(int state) {
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, status_setup);
	if (state >= 0) notify_set_state(status_token, (uint64_t)state);
	notify_post("com.andrewcolumbus.6scale/status");
}
