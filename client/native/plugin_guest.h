#pragma once
// Make a user namespace before applying the package filesystem policy. No
// plugin runs here. Only a fresh worker ever joins it. The kernel maps a
// single unprivileged host user to UID 0 and no other host ID is available.
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

static inline int m7_map_id(const char *path, const char *text, int size) {
  int fd = open(path, O_WRONLY | O_CLOEXEC);
  if (fd < 0) return -1;
  int ok = write(fd, text, size) == size;
  close(fd);
  return ok ? 0 : -1;
}

static inline int m7_guest_namespace(void) {
  if (getuid() == 0 || getuid() != geteuid() || getgid() != getegid()) return -1;
  char uid[48], gid[48];
  int u = snprintf(uid, sizeof uid, "0 %u 1\n", getuid());
  int g = snprintf(gid, sizeof gid, "0 %u 1\n", getgid());
  int pair[2];
  if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, pair)) return -1;
  char byte = 0;
  struct iovec io = {&byte, 1};
  union { struct cmsghdr align; char bytes[CMSG_SPACE(sizeof(int))]; } control = {};
  struct msghdr msg = {};
  msg.msg_iov = &io;
  msg.msg_iovlen = 1;
  msg.msg_control = control.bytes;
  msg.msg_controllen = sizeof control;
  pid_t child = fork();
  if (child == 0) {
    close(pair[0]);
    if (unshare(CLONE_NEWUSER) ||
        m7_map_id("/proc/self/setgroups", "deny", 4) ||
        m7_map_id("/proc/self/uid_map", uid, u) ||
        m7_map_id("/proc/self/gid_map", gid, g)) _exit(1);
    int fd = open("/proc/self/ns/user", O_RDONLY | O_CLOEXEC);
    if (fd < 0) _exit(1);
    struct cmsghdr *h = CMSG_FIRSTHDR(&msg);
    h->cmsg_level = SOL_SOCKET;
    h->cmsg_type = SCM_RIGHTS;
    h->cmsg_len = CMSG_LEN(sizeof fd);
    __builtin_memcpy(CMSG_DATA(h), &fd, sizeof fd);
    _exit(sendmsg(pair[1], &msg, MSG_NOSIGNAL) == 1 ? 0 : 1);
  }
  close(pair[1]);
  int fd = -1;
  if (child > 0) {
    int status;
    pid_t done;
    do { done = waitpid(child, &status, 0); } while (done < 0 && errno == EINTR);
    if (done == child && WIFEXITED(status) && !WEXITSTATUS(status) &&
        recvmsg(pair[0], &msg, MSG_CMSG_CLOEXEC | MSG_DONTWAIT) == 1) {
      struct cmsghdr *h = CMSG_FIRSTHDR(&msg);
      if (h && h->cmsg_level == SOL_SOCKET && h->cmsg_type == SCM_RIGHTS &&
          h->cmsg_len == CMSG_LEN(sizeof fd))
        __builtin_memcpy(&fd, CMSG_DATA(h), sizeof fd);
    }
  }
  close(pair[0]);
  return fd;
}
