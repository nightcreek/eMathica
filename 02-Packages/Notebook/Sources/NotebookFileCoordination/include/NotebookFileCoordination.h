#ifndef NOTEBOOK_FILE_COORDINATION_H
#define NOTEBOOK_FILE_COORDINATION_H

#include <stdint.h>

/// Acquires/releases an advisory exclusive BSD flock. Return zero on success, otherwise errno.
int32_t notebook_flock_lock(int32_t file_descriptor);
int32_t notebook_flock_unlock(int32_t file_descriptor);

#endif
