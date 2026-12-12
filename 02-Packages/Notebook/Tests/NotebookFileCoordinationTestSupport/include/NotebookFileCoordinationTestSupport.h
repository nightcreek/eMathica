#ifndef NOTEBOOK_FILE_COORDINATION_TEST_SUPPORT_H
#define NOTEBOOK_FILE_COORDINATION_TEST_SUPPORT_H

#include <stdint.h>

/// Returns zero when a second process blocks on the same flock until the first releases it.
int32_t notebook_test_flock_cross_process(const char *lock_path);

#endif
