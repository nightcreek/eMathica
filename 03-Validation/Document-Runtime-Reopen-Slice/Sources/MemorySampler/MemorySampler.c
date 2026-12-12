#include "MemorySampler.h"
#include <sys/resource.h>
#if defined(__APPLE__)
#include <mach/mach.h>
#include <malloc/malloc.h>
#elif defined(__linux__)
#include <malloc.h>
#include <stdio.h>
#include <unistd.h>
#endif
ReopenMemorySample reopen_memory_sample(void) {
    ReopenMemorySample result = {0, 0, 0};
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
#if defined(__APPLE__)
    malloc_statistics_t statistics;
    malloc_zone_statistics(NULL, &statistics);
    result.live_heap = statistics.size_in_use;
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS) result.resident = info.resident_size;
    result.peak_resident = usage.ru_maxrss;
#elif defined(__linux__)
    struct mallinfo2 info = mallinfo2();
    result.live_heap = info.uordblks + info.hblkhd;
    FILE *file = fopen("/proc/self/statm", "r");
    unsigned long total, resident;
    if (file && fscanf(file, "%lu %lu", &total, &resident) == 2) result.resident = resident * sysconf(_SC_PAGESIZE);
    if (file) fclose(file);
    result.peak_resident = usage.ru_maxrss * 1024;
#endif
    return result;
}
