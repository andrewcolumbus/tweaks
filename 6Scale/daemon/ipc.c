#include "ipc.h"
#include "../vendor/cjson/cJSON.h"
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include "control.h"
#include "engine.h"
#include "state.h"

#define MOBILE 501   // the user that Settings runs as

static bool copy_setting(const cJSON *q, const char *key, char *out, size_t max) {
	const char *s = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(q, key));
	if (!s || strlen(s) >= max || strcmp(s, out) == 0) return false;
	strcpy(out, s);
	return true;
}
static bool copy_switch(const cJSON *q, const char *key, bool *out) {
	const cJSON *v = cJSON_GetObjectItemCaseSensitive(q, key);
	if (!cJSON_IsBool(v) || cJSON_IsTrue(v) == *out) return false;
	*out = cJSON_IsTrue(v);
	return true;
}

static void change_settings(const cJSON *q) {
	struct state *s = state_lock();
	bool server = copy_setting(q, "server", s->server, sizeof s->server);
	if (server) {                // keys and addresses belong to the old server
		memset(&s->node, 0, sizeof s->node);
		memset(&s->old_node, 0, sizeof s->old_node);
		s->server_ip[0] = 0;
		s->derp = 0;
	}
	bool restart = copy_setting(q, "auth_key", s->auth_key, sizeof s->auth_key);
	restart |= copy_switch(q, "on", &s->on);
	bool tell = copy_setting(q, "hostname", s->hostname, sizeof s->hostname);
	tell |= copy_switch(q, "shields", &s->shields);
	copy_switch(q, "dns", &s->dns);
	bool dns = s->dns, shields = s->shields;
	state_unlock_save();
	engine_options(dns, shields);
	if (server) engine_down();
	if (restart || server) control_reconnect();
	else if (tell) control_poke();
}

static cJSON *answer(const cJSON *q) {
	const char *cmd = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(q, "cmd"));
	cJSON *r = cJSON_CreateObject();
	if (!cmd) {
		cJSON_AddStringToObject(r, "error", "No command.");
	} else if (strcmp(cmd, "status") == 0) {
		control_status(r);
		engine_status(r);
	} else if (strcmp(cmd, "set") == 0) {
		change_settings(q);
	} else if (strcmp(cmd, "logout") == 0) {
		control_logout();
	} else if (strcmp(cmd, "ping") == 0) {
		const char *who = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(q, "who"));
		char via[64] = "", err[160] = "";
		double ms = engine_ping(who ? who : "", via, err);
		if (ms < 0) cJSON_AddStringToObject(r, "error", err);
		else { cJSON_AddNumberToObject(r, "ms", ms); cJSON_AddStringToObject(r, "via", via); }
	} else {
		cJSON_AddStringToObject(r, "error", "Unknown command.");
	}
	return r;
}

static void *ipc_main(void *arg) {
	int listener = (int)(intptr_t)arg;
	for (;;) {
		int fd = accept(listener, NULL, NULL);
		if (fd < 0) { if (errno != EINTR) usleep(200000); continue; }
		struct buf b = {0};
		ipc_timeout(fd, 3);
		cJSON *q = ipc_read(fd, &b) ? cJSON_Parse((char *)b.p) : NULL;
		if (q) {
			cJSON *r = answer(q);
			char *text = cJSON_PrintUnformatted(r);
			if (text) ipc_write(fd, text);
			free(text);
			cJSON_Delete(r);
			cJSON_Delete(q);
		}
		if (b.p) memset(b.p, 0, b.len);   // may hold a login key
		buf_free(&b);
		close(fd);
	}
	return NULL;
}

bool ipc_init(const char *path) {
	struct sockaddr_un a;
	pthread_t t;
	int fd = ipc_address(path, &a);
	unlink(path);
	mode_t old = umask(0117);        // root and Settings only
	bool ok = fd >= 0 && bind(fd, (struct sockaddr *)&a, sizeof a) == 0 && listen(fd, 8) == 0;
	umask(old);
	if (ok && getuid() == 0) ok = chown(path, 0, MOBILE) == 0;
	return ok && pthread_create(&t, NULL, ipc_main, (void *)(intptr_t)fd) == 0;
}
