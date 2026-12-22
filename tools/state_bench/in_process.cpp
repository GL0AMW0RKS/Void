// The same C++ functions used by the standalone controls. Time from
// function entry through the last write. No process launch in the sample.
#define VOID_IN_PROCESS
#include "shapes.cpp"
#include <chrono>
#include <cstdlib>
#include <vector>
#include <unistd.h>

extern "C" int void_run_items(int output_fd);

using Clock = std::chrono::steady_clock;
using Task = void (*)();

#ifdef VOID_COMPARE_TUNING
extern "C" int void_run_items_jit(int);
extern "C" int void_run_items_plain(int);
extern "C" int void_run_items_eager(int);
extern "C" int void_run_items_delayed(int);
extern "C" int void_run_items_exceptions(int);
extern "C" int void_run_items_physical(int);
extern "C" int void_run_items_triplets(int);
#endif
template<int (*entry)(int)> static void invoke_void() {
    if (entry(STDOUT_FILENO)) std::abort();
}
static void invoke_sparse() {
    if (__builtin_cpu_supports("sse4.1")) run<sparse>();
    else run<tick<false>>();
}

#ifdef VOID_PROFILE
extern "C" int void_run_items_queries(int);
extern "C" int void_run_items_setup(int);
extern "C" int void_run_items_empty(int);
static constexpr Task tasks[] = {
    invoke_void<void_run_items>, invoke_void<void_run_items_queries>,
    invoke_void<void_run_items_setup>, invoke_void<void_run_items_empty>
};
static constexpr const char* names[] = {"full","queries","setup","empty"};
#else
static constexpr Task tasks[] = {
    invoke_void<void_run_items>, run<tick<false>>, run<tick<true>>, invoke_sparse, analytic<line>, analytic<table_line>,
#ifdef VOID_COMPARE_TUNING
    invoke_void<void_run_items_jit>, invoke_void<void_run_items_plain>,
    invoke_void<void_run_items_eager>, invoke_void<void_run_items_delayed>,
    invoke_void<void_run_items_exceptions>, invoke_void<void_run_items_physical>,
    invoke_void<void_run_items_triplets>,
#endif
};
static constexpr const char* names[] = {"Void","packed","split","sparse","analytic","table",
#ifdef VOID_COMPARE_TUNING
    "jit","plain","eager","delayed","exceptions","physical","triplets",
#endif
};
#endif
constexpr unsigned cases = sizeof(tasks)/sizeof(*tasks);

static_assert(cases == sizeof(names)/sizeof(*names));

static void invoke(unsigned i) {
    cursor = output;
    tasks[i]();
    if (std::fflush(stdout) || std::ferror(stdout)) std::abort();
}

int main(int argc,char** argv) {
    if (argc!=2) return 2;
    if (std::string_view(argv[1])=="verify") {
        if (!void_run_items(-1)) return 3;
        for (unsigned pass=0; pass<2; ++pass)
            for (unsigned i=0; i<cases; ++i) invoke(i);
        return 0;
    }
    unsigned rounds = std::strtoul(argv[1],nullptr,10);
    if (!rounds || rounds>100000) return 2;
    std::vector<double> samples[cases];
    for (unsigned i=0;i<cases;++i) {
        samples[i].reserve(rounds);
        invoke(i);
    }
    for (unsigned round=0; round<rounds; ++round) {
        for (unsigned k=0;k<cases;++k) {
            unsigned i=(round+(round/cases%2 ? cases-1-k : k))%cases;
            auto begin = Clock::now();
            invoke(i);
            auto end = Clock::now();
            samples[i].push_back(std::chrono::duration<double,std::milli>(end-begin).count());
        }
    }
    for (unsigned i=0;i<cases;++i) {
        std::fprintf(stderr,"%s",names[i]);
        for (double ms:samples[i]) std::fprintf(stderr," %.6f",ms);
        std::fputc('\n',stderr);
    }
}
