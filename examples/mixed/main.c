#include <stdint.h>
#include <stdio.h>

extern int64_t weighted(int64_t, int64_t, int64_t, int64_t,
                        int64_t, int64_t, int64_t, int64_t);
extern int64_t triangular(int64_t);
extern int64_t adjusted(int64_t);

int main(void) {
    int64_t a = weighted(1, 2, 3, 4, 5, 6, 7, 8);
    int64_t b = triangular(11);
    int64_t c = adjusted(8);
    printf("%lld %lld %lld\n", (long long)a, (long long)b, (long long)c);
    return !(a == 204 && b == 55 && c == 212);
}
