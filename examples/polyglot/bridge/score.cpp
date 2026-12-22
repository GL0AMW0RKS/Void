#include <cstdint>
extern "C" int64_t rust_score(int64_t);
extern "C" int64_t cpp_score(int64_t n) { return rust_score(n) * 2; }
