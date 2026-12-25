#ifndef VOID_ARM64_STATE_RUNTIME_H
#define VOID_ARM64_STATE_RUNTIME_H
#include <stddef.h>
#include <stdint.h>
/* Caller-owned 16-byte aligned, zero-initialized-by-init arena (query
 * descriptors must not alias it). The table
 * stores u32 columns separately and a byte per slot for liveness.
 * The runtime is single-threaded. Return -1 on invalid input; query returns
 * the existing language's UINT32_MAX empty sentinel, UINT64_MAX on error. */
typedef struct {
    uint32_t group, score, tie, maximize, groups;
} void_a64_state_query_desc;
size_t void_a64_state_size(uint32_t capacity, uint32_t fields);
int void_a64_state_init(void *table, size_t bytes, uint32_t capacity,
                       uint32_t fields, const void_a64_state_query_desc *queries,
                       uint32_t nqueries);
int void_a64_state_put(void *table, uint32_t slot, const uint32_t *values);
int void_a64_state_update(void *table, uint32_t slot, uint32_t field, uint32_t value);
int void_a64_state_delete(void *table, uint32_t slot);
uint64_t void_a64_state_query(void *table, uint32_t query, uint32_t group);
int void_a64_state_each(void *table, uint32_t dst, uint32_t src);
/* Only apply to consecutive each statements without intermediate observers.
 * steps==0 performs no field validation, matching a zero-iteration loop. */
int void_a64_state_drift(void *table, uint32_t dst, uint32_t src, uint32_t steps);
/* Verify existing values are base + slope*slot (mod 2^32) for every live
 * row, then retain affine coefficients. Fused drift maintains virtual pairs;
 * queries read coefficients directly, dump/put/update materialize them.
 * -1 if unsupported or
 * the proposed coefficients do not match; prior logical values unchanged. */
int void_a64_state_virtualize(void *table, uint32_t field, uint32_t base, uint32_t slope);
/* Discover coefficients from live slots 0 and 1, then use the verified guard.
 * An already virtual field succeeds without reading stale physical data. */
int void_a64_state_try_virtualize(void *table, uint32_t field);
/* Diagnostic snapshot for newest indexed arena tier. Counters are u64
 * and may wrap; mode 0=cold epoch fallback, 1=warm indexed maintenance,
 * 2=single-query membership repair enabled.
 * scans counts uncached lookups (including guarded endpoint shortcuts). */
typedef struct {
    uint64_t cache_hits, scans, improved_winners, dirty_groups,
             preserved_keys, epoch_invalidations, mode, membership_repairs;
} void_a64_state_stats;
int void_a64_state_tune_stats(void *table, void_a64_state_stats *out);
/* Exact normalized packed score/tie minimum for a dense affine sequence
 * of n (1..131072) rows; maximize is 0 or 1. Values wrap modulo 2^32. */
uint64_t void_a64_state_affine_key(uint32_t n, uint32_t score_slope,
    uint32_t score_base, uint32_t tie_slope, uint32_t tie_base, uint32_t maximize);
/* Callback may read the table, but must not mutate or destroy it. */
typedef int (*void_a64_state_row_fn)(void *ctx, uint32_t slot,
                                   const uint32_t *values, uint32_t fields);
int void_a64_state_dump(void *table, void_a64_state_row_fn fn, void *ctx);
/* Stable scalar operations; optimized lowering is separate. */
typedef struct { uint32_t index, words[624]; } void_a64_state_rng;
void void_a64_state_seed(void_a64_state_rng *, uint32_t seed);
uint32_t void_a64_state_rand(void_a64_state_rng *);
/* Prefix effects are retained on a failing update, as in source loops. */
int void_a64_state_stream(void *table, uint32_t field,
                          const uint32_t *pairs, size_t count);
int void_a64_state_scatter(void *table, uint32_t field, void_a64_state_rng *,
                           uint32_t slot_mask, uint32_t value_mask, size_t count);
/* Fold group/score/tie rows into packed minima. Caller owns groups keys.
 * Input is contiguous three-u32 rows; maximize = 0 or 1. */
int void_a64_state_fold(uint64_t *keys, uint32_t groups, uint32_t maximize,
                        const uint32_t *rows, size_t count);
#endif
