// G5/G8: use upstream implementations unchanged inside the timed loops.
#include <simdjson.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <iostream>
#include "plan.hpp"
#include "upstream.hpp"

using Answer = top_tweet::top_tweet_result<std::string_view>;
using Input = simdjson::padded_string;
using Clock = std::chrono::steady_clock;

struct ProjectedTop {
    simdjson::ondemand::parser parser;
    bool run(Input& input, int64_t limit, Answer& out) {
        Generated plan;
        const std::vector<Tweet> unused; // Query ABI also accepts backing rows.
        uint32_t ordinal = 0;
        out.retweet_count = -1;
        simdjson::ondemand::value name, text;
        auto doc = parser.iterate(input);
        for (auto row : doc["statuses"]) {
            auto body = row["text"];
            auto author = row["user"]["screen_name"];
            int64_t score = row["retweet_count"];
            if (score >= 0 && score <= limit) {
                if (score > UINT32_MAX) throw std::overflow_error("state score exceeds u32");
                Tweet item{0, uint32_t(score), UINT32_MAX - 1 - ordinal};
                plan.add(item);
                if (plan.top(unused, 0) == item.reverse_index) {
                    name = std::move(author);
                    text = std::move(body);
                    out.retweet_count = score;
                }
            }
            if (++ordinal == UINT32_MAX) throw std::overflow_error("state ID exhausted");
        }
        if (out.retweet_count < 0) return false;
        out.screen_name = name;
        out.text = text;
        return true;
    }
};

struct Expected {
    int64_t score = -1;
    std::string name, text;
};

Expected reference(Input& input, int64_t limit) {
    simdjson::dom::parser parser;
    auto doc = parser.parse(input);
    Expected out;
    for (simdjson::dom::element row : doc["statuses"].get_array()) {
        int64_t score = row["retweet_count"].get_int64();
        if (score <= limit && score >= out.score) {
            out.score = score;
            out.name = row["user"]["screen_name"].get_string().value();
            out.text = row["text"].get_string().value();
        }
    }
    return out;
}

template<class Impl>
double measure(Impl& impl, Input& input, const Expected& expected) {
    auto start = Clock::now();
    for (int i = 0; i < 200; ++i) {
        Answer result;
        if (!impl.run(input, 60, result) || result.retweet_count != expected.score ||
            result.screen_name != expected.name || result.text != expected.text)
            throw std::runtime_error("incorrect top tweet");
    }
    return std::chrono::duration<double, std::micro>(Clock::now()-start).count()/200;
}

// Diagnostic only. Time the common parser entry without executing a query.
double measure_entry(simdjson::ondemand::parser& parser, Input& input) {
    auto start = Clock::now();
    for (int i = 0; i < 200; ++i) {
        simdjson::ondemand::document doc;
        if (parser.iterate(input).get(doc)) throw std::runtime_error("parser entry failed");
    }
    return std::chrono::duration<double, std::micro>(Clock::now()-start).count()/200;
}

int main(int argc, char** argv) {
    if (argc != 2) return 2;
    auto input = Input::load(argv[1]).value();
    auto expected = reference(input, 60);
    top_tweet::simdjson_ondemand a;
    top_tweet::simdjson_ondemand_forward_only b;
    ProjectedTop c;
    simdjson::ondemand::parser entry;
    std::array<std::vector<double>,4> times;
    for (int round = -1; round < 9; ++round) {
        for (int j = 0; j < 4; ++j) {
            int i = (round + j + 4) % 4;
            double us = i == 0 ? measure(a,input,expected) :
                        i == 1 ? measure(b,input,expected) :
                        i == 2 ? measure(c,input,expected) : measure_entry(entry,input);
            if (round >= 0) times[i].push_back(us);
        }
    }
    const char* labels[] = {"upstream-ondemand","upstream-forward","generated-projection","parser-entry-only"};
    for (int i = 0; i < 4; ++i) {
        auto& t = times[i];
        std::sort(t.begin(),t.end());
        std::cout << labels[i] << " us/document=" << t[4] << " range="
                  << t.front() << ".." << t.back() << '\n';
    }
}
