#include <stdint.h>
typedef struct { uint64_t live_heap; uint64_t resident; uint64_t peak_resident; } ReopenMemorySample;
ReopenMemorySample reopen_memory_sample(void);
