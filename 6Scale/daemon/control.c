#include "control.h"
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "crypt.h"
#include "engine.h"
#include "h2.h"
#include "plat.h"
#include "state.h"

// Which features the server may use with us. 119 comes before peer relays, which this doesn't have.
#define CAPABILITY 119
#define MAX_MESSAGE (32u << 20)

static struct {
	pthread_mutex_t mu;
	struct wake wake;
	bool poke, reconnect, logout, rotate;
	int state;
	char auth_url[400], error[200], user[128], tailnet[128];
} C = {.mu = PTHREAD_MUTEX_INITIALIZER, .state = STATE_OFF};

static const cJSON *get(const cJSON *j, const char *key) { return cJSON_GetObjectItemCaseSensitive(j, key); }
static const char *text(const cJSON *j, const char *key) { const char *s = cJSON_GetStringValue(get(j, key)); return s ? s : ""; }

static void set_state(int state, const char *url) {
	pthread_mutex_lock(&C.mu);
	bool changed = C.state != state || strcmp(C.auth_url, url) != 0;
	C.state = state;
	snprintf(C.auth_url, sizeof C.auth_url, "%s", url);
	if (state == STATE_ON || state == STATE_OFF) C.error[0] = 0;
	pthread_mutex_unlock(&C.mu);
	if (changed) plat_status(state);
}

static void set_error(const char *error) {
	pthread_mutex_lock(&C.mu);
	bool changed = strcmp(C.error, error) != 0;
	snprintf(C.error, sizeof C.error, "%s", error);
	int state = C.state;
	pthread_mutex_unlock(&C.mu);
	if (changed && error[0]) log_line("control: %s", error);
	if (changed) plat_status(state);
}

static void raise_flag(bool *flag) {
	pthread_mutex_lock(&C.mu);
	*flag = true;
	pthread_mutex_unlock(&C.mu);
	wake_signal(&C.wake);
}
static bool take_flag(bool *flag) {
	pthread_mutex_lock(&C.mu);
	bool was = *flag;
	*flag = false;
	pthread_mutex_unlock(&C.mu);
	return was;
}
void control_poke(void) { raise_flag(&C.poke); }
void control_reconnect(void) { raise_flag(&C.reconnect); }
void control_logout(void) { raise_flag(&C.logout); }

static bool interrupted(void) {
	pthread_mutex_lock(&C.mu);
	bool yes = C.reconnect || C.logout;
	pthread_mutex_unlock(&C.mu);
	return yes || !state_get().on;
}

struct server { bool tls; char host[128], header[140]; int port; };
static bool parse_server(const char *url, struct server *s) {
	memset(s, 0, sizeof *s);
	s->tls = strncmp(url, "https://", 8) == 0;
	if (!s->tls && strncmp(url, "http://", 7) != 0) return false;
	url += s->tls ? 8 : 7;
	size_t n = strcspn(url, ":/");
	if (!n || n >= sizeof s->host) return false;
	memcpy(s->host, url, n);
	s->port = url[n] == ':' ? atoi(url + n + 1) : s->tls ? 443 : 80;
	if (url[n] == ':') snprintf(s->header, sizeof s->header, "%s:%d", s->host, s->port);
	else snprintf(s->header, sizeof s->header, "%s", s->host);
	return s->port > 0 && s->port < 65536;
}

static struct conn *dial(const struct server *s, const struct state *st, char err[160]) {
	const char *tls = s->tls ? s->host : NULL;
	struct conn *c = conn_open(s->host, NULL, s->port, tls, 15000, err);
	// DNS may itself need the tailnet, so fall back to the address that worked last time.
	if (!c && st->server_ip[0]) c = conn_open(s->host, st->server_ip, s->port, tls, 10000, err);
	if (c && conn_peer_ip(c)[0] && strcmp(conn_peer_ip(c), st->server_ip) != 0) {
		struct state *w = state_lock();
		snprintf(w->server_ip, sizeof w->server_ip, "%s", conn_peer_ip(c));
		state_unlock_save();
	}
	return c;
}

static bool fetch_key(const struct server *s, const struct state *st, key32 *out, char err[160]) {
	char request[300], headers[4096], body[4096];
	struct conn *c = dial(s, st, err);
	if (!c) return false;
	snprintf(request, sizeof request, "GET /key?v=%d HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n", CAPABILITY, s->header);
	int status = conn_http(c, request, headers, sizeof headers, 15000);
	size_t n = 0;
	bool ok = false;
	while (status == 200 && n + 1 < sizeof body && !ok && conn_read_full(c, body + n, 1, 10000)) {
		body[++n] = 0;
		char *start = body[n - 1] == '}' ? strchr(body, '{') : NULL;
		cJSON *j = start ? cJSON_Parse(start) : NULL;
		ok = key_parse(text(j, "publicKey"), "mkey:", out);
		cJSON_Delete(j);
	}
	conn_close(c);
	if (!ok) snprintf(err, 160, "%s doesn't look like a Tailscale server (HTTP %d).", s->host, status);
	return ok;
}

// ---- Requests

static cJSON *request_base(void) {
	cJSON *j = cJSON_CreateObject();
	struct state st = state_get();
	key32 pub;
	char k[96];
	key_public(&st.node, &pub);
	key_format(&pub, "nodekey:", k);
	cJSON_AddNumberToObject(j, "Version", CAPABILITY);
	cJSON_AddStringToObject(j, "NodeKey", k);
	return j;
}

static cJSON *add_hostinfo(cJSON *request) {
	cJSON *h = cJSON_AddObjectToObject(request, "Hostinfo");
	struct state st = state_get();
	char model[32] = "", os[32] = "", name[128] = "";
	plat_info(model, os);
	gethostname(name, sizeof name - 1);
	size_t n = strlen(name);
	if (n > 6 && strcmp(name + n - 6, ".local") == 0) name[n - 6] = 0;
	cJSON_AddStringToObject(h, "OS", "iOS");
	cJSON_AddStringToObject(h, "OSVersion", os);
	cJSON_AddStringToObject(h, "DeviceModel", model);
	cJSON_AddStringToObject(h, "Package", "6scale");
	cJSON_AddStringToObject(h, "Hostname", st.hostname[0] ? st.hostname : name);
	cJSON_AddBoolToObject(h, "ShieldsUp", st.shields);
	return h;
}

static struct h2_stream *post(struct h2 *h, const struct server *s, const char *path, cJSON *body) {
	char *json = cJSON_PrintUnformatted(body);
	cJSON_Delete(body);
	struct h2_stream *r = json ? h2_post(h, s->header, path, json) : NULL;
	if (json) memset(json, 0, strlen(json));   // may hold a login key
	free(json);
	return r;
}

// Waits for the whole reply. Keeps the connection alive, because this can wait for a person to log in.
static bool wait_reply(struct h2 *h, struct h2_stream *r, int timeout_ms) {
	uint64_t start = now_ms(), pinged = start;
	while (r) {
		if (!h2_poll(h) && !r->ended) return false;
		if (r->ended) return true;
		uint64_t now = now_ms();
		if (interrupted() || now - start > (uint64_t)timeout_ms || now - h->heard > 75000) return false;
		if (now - pinged > 30000) { pinged = now; if (!h2_ping(h)) return false; }
		struct pollfd p[2] = {{.fd = conn_fd(h->n.c), .events = POLLIN}, {.fd = C.wake.rd, .events = POLLIN}};
		if (!conn_has_buffered(h->n.c)) poll(p, 2, 5000);
		if (p[1].revents) wake_drain(&C.wake);
	}
	return false;
}

static void new_node_key(bool keep_old) {
	struct state *st = state_lock();
	key32 pub;
	if (keep_old) st->old_node = st->node;
	else memset(&st->old_node, 0, sizeof st->old_node);
	key_generate(&st->node, &pub);
	state_unlock_save();
	st = NULL;
	struct state now = state_get();
	engine_set_key(&now.node);
}

// Returns true once this machine is logged in. Otherwise err says why, or is empty after an interruption.
static bool register_machine(struct h2 *h, const struct server *s, char err[160]) {
	char followup[400] = "";
	bool rotated = false;
	for (;;) {
		struct state st = state_get();
		cJSON *q = request_base();
		if (!key_is_zero(&st.old_node)) {
			key32 pub;
			char k[96];
			key_public(&st.old_node, &pub);
			key_format(&pub, "nodekey:", k);
			cJSON_AddStringToObject(q, "OldNodeKey", k);
		}
		if (followup[0]) cJSON_AddStringToObject(q, "Followup", followup);
		else if (st.auth_key[0]) cJSON_AddStringToObject(cJSON_AddObjectToObject(q, "Auth"), "AuthKey", st.auth_key);
		add_hostinfo(q);
		struct h2_stream *r = post(h, s, "/machine/register", q);
		bool ok = wait_reply(h, r, followup[0] ? 900000 : 60000);
		if (!ok) {
			if (r) h2_end(r);
			if (!interrupted()) snprintf(err, 160, "%s stopped answering.", s->host);
			return false;
		}
		int status = r->status;
		buf_add(&r->body, "", 1);
		cJSON *j = cJSON_Parse((char *)r->body.p);
		if (status != 200 || !j) {
			snprintf(err, 160, "%s refused the login (HTTP %d). %.90s", s->host, status, (char *)r->body.p);
			h2_end(r);
			cJSON_Delete(j);
			return false;
		}
		h2_end(r);
		bool expired = cJSON_IsTrue(get(j, "NodeKeyExpired")), approved = cJSON_IsTrue(get(j, "MachineAuthorized"));
		char url[400], why[160];
		snprintf(url, sizeof url, "%s", text(j, "AuthURL"));
		snprintf(why, sizeof why, "%s", text(j, "Error"));
		cJSON_Delete(j);

		if (why[0]) {
			snprintf(err, 160, "%s", why);
			if (st.auth_key[0]) {          // it won't work next time either
				struct state *w = state_lock();
				w->auth_key[0] = 0;
				state_unlock_save();
			}
			return false;
		}
		if (expired && !rotated) {
			rotated = true;
			followup[0] = 0;
			new_node_key(true);
			continue;
		}
		if (url[0]) {
			if (strcmp(url, followup) != 0) log_line("control: log in at %s", url);
			snprintf(followup, sizeof followup, "%s", url);
			set_error("");
			set_state(STATE_LOGIN, url);
			continue;                      // asks again, and the server answers after the login
		}
		if (st.auth_key[0] || !key_is_zero(&st.old_node)) {
			struct state *w = state_lock();
			w->auth_key[0] = 0;
			memset(&w->old_node, 0, sizeof w->old_node);
			state_unlock_save();
		}
		if (!approved) set_state(STATE_APPROVAL, "");
		return true;
	}
}

static struct h2_stream *post_map(struct h2 *h, const struct server *s, bool stream) {
	cJSON *q = request_base();
	key32 disco;
	char k[96];
	engine_get_disco(&disco);
	key_format(&disco, "discokey:", k);
	cJSON_AddStringToObject(q, "DiscoKey", k);
	cJSON_AddBoolToObject(q, "KeepAlive", true);
	cJSON_AddBoolToObject(q, "Stream", stream);
	if (!stream) cJSON_AddBoolToObject(q, "OmitPeers", true);
	engine_fill_request(q, add_hostinfo(q));
	return post(h, s, "/machine/map", q);
}

static void read_profile(const cJSON *map) {
	static double self;
	const cJSON *node = get(map, "Node"), *e;
	if (node) self = cJSON_IsNumber(get(node, "User")) ? get(node, "User")->valuedouble : 0;
	pthread_mutex_lock(&C.mu);
	if (text(map, "Domain")[0]) snprintf(C.tailnet, sizeof C.tailnet, "%s", text(map, "Domain"));
	cJSON_ArrayForEach(e, get(map, "UserProfiles"))
		if (cJSON_IsNumber(get(e, "ID")) && get(e, "ID")->valuedouble == self) snprintf(C.user, sizeof C.user, "%s", text(e, "LoginName"));
	pthread_mutex_unlock(&C.mu);
}

// Reads each whole message: a length, then JSON.
static bool read_messages(struct buf *b) {
	size_t at = 0;
	while (b->len - at >= 4) {
		uint32_t n = get32le(b->p + at);
		if (n > MAX_MESSAGE) return false;
		if (b->len - at < 4 + (size_t)n) break;
		cJSON *map = cJSON_ParseWithLength((char *)b->p + at + 4, n);
		at += 4 + (size_t)n;
		if (!map) { log_line("control: a message that isn't JSON"); return false; }
		const cJSON *node = get(map, "Node");
		if (!cJSON_IsTrue(get(map, "KeepAlive")) || node) {
			read_profile(map);
			engine_apply_map(map);
			if (node) {
				bool waiting = cJSON_IsFalse(get(node, "MachineAuthorized"));
				if (cJSON_IsTrue(get(node, "Expired"))) { C.rotate = true; cJSON_Delete(map); return false; }
				set_state(waiting ? STATE_APPROVAL : STATE_ON, "");
			}
		}
		cJSON_Delete(map);
	}
	buf_drop(b, at);
	return true;
}

static void follow_map(struct h2 *h, const struct server *s, char err[160]) {
	take_flag(&C.poke);
	struct h2_stream *update = post_map(h, s, false), *map = post_map(h, s, true);
	while (update && !interrupted()) {
		if (!map || !h2_poll(h)) break;
		if (map->status > 0 && map->status != 200) {
			buf_add(&map->body, "", 1);
			snprintf(err, 160, "%s didn't send the machine list (HTTP %d). %.80s", s->host, map->status, (char *)map->body.p);
			return;
		}
		if (!read_messages(&map->body) || map->ended) break;
		uint64_t expiry = engine_key_expiry();
		if (expiry && (uint64_t)time(NULL) >= expiry) { C.rotate = true; return; }
		if (update->id && update->ended) h2_end(update);
		if (!update->id && take_flag(&C.poke) && !(update = post_map(h, s, false))) break;
		if (now_ms() - h->heard > 150000) { snprintf(err, 160, "%s went quiet.", s->host); return; }   // it speaks every minute
		struct pollfd p[2] = {{.fd = conn_fd(h->n.c), .events = POLLIN}, {.fd = C.wake.rd, .events = POLLIN}};
		if (!conn_has_buffered(h->n.c)) poll(p, 2, 60000);
		if (p[1].revents) wake_drain(&C.wake);
	}
	if (!interrupted()) snprintf(err, 160, "Lost the connection to %s.", s->host);
}

static void send_logout(struct h2 *h, const struct server *s) {
	cJSON *q = request_base();
	cJSON_AddStringToObject(q, "Expiry", "1970-01-01T00:02:03Z");   // a time long past
	add_hostinfo(q);
	struct h2_stream *r = post(h, s, "/machine/register", q);
	uint64_t until = now_ms() + 8000;
	while (r && !r->ended && now_ms() < until && h2_poll(h)) {
		struct pollfd p = {.fd = conn_fd(h->n.c), .events = POLLIN};
		if (!conn_has_buffered(h->n.c)) poll(&p, 1, 500);
	}
	log_line("control: logged out (HTTP %d)", r ? r->status : 0);
}

// Connects, then runs until something ends it. Returns true if it got as far as the machine list.
static bool session(bool logging_out, char err[160]) {
	struct state st = state_get();
	struct server s;
	struct h2 *h = calloc(1, sizeof *h);
	key32 server_key;
	bool reached = false;
	if (!h) return false;
	if (!parse_server(st.server, &s)) {
		snprintf(err, 160, "The server's address must start with https://.");
	} else if (fetch_key(&s, &st, &server_key, err)) {
		struct conn *c = dial(&s, &st, err);
		if (c && noise_start(&h->n, c, s.header, &st.machine, &server_key, CAPABILITY, err)) {
			if (!h2_start(h)) snprintf(err, 160, "%s closed the connection.", s.host);
			else if (logging_out) send_logout(h, &s);
			else if (register_machine(h, &s, err)) { reached = true; follow_map(h, &s, err); }
		} else {
			h->n.c = c;   // so that h2_close closes it
		}
	}
	h2_close(h);
	free(h);
	return reached;
}

static void wait_for_change(int ms) {
	uint64_t until = now_ms() + (uint64_t)ms;
	while (!interrupted()) {
		uint64_t now = now_ms();
		if (now >= until) return;
		struct pollfd p = {.fd = C.wake.rd, .events = POLLIN};
		if (poll(&p, 1, (int)(until - now)) > 0) wake_drain(&C.wake);
	}
}

static void *control_main(void *arg) {
	(void)arg;
	int backoff = 1000;
	for (;;) {
		char err[160] = "";
		if (take_flag(&C.logout)) {
			struct state st = state_get();
			engine_down();
			if (!key_is_zero(&st.node)) session(true, err);
			struct state *w = state_lock();
			memset(&w->node, 0, sizeof w->node);
			memset(&w->old_node, 0, sizeof w->old_node);
			w->auth_key[0] = 0;
			w->on = false;
			state_unlock_save();
			pthread_mutex_lock(&C.mu);
			C.user[0] = C.tailnet[0] = 0;
			pthread_mutex_unlock(&C.mu);
			continue;
		}
		if (!state_get().on) {
			engine_down();
			set_state(STATE_OFF, "");
			struct pollfd p = {.fd = C.wake.rd, .events = POLLIN};
			while (!state_get().on) {
				pthread_mutex_lock(&C.mu);
				bool leave = C.logout;
				pthread_mutex_unlock(&C.mu);
				if (leave) break;
				if (poll(&p, 1, -1) > 0) wake_drain(&C.wake);
			}
			backoff = 1000;
			continue;
		}
		take_flag(&C.reconnect);
		if (C.state == STATE_OFF) set_state(STATE_STARTING, "");
		struct state st = state_get();
		if (key_is_zero(&st.node)) new_node_key(false);
		else if (C.rotate) { engine_down(); new_node_key(true); }
		else engine_set_key(&st.node);
		C.rotate = false;

		bool reached = session(false, err);
		if (reached) backoff = 1000;
		if (interrupted() || C.rotate) continue;
		set_error(err);
		wait_for_change(backoff + (int)(random_u32() % 500));
		backoff = backoff * 2 > 60000 ? 60000 : backoff * 2;
	}
	return NULL;
}

bool control_init(void) {
	pthread_t t;
	return wake_init(&C.wake) && pthread_create(&t, NULL, control_main, NULL) == 0;
}

void control_status(cJSON *out) {
	static const char *const names[] = {"off", "starting", "login", "approval", "on"};
	struct state st = state_get();
	pthread_mutex_lock(&C.mu);
	cJSON_AddStringToObject(out, "state", names[C.state]);
	if (C.auth_url[0]) cJSON_AddStringToObject(out, "auth_url", C.auth_url);
	if (C.error[0]) cJSON_AddStringToObject(out, "error", C.error);
	if (C.user[0]) cJSON_AddStringToObject(out, "user", C.user);
	if (C.tailnet[0]) cJSON_AddStringToObject(out, "tailnet", C.tailnet);
	pthread_mutex_unlock(&C.mu);
	cJSON_AddBoolToObject(out, "wanted", st.on);
	cJSON_AddBoolToObject(out, "logged_in", !key_is_zero(&st.node));
	cJSON_AddBoolToObject(out, "dns", st.dns);
	cJSON_AddBoolToObject(out, "shields", st.shields);
	cJSON_AddStringToObject(out, "hostname", st.hostname);
	cJSON_AddStringToObject(out, "server", st.server);
}
