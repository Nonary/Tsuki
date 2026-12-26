#define _GNU_SOURCE
#include "plugin_sandbox.h"
#include "plugin_guest.h"

// Before the first module is loaded, cover the whole process on kernels
// supporting thread synchronization. Older kernels need a single thread.
int m7_sandbox_client(const char *const *paths, const unsigned *access, size_t count) {
  M7Rules r;
  if (m7_rules_begin(&r)) return -1;
  int rc = m7_rules_client(&r);
  for (size_t i = 0; !rc && i < count; ++i)
    rc = m7_rules_add(&r, paths[i], access[i] == 2 ? M7_DATA : access[i] == 1 ? (M7_READ | M7_EXEC) : M7_RO, 0);
  if (!rc) rc = m7_rules_apply(&r);
  int error = errno;
  close(r.fd);
  errno = error;
  return rc;
}

int m7_create_guest(void) { return m7_guest_namespace(); }
