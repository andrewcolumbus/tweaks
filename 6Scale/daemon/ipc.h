// The local socket that Settings and the 6scale command use. One line of JSON each way.
#pragma once
#include <sys/un.h>
#include "util.h"

#define IPC_PATH "/var/run/6scale.sock"

bool ipc_init(const char *path);   // the daemon's half

// Sends a request and returns the reply, which the caller frees. NULL if the daemon isn't running.
char *ipc_call(const char *path, const char *request);

int ipc_address(const char *path, struct sockaddr_un *a);   // returns a new socket
void ipc_timeout(int fd, int seconds);
bool ipc_read(int fd, struct buf *b);                       // up to a newline
bool ipc_write(int fd, const char *text);
