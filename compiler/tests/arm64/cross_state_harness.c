// Cross-compiler ABI oracle. This file is a test, not a compiler dependency.
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
extern int void_run_foods(int fd);
extern int void_feed_fragments(int fd, const uint32_t *words, size_t count);
int main(void) {
    // Overlapping visibility groups, depth ties, unoccupied groups.
    const uint32_t rows[] = {
        6, 7,30,5, 7,20,42, 7,20,3, 0,1,11, 2047,99,17, 0,9,4
    };
    if (void_feed_fragments(1,rows,sizeof rows / sizeof rows[0]) != 0) return 1;
    if (void_run_foods(1) != 0) return 2;
    return 0;
}
