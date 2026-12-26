#pragma once
// Linux filesystem policy shared by the launcher, viewer and native workers.
// A restriction survives exec and can only be narrowed by the next process.
// Use the first, stable UAPI fields so builds with older kernel headers work.
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

enum {
  M7_EXEC = 1, M7_WRITE = 2, M7_READ = 4, M7_LIST = 8,
  M7_TRUNCATE = 1 << 14, M7_IOCTL = 1 << 15,
  M7_RO = M7_READ | M7_LIST,
  M7_DATA = M7_RO | M7_WRITE | M7_TRUNCATE | (1 << 4) | (1 << 5) |
            (1 << 7) | (1 << 8) | (1 << 13), // remove, mkdir, create, refer
  M7_DEVICE = M7_READ | M7_WRITE | M7_IOCTL,
};
typedef struct { int fd, abi; } M7Rules;

static inline int m7_rules_begin(M7Rules *rules) {
  rules->abi = (int)syscall(SYS_landlock_create_ruleset, NULL, 0, 1);
  // ABI 3 added O_TRUNC mediation. Never silently omit it.
  if (rules->abi < 3) {
    if (rules->abi >= 0) errno = ENOTSUP;
    return -1;
  }
  uint64_t handled = (rules->abi >= 5 ? 65536u : 32768u) - 1;
  rules->fd = (int)syscall(SYS_landlock_create_ruleset, &handled, sizeof(handled), 0);
  return rules->fd < 0 ? -1 : 0;
}

static inline int m7_rules_add(M7Rules *rules, const char *path, uint64_t rights, int optional) {
  // O_PATH references the object used for the rule. Never follow a writable
  // application directory or device if someone substituted a final symlink.
  int fd = open(path, O_PATH | O_CLOEXEC | (rights & M7_WRITE ? O_NOFOLLOW : 0));
  if (fd < 0) return optional && errno == ENOENT ? 0 : -1;
  struct stat st;
  int result = fstat(fd, &st);
  if (!result && (S_ISLNK(st.st_mode) || (rights == M7_DATA && !S_ISDIR(st.st_mode)))) {
    errno = EINVAL;
    result = -1;
  }
  if (!result) {
    if (!S_ISDIR(st.st_mode)) rights &= M7_READ | M7_WRITE | M7_TRUNCATE | M7_EXEC | M7_IOCTL;
    if (rules->abi < 5) rights &= ~((uint64_t)M7_IOCTL);
    struct __attribute__((packed)) { uint64_t access; int32_t parent; } rule = {rights, fd};
    result = (int)syscall(SYS_landlock_add_rule, rules->fd, 1, &rule, 0);
  }
  int error = errno;
  close(fd);
  errno = error;
  return result;
}

static inline int m7_rules_apply(M7Rules *rules) {
  if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) return -1;
  // ABI 8 introduced LANDLOCK_RESTRICT_SELF_TSYNC. Run before starting
  // threads on older kernels. In procfs task has one link per thread plus
  // "." and "..". An inherited policy may already prevent readdir here.
  if (rules->abi < 8) {
    struct stat tasks;
    if (stat("/proc/self/task", &tasks) || tasks.st_nlink != 3) {
      errno = ENOTSUP;
      return -1;
    }
  }
  return (int)syscall(SYS_landlock_restrict_self, rules->fd, rules->abi >= 8 ? 8 : 0);
}

// Package code shares the client process and its display, audio and input
// devices. Never grant this profile to independently installed native code.
static inline int m7_rules_client(M7Rules *rules) {
  const char *read_only[] = {
    "/usr/lib", "/usr/lib64", "/lib", "/lib64", "/usr/share", "/app",
    "/etc/ld.so.cache", "/etc/hosts", "/etc/resolv.conf", "/etc/nsswitch.conf",
    "/etc/host.conf", "/etc/gai.conf", "/etc/localtime", "/etc/fonts",
    "/etc/ssl", "/etc/ca-certificates", "/etc/xdg", "/etc/vulkan", "/etc/drirc",
    "/var/cache/fontconfig", "/etc/alsa", "/etc/pulse", "/etc/pipewire", "/etc/machine-id", "/etc/passwd",
    // Flatpak exposes these fontconfig inputs separately from /usr/share.
    "/run/host/font-dirs.xml", "/run/host/fonts", "/run/host/fonts-cache",
    "/run/host/user-fonts", "/run/host/user-fonts-cache",
    "/etc/group", "/etc/alternatives", "/run/udev/data", "/sys/devices", "/sys/class",
    "/proc/cpuinfo", "/proc/meminfo", "/proc/self/maps", "/proc/self/status",
    "/proc/self/task", "/proc/self/stat", "/proc/self/cmdline", NULL
  };
  const char *devices[] = {"/dev/null", "/dev/zero", "/dev/urandom", "/dev/random",
    "/dev/dri", "/dev/input", "/dev/snd", "/dev/nvidiactl", "/dev/nvidia-modeset",
    "/dev/nvidia-uvm", NULL};
  for (int i = 0; read_only[i]; ++i)
    if (m7_rules_add(rules, read_only[i], M7_RO, 1)) return -1;
  for (int i = 0; devices[i]; ++i)
    if (m7_rules_add(rules, devices[i], M7_DEVICE | M7_LIST, 1)) return -1;
  for (int i = 0; i < 64; ++i) {
    char path[32];
    snprintf(path, sizeof path, "/dev/hidraw%d", i);
    if (m7_rules_add(rules, path, M7_DEVICE, 1)) return -1;
    snprintf(path, sizeof path, "/dev/nvidia%d", i);
    if (m7_rules_add(rules, path, M7_DEVICE, 1)) return -1;
  }
  if (m7_rules_add(rules, "/usr/bin/gzip", M7_READ | M7_EXEC, 1)) return -1;
  // exec of the backend and its audio workers also opens the ELF interpreter.
  const char *interpreters[] = {"/lib64/ld-linux-x86-64.so.2", "/lib/ld-linux-aarch64.so.1", NULL};
  for (int i = 0; interpreters[i]; ++i)
    if (m7_rules_add(rules, interpreters[i], M7_READ | M7_EXEC, 1)) return -1;
  return 0;
}
