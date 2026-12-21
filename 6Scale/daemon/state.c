#include "state.h"
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "../vendor/cjson/cJSON.h"
#include "crypt.h"

static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static struct state st;
static char file[512];

static void save(void) {
	cJSON *j = cJSON_CreateObject();
	char k[96], tmp[520];
	cJSON_AddBoolToObject(j, "on", st.on);
	cJSON_AddBoolToObject(j, "dns", st.dns);
	cJSON_AddBoolToObject(j, "shields", st.shields);
	cJSON_AddStringToObject(j, "server", st.server);
	cJSON_AddStringToObject(j, "hostname", st.hostname);
	cJSON_AddStringToObject(j, "auth_key", st.auth_key);
	cJSON_AddStringToObject(j, "server_ip", st.server_ip);
	cJSON_AddNumberToObject(j, "port", st.port);
	cJSON_AddNumberToObject(j, "derp", st.derp);
	key_format(&st.machine, "privkey:", k); cJSON_AddStringToObject(j, "machine", k);
	key_format(&st.node, "privkey:", k); cJSON_AddStringToObject(j, "node", k);
	key_format(&st.old_node, "privkey:", k); cJSON_AddStringToObject(j, "old_node", k);
	char *text = cJSON_Print(j);
	cJSON_Delete(j);
	snprintf(tmp, sizeof tmp, "%s.new", file);
	int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0600);
	size_t n = text ? strlen(text) : 0;
	bool ok = fd >= 0 && n && write(fd, text, n) == (ssize_t)n && fsync(fd) == 0;
	if (fd >= 0) close(fd);
	if (!ok || rename(tmp, file) != 0) log_line("state: can't save %s: %s", file, strerror(errno));
	if (text) { memset(text, 0, n); free(text); }
	memset(k, 0, sizeof k);
}

static void read_string(const cJSON *j, const char *key, char *out, size_t max) {
	const char *s = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(j, key));
	if (s && strlen(s) < max) strcpy(out, s);
}
static bool read_bool(const cJSON *j, const char *key, bool normal) {
	const cJSON *v = cJSON_GetObjectItemCaseSensitive(j, key);
	return cJSON_IsBool(v) ? cJSON_IsTrue(v) : normal;
}

bool state_load(const char *path) {
	struct buf b = {0};
	char dir[512];
	snprintf(file, sizeof file, "%s", path);
	snprintf(dir, sizeof dir, "%s", path);
	char *slash = strrchr(dir, '/');
	if (slash && slash != dir) { *slash = 0; mkdir(dir, 0700); }

	FILE *f = fopen(path, "r");
	if (f) {
		char chunk[1024];
		size_t n;
		while ((n = fread(chunk, 1, sizeof chunk, f)) > 0) buf_add(&b, chunk, n);
		fclose(f);
	} else if (errno != ENOENT) {
		return false;   // don't replace keys that are there but can't be read
	}
	buf_add(&b, "", 1);
	cJSON *j = cJSON_Parse((char *)b.p);
	buf_free(&b);

	pthread_mutex_lock(&mu);
	strcpy(st.server, "https://controlplane.tailscale.com");
	st.on = read_bool(j, "on", false);
	st.dns = read_bool(j, "dns", true);
	st.shields = read_bool(j, "shields", false);
	read_string(j, "server", st.server, sizeof st.server);
	read_string(j, "hostname", st.hostname, sizeof st.hostname);
	read_string(j, "auth_key", st.auth_key, sizeof st.auth_key);
	read_string(j, "server_ip", st.server_ip, sizeof st.server_ip);
	const cJSON *derp = cJSON_GetObjectItemCaseSensitive(j, "derp"), *port = cJSON_GetObjectItemCaseSensitive(j, "port");
	st.derp = cJSON_IsNumber(derp) ? derp->valueint : 0;
	st.port = cJSON_IsNumber(port) && port->valueint > 0 && port->valueint < 65536 ? (uint16_t)port->valueint : 41641;
	key_parse(cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(j, "node")), "privkey:", &st.node);
	key_parse(cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(j, "old_node")), "privkey:", &st.old_node);
	if (!key_parse(cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(j, "machine")), "privkey:", &st.machine)) {
		key32 pub;
		key_generate(&st.machine, &pub);
		save();
	}
	pthread_mutex_unlock(&mu);
	cJSON_Delete(j);
	return true;
}

struct state state_get(void) {
	pthread_mutex_lock(&mu);
	struct state copy = st;
	pthread_mutex_unlock(&mu);
	return copy;
}
struct state *state_lock(void) { pthread_mutex_lock(&mu); return &st; }
void state_unlock_save(void) { save(); pthread_mutex_unlock(&mu); }
