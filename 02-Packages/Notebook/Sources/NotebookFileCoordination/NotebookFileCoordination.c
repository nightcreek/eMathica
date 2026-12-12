#include "NotebookFileCoordination.h"

#include <errno.h>
#include <sys/file.h>

int32_t notebook_flock_lock(int32_t file_descriptor) {
    while (flock(file_descriptor, LOCK_EX) != 0) {
        if (errno == EINTR) {
            continue;
        }
        return (int32_t)errno;
    }
    return 0;
}

int32_t notebook_flock_unlock(int32_t file_descriptor) {
    if (flock(file_descriptor, LOCK_UN) == 0) {
        return 0;
    }
    return (int32_t)errno;
}
