// Freestanding scan kernel for the same reprioritization workload.
// Volatile input allows the harness to set the size after compilation.
extern "C" { volatile long g_bound; }
struct Job { unsigned pool, id, priority; };
static Job jobs[65536];

extern "C" long entry() {
    long n = g_bound;
    if (n < 1 || n > 65536) return -1;
    for (unsigned i = 0; i < n; ++i) jobs[i] = {0, i, i};
    long checksum = 0;
    for (unsigned tick = 0; tick < 64; ++tick) {
        unsigned best = 0;
        for (unsigned i = 1; i < n; ++i)
            if (jobs[i].priority < jobs[best].priority) best = i;
        jobs[best].priority = n + tick;
        checksum += best;
    }
    return checksum;
}
