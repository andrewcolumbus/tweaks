// The half of the socket code that Settings shares with the daemon.
#include "ipc.h"
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

int ipc_address(const char *path, struct sockaddr_un *a) {
	memset(a, 0, sizeof *a);
	a->sun_family = AF_UNIX;
	snprintf(a->sun_path, sizeof a->sun_path, "%s", path);
	return socket(AF_UNIX, SOCK_STREAM, 0);
}

void ipc_timeout(int fd, int seconds) {
	struct timeval tv = {seconds, 0};
	int one = 1;
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
	setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
	setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
}

bool ipc_read(int fd, struct buf *b) {
	char chunk[4096];
	ssize_t n;
	while (b->len < 8 << 20 && (n = recv(fd, chunk, sizeof chunk, 0)) > 0) {
		if (!buf_add(b, chunk, (size_t)n)) return false;
		if (b->p[b->len - 1] == '\n') { b->p[b->len - 1] = 0; return true; }
	}
	return false;
}

bool ipc_write(int fd, const char *text) {
	struct buf b = {0};
	size_t at = 0;
	bool ok = buf_add(&b, text, strlen(text)) && buf_add(&b, "\n", 1);
	while (ok && at < b.len) {
		ssize_t w = send(fd, b.p + at, b.len - at, 0);
		if (w <= 0) ok = false;
		else at += (size_t)w;
	}
	buf_free(&b);
	return ok;
}

char *ipc_call(const char *path, const char *request) {
	struct sockaddr_un a;
	struct buf b = {0};
	int fd = ipc_address(path, &a);
	if (fd < 0) return NULL;
	ipc_timeout(fd, 10);
	bool ok = connect(fd, (struct sockaddr *)&a, sizeof a) == 0 && ipc_write(fd, request) && ipc_read(fd, &b);
	close(fd);
	if (!ok) buf_free(&b);
	return (char *)b.p;
}
