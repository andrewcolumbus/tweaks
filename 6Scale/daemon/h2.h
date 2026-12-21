// Just enough HTTP/2 to talk to a Tailscale control server.
#pragma once
#include "noise.h"

#define H2_STREAMS 4

struct h2_stream {
	uint32_t id;      // 0 when free
	int status;       // HTTP status, 0 until the headers arrive
	bool ended;
	int64_t window;
	struct buf body;
};

struct h2 {
	struct noise n;
	struct buf in;
	bool started;
	uint32_t next_id;
	int64_t window, stream_window;
	uint64_t heard;   // when something last arrived
	struct h2_stream streams[H2_STREAMS];
};

bool h2_start(struct h2 *h);
// Posts JSON. The stream belongs to the caller until h2_end().
struct h2_stream *h2_post(struct h2 *h, const char *host, const char *path, const char *json);
void h2_end(struct h2_stream *s);
bool h2_ping(struct h2 *h);
// Reads what has arrived and updates the streams. False when the connection is finished.
bool h2_poll(struct h2 *h);
void h2_close(struct h2 *h);   // also closes the connection

int h2_parse_status(const uint8_t *hpack, size_t n);   // shown for the tests
