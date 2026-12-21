// 6scaled, the daemon, and 6scale, the command that controls it. They are one program.
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "../vendor/cjson/cJSON.h"
#include "conn.h"
#include "control.h"
#include "engine.h"
#include "ipc.h"
#include "plat.h"
#include "state.h"

static const char *setting(const char *name, const char *normal) {   // the tests move these
	const char *v = getenv(name);
	return v && *v ? v : normal;
}

static int daemon_main(void) {
	signal(SIGPIPE, SIG_IGN);
	conn_ca_file = setting("SIXSCALE_CA", "/Library/Application Support/6Scale/cacert.pem");
	if (!state_load(setting("SIXSCALE_STATE", "/var/db/6scale/state.json"))) { log_line("can't read the saved keys"); return 1; }
	struct state st = state_get();
	plat_status(STATE_OFF);          // the last run may have ended without saying so
	if (!engine_init()) return 1;
	engine_options(st.dns, st.shields);
	if (!ipc_init(setting("SIXSCALE_SOCKET", IPC_PATH)) || !control_init()) { log_line("can't start"); return 1; }
	log_line("6scaled started");
	for (;;) pause();
}

static const char *str(const cJSON *j, const char *key) { const char *s = cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(j, key)); return s ? s : ""; }
static bool yes(const cJSON *j, const char *key) { return cJSON_IsTrue(cJSON_GetObjectItemCaseSensitive(j, key)); }

static cJSON *call(cJSON *q) {
	char *request = cJSON_PrintUnformatted(q), *reply = ipc_call(setting("SIXSCALE_SOCKET", IPC_PATH), request ? request : "");
	cJSON *r = cJSON_Parse(reply);
	free(request);
	free(reply);
	cJSON_Delete(q);
	if (!r) { fprintf(stderr, "6scaled isn't running, or you aren't root.\n"); exit(1); }
	return r;
}
static cJSON *command(const char *name) { cJSON *q = cJSON_CreateObject(); cJSON_AddStringToObject(q, "cmd", name); return q; }

static int show_status(void) {
	cJSON *s = call(command("status")), *e;
	const char *state = str(s, "state");
	if (strcmp(state, "on") == 0) {
		printf("%s  %s  %s\n", str(s, "ip"), str(s, "name"), str(s, "user"));
		printf("MagicDNS: %s\n", !yes(s, "dns") ? "off on this device" : yes(s, "magic_dns") ? "on" : "off in the admin console");
		printf("Relay: %s%s\n\n", str(s, "relay"), yes(s, "relay_up") ? "" : " (not connected)");
	} else {
		printf("State: %s\n", state);
		if (*str(s, "auth_url")) printf("Log in at: %s\n", str(s, "auth_url"));
	}
	if (*str(s, "error")) printf("Problem: %s\n", str(s, "error"));
	cJSON_ArrayForEach(e, cJSON_GetObjectItemCaseSensitive(s, "peers"))
		printf("%-15s  %-24s %-8s %-7s %s\n", str(e, "ip"), str(e, "name"), str(e, "os"), yes(e, "online") ? "online" : "offline", str(e, "path"));
	cJSON_Delete(s);
	return 0;
}

static int bring_up(int argc, char **argv) {
	cJSON *q = command("set");
	cJSON_AddBoolToObject(q, "on", true);
	for (int i = 0; i < argc; i += 2) {
		const char *key = strcmp(argv[i], "--auth-key") == 0 ? "auth_key" : strcmp(argv[i], "--server") == 0 ? "server"
			: strcmp(argv[i], "--hostname") == 0 ? "hostname" : NULL;
		if (!key || i + 1 == argc) { fprintf(stderr, "usage: 6scale up [--auth-key KEY] [--server URL] [--hostname NAME]\n"); return 2; }
		cJSON_AddStringToObject(q, key, argv[i + 1]);
	}
	cJSON_Delete(call(q));
	for (int i = 0; i < 60; i++) {
		usleep(500000);
		cJSON *s = call(command("status"));
		bool done = strcmp(str(s, "state"), "on") == 0 || *str(s, "auth_url") || (i > 10 && *str(s, "error"));
		cJSON_Delete(s);
		if (done) break;
	}
	return show_status();
}

static int set_switch(const char *key, const char *value) {
	if (strcmp(value, "on") != 0 && strcmp(value, "off") != 0) return 2;
	cJSON *q = command("set");
	cJSON_AddBoolToObject(q, key, strcmp(value, "on") == 0);
	cJSON_Delete(call(q));
	return 0;
}

int main(int argc, char **argv) {
	const char *name = strrchr(argv[0], '/'), *cmd = argc > 1 ? argv[1] : "";
	name = name ? name + 1 : argv[0];
	if (strcmp(name, "6scaled") == 0 && argc == 1) return daemon_main();
	if (strcmp(cmd, "daemon") == 0) return daemon_main();
	if (strcmp(cmd, "status") == 0) return show_status();
	if (strcmp(cmd, "up") == 0) return bring_up(argc - 2, argv + 2);
	if (strcmp(cmd, "down") == 0) return set_switch("on", "off");
	if (strcmp(cmd, "dns") == 0 && argc == 3) return set_switch("dns", argv[2]);
	if (strcmp(cmd, "shields") == 0 && argc == 3) return set_switch("shields", argv[2]);
	if (strcmp(cmd, "logout") == 0) { cJSON_Delete(call(command("logout"))); return 0; }
	if (strcmp(cmd, "json") == 0) { char *s = cJSON_Print(call(command("status"))); puts(s ? s : ""); return 0; }
	if (strcmp(cmd, "ping") == 0 && argc == 3) {
		cJSON *q = command("ping"), *r;
		cJSON_AddStringToObject(q, "who", argv[2]);
		r = call(q);
		if (*str(r, "error")) { fprintf(stderr, "%s\n", str(r, "error")); return 1; }
		printf("%s answered in %d ms, %s\n", argv[2], cJSON_GetObjectItemCaseSensitive(r, "ms")->valueint, str(r, "via"));
		return 0;
	}
	fprintf(stderr, "usage: 6scale up | down | status | ping MACHINE | dns on|off | shields on|off | logout\n");
	return 2;
}
