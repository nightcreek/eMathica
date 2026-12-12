#include "NotebookFileCoordinationTestSupport.h"

#include "NotebookFileCoordination.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#include <TargetConditionals.h>

int32_t notebook_test_flock_cross_process(const char *lock_path) {
#if TARGET_OS_OSX
    int parent_lock = open(lock_path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR);
    if (parent_lock < 0) return errno;
    int32_t result = notebook_flock_lock(parent_lock);
    if (result != 0) {
        close(parent_lock);
        return result;
    }

    int ready_pipe[2];
    int acquired_pipe[2];
    if (pipe(ready_pipe) != 0) {
        result = errno;
        notebook_flock_unlock(parent_lock);
        close(parent_lock);
        return result;
    }
    if (pipe(acquired_pipe) != 0) {
        result = errno;
        close(ready_pipe[0]); close(ready_pipe[1]);
        notebook_flock_unlock(parent_lock);
        close(parent_lock);
        return result;
    }

    pid_t child = fork();
    if (child < 0) {
        result = errno;
        close(ready_pipe[0]); close(ready_pipe[1]);
        close(acquired_pipe[0]); close(acquired_pipe[1]);
        notebook_flock_unlock(parent_lock);
        close(parent_lock);
        return result;
    }

    if (child == 0) {
        close(ready_pipe[0]);
        close(acquired_pipe[0]);
        const char ready = 1;
        if (write(ready_pipe[1], &ready, 1) != 1) _exit(10);
        int child_lock = open(lock_path, O_RDWR | O_NOFOLLOW);
        if (child_lock < 0) _exit(11);
        if (notebook_flock_lock(child_lock) != 0) _exit(12);
        const char acquired = 1;
        if (write(acquired_pipe[1], &acquired, 1) != 1) _exit(13);
        notebook_flock_unlock(child_lock);
        close(child_lock);
        _exit(0);
    }

    close(ready_pipe[1]);
    close(acquired_pipe[1]);
    struct pollfd ready_event = { .fd = ready_pipe[0], .events = POLLIN, .revents = 0 };
    struct pollfd acquired_event = { .fd = acquired_pipe[0], .events = POLLIN, .revents = 0 };
    char signal = 0;
    int ready = poll(&ready_event, 1, 5000) == 1 && read(ready_pipe[0], &signal, 1) == 1 && signal == 1;
    int blocked_while_parent_held = ready && poll(&acquired_event, 1, 100) == 0;

    notebook_flock_unlock(parent_lock);
    int acquired_after_release = poll(&acquired_event, 1, 5000) == 1 &&
        read(acquired_pipe[0], &signal, 1) == 1 && signal == 1;
    int status = -1;
    int waited = waitpid(child, &status, 0) == child;

    close(ready_pipe[0]);
    close(acquired_pipe[0]);
    close(parent_lock);

    return ready && blocked_while_parent_held && acquired_after_release && waited &&
        WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 0 : EPROTO;
#else
    (void)lock_path;
    return ENOTSUP;
#endif
}
