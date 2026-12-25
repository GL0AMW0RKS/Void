; For n=1000q+r and E=1000*M-2^S, n*M/2^S equals
; q + (r + n*E/2^S)/1000. Check 0 <= n*E/2^S < 1 over u32,
; and that M fits a positive signed imm32 (so n*M fits signed i64).
%define NS_PREFIX_BYTES (4295*5)
%define NS_LONG_MIN 1000000
%define NS_DEC_SHIFT 38
%define NS_DEC_MUL 274877907
%define NS_DEC_ERROR (1000*NS_DEC_MUL - (1 << NS_DEC_SHIFT))
%if NS_DEC_SHIFT < 1 || NS_DEC_SHIFT > 40 || NS_DEC_MUL < 1 || NS_DEC_MUL > 0x7fffffff
    %error Invalid decimal reciprocal encoding
%elif NS_DEC_ERROR < 0 || NS_DEC_ERROR > (((1 << NS_DEC_SHIFT)-1) / 0xffffffff)
    %error Decimal reciprocal fails u32 quotient bound
%endif

; State arena shared by the PE, ELF and Mach-O loaders.
%define NS_SLOTS 131072
%define NS_FIELDS 16
%define NS_QUERIES 8
%define NS_GROUPS 4096
%define NS_VARS 128
%define NS_COUNT 512
%define JT_OUTLIER (NS_COUNT+4) ; XOR of slots with a non-affine tie
%define NS_DIRTY 520
; Per-query runtime decisions occupy the gap before the RNG state.
%define NS_ACTIVE 528
%define NS_PROMOTIONS 532
%define NS_DEMOTIONS 536
%define NS_CHANGES 540
%define NS_ORDER 572 ; nonzero while a single group has a proven ordered suffix
%define NS_RNG 576
%if NS_CHANGES + NS_QUERIES*4 > NS_ORDER
    %error Query counters overlap RNG
%endif
%define NS_TEMPERED (NS_RNG+624*4)
%define NS_LIVE (NS_TEMPERED+624*4)
%define NS_COL (NS_LIVE+NS_SLOTS)
%define NS_BEST (NS_COL+NS_FIELDS*NS_SLOTS*4)
%define NS_STEPS (NS_BEST+NS_QUERIES*NS_GROUPS*8)
%define NS_PLAN (8+NS_QUERIES*20)
%define NS_RATES (NS_PLAN+8)
; Single-group queries reuse the unused part of their answer table.
%define NS_BLOCK_SHIFT 7
%define NS_BLOCKS (NS_SLOTS >> NS_BLOCK_SHIFT)
%define NS_PENDING (NS_BLOCKS*16)
%define NS_SPARSE (NS_PENDING+4) ; partial repairs since the last full rebuild
%define NS_BLOCK_QUEUED (NS_PENDING+8)
%define NS_QUEUE (NS_BLOCK_QUEUED+NS_BLOCKS)
%if NS_QUEUE+NS_BLOCKS*4 > NS_GROUPS*8
    %error Block summaries exceed the answer table
%endif


; Small fixed entry table at r13 for reserving an entire output row.
%define NS_LINE_FLUSH 5
%define NS_LINE_TABLE 10
%define NS_LINE_RESERVED 18

; Private to the single-threaded state program. Keep 64-bit fields aligned.
%define JT_BASE ((NS_STEPS+NS_FIELDS*4+7) & ~7)
%define JT_OS       (JT_BASE+0)
%define JT_LIVE     (JT_BASE+4)
%define JT_BIAS     (JT_BASE+8)
%define JT_OTHER    (JT_BASE+12)
%define JT_HOT      (JT_BASE+16)
%define JT_STATE    (JT_BASE+20) ; 0 cold, 1 packed, 2 affine, -1 disabled
%define JT_RUNS     (JT_BASE+24)
%define JT_ROUNDS   (JT_BASE+28)
%define JT_WINNER   (JT_BASE+32)
%define JT_HITS     (JT_BASE+36)
%define JT_MISSES   (JT_BASE+40)
%define JT_REJECT   (JT_BASE+44)
%define JT_PTR      (JT_BASE+48) ; baseline plus three generated loops
%define JT_COST     (JT_BASE+80)
%define JT_LEFT     (JT_BASE+112)
%define JT_GENERATED (JT_BASE+116)
%define JT_VECTOR   (JT_BASE+120)
%define JT_SCATTER  (JT_BASE+124)
%define JT_SIZE     128
; Single-query, single-group only. A second reduction family keeps its
; own probes, remaining lifetime and pointers in the unused table tail.
%define JT_ALT (NS_BEST+NS_GROUPS*8-JT_SIZE)
%define JT_DELTA (JT_ALT-JT_BASE)
%define NS_DRIFT (JT_ALT-24) ; delta column tag, row count and four u32 coefficients
%define NS_OVERRIDE (NS_DRIFT-4) ; value for a single mutable tie slot
%if NS_BEST+NS_QUEUE+NS_BLOCKS*4 > NS_OVERRIDE
    %error Alternate search state overlaps the dirty block queue
%endif
; Single-query group membership. Untouched bitmap pages stay demand-zero.
%define NS_BYTES (JT_BASE+JT_SIZE)
%define NS_EXIT_STATUS (NS_BYTES+4) ; state main result, separate from output count
%define GM_BASE (NS_BYTES+8+65536)
%define GM_READY GM_BASE ; 0 cold, 1 flat, 2 bitmap, 3 dense, 4 cyclic
%define GM_STRIDE 5       ; implicit membership by slot mod group count
%define GM_REBUILD 6      ; a moved member requires materialization
%define GM_CURRENT (GM_BASE+4)
%define GM_DIRTY (GM_BASE+8)
%define GM_REPAIRS (GM_BASE+16)
%define GM_BYPASS (GM_BASE+20)
%define GM_GROUPS 64
%define GM_SHIFT 14
%if (1 << GM_SHIFT)*8 != NS_SLOTS
    %error Group bitmap stride does not match slot limit
%endif
%define GM_FIRST (GM_BASE+24)
%define GM_WRAP GM_FIRST ; no bitmap scan while operating in cyclic mode
%define GM_END (GM_BASE+28)
%define GM_INDEXED (GM_BASE+32)
%define GM_TOUCH (GM_INDEXED+8)
%define GM_SUMMARY (GM_TOUCH+GM_GROUPS*8)
%define GM_CHUNK_SHIFT 11
%if (NS_SLOTS >> GM_CHUNK_SHIFT) != 64
    %error Group summaries require 64 chunks
%endif
%define GM_TRIED (GM_SUMMARY+GM_GROUPS*64*8)
%define GM_ORDER (GM_TRIED+8)
%define GM_HEAD (GM_ORDER+8)
%define GM_LAST (GM_HEAD+GM_GROUPS*4)
%define GM_STEP (GM_LAST+GM_GROUPS*4)
%define GM_LIMIT (GM_STEP+GM_GROUPS*4)
%define GM_BITS (GM_LIMIT+GM_GROUPS*8)
