// The launcher never calls a native entry point from a local installation.
// This file runs exclusively in a disposable child with a single IPC socket.
#define _GNU_SOURCE
#include "plugin_sandbox.h"
#include "media_provider.h"
#include <dlfcn.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <sys/resource.h>
#include <stdlib.h>

#define PERMIT(name) BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K, SYS_##name, 0, 1), BPF_STMT(BPF_RET|BPF_K, SECCOMP_RET_ALLOW)

static int confine(const char *node) {
  M7Rules r;
  if (m7_rules_begin(&r)) return -1;
  const char *runtime[] = {"/usr/lib", "/usr/lib64", "/lib", "/lib64", "/etc/ld.so.cache", NULL};
  for (int i = 0; runtime[i]; ++i)
    if (m7_rules_add(&r, runtime[i], M7_RO, 1)) return -1;
  if (node && m7_rules_add(&r, node, M7_DEVICE, 0)) return -1;
  if (m7_rules_apply(&r)) return -1;
  close(r.fd);
  // No process creation, signals to peers, exec, sockets, changes to file
  // metadata or new kernel interfaces. All opens also pass through Landlock.
  struct sock_filter instructions[] = {
    BPF_STMT(BPF_LD|BPF_W|BPF_ABS, offsetof(struct seccomp_data, arch)),
#if defined(__x86_64__)
    BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K, AUDIT_ARCH_X86_64, 1, 0),
#elif defined(__aarch64__)
    BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K, AUDIT_ARCH_AARCH64, 1, 0),
#else
    BPF_STMT(BPF_RET|BPF_K, SECCOMP_RET_KILL_PROCESS),
#endif
    BPF_STMT(BPF_RET|BPF_K, SECCOMP_RET_KILL_PROCESS),
    BPF_STMT(BPF_LD|BPF_W|BPF_ABS, offsetof(struct seccomp_data, nr)),
    PERMIT(read), PERMIT(write), PERMIT(readv), PERMIT(writev), PERMIT(close),
    PERMIT(recvfrom), PERMIT(sendto), PERMIT(pread64), PERMIT(lseek),
    PERMIT(openat), PERMIT(newfstatat), PERMIT(fstat), PERMIT(statx),
    PERMIT(mmap), PERMIT(mprotect), PERMIT(munmap), PERMIT(madvise),
    PERMIT(mremap), PERMIT(brk), PERMIT(futex), PERMIT(sched_yield),
    PERMIT(rt_sigaction), PERMIT(rt_sigprocmask), PERMIT(rt_sigreturn),
    PERMIT(getpid), PERMIT(gettid), PERMIT(getuid), PERMIT(geteuid),
    PERMIT(getgid), PERMIT(getegid), PERMIT(clock_gettime), PERMIT(clock_nanosleep),
    PERMIT(getrandom), PERMIT(exit), PERMIT(exit_group),
    BPF_JUMP(BPF_JMP|BPF_JEQ|BPF_K, SYS_ioctl, 0, 1),
    BPF_STMT(BPF_RET|BPF_K, node ? SECCOMP_RET_ALLOW : SECCOMP_RET_ERRNO | EPERM),
    BPF_STMT(BPF_RET|BPF_K, SECCOMP_RET_ERRNO | EPERM)
  };
  struct sock_fprog prog = { sizeof(instructions) / sizeof(instructions[0]), instructions };
  return (int)syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, SECCOMP_FILTER_FLAG_TSYNC, &prog);
}

static int limit(int resource, rlim_t amount) {
  struct rlimit lim = {amount, amount};
  return setrlimit(resource, &lim);
}

// Child owns precisely one instance. Cache nothing in the parent.
static const M7MediaV1 *table;
static void *instance;
int m7_worker_open(const char *image, const char *id, const M7SettingV1 *settings,
                   const uint32_t *mode, const char *node, int restricted) {
  if (restricted && (prctl(PR_SET_DUMPABLE, 0) || limit(RLIMIT_CORE, 0) ||
      limit(RLIMIT_FSIZE, 0) || limit(RLIMIT_NOFILE, 64) ||
      limit(RLIMIT_AS, 1024ull * 1024 * 1024) || confine(node))) return -1;
  // ELF constructors and dependencies run after isolation, including during
  // ABI validation. The file is a sealed anonymous snapshot.
  void *lib = dlopen(image, RTLD_LOCAL | RTLD_NOW);
  if (!lib) return -2;
  M7GetProviderV1 shared = (M7GetProviderV1)dlsym(lib, "m7_get_provider_v1");
  const M7MediaV1 *(*get)(void) = dlsym(lib, "m7_get_media_v1");
  table = shared ? shared("video-filter/1") : get ? get() : NULL;
  if (!table || table->version != M7_MEDIA_ABI || table->size < sizeof(*table)
      || !table->id || strcmp(table->id, id) || !table->contract
      || strcmp(table->contract, "video-filter/1") || !table->open || !table->close
      || !table->filter || table->capabilities) return -3;
  M7OpenV1 info = {.size=sizeof(info), .width=mode[0], .height=mode[1],
                   .fps=mode[2], .format=mode[3], .flags=mode[4], .settings=settings};
  instance = table->open(&info);
  return instance ? 0 : -4;
}

int m7_worker_filter(uint8_t *data, size_t length, const M7FrameMeta *meta) {
  return table->filter(instance, data, length, meta);
}
void m7_worker_close(void) { table->close(instance); }
