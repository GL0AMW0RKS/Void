#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base=https://raw.githubusercontent.com/simdjson/simdjson/e341c8b43861b43de29c48ab65f292d997096953
fetch() {
    if [ -n "${VOID_SIMDJSON_FIXTURES:-}" ]; then
        cp "$VOID_SIMDJSON_FIXTURES/${1##*/}" "$tmp/$2"
    else
        curl -fsSL --retry 2 "$base/$1" -o "$tmp/$2"
    fi
}
fetch jsonexamples/twitter.json twitter.json
fetch benchmark/top_tweet/simdjson_ondemand.h original.hpp
(cd "$tmp" && shasum -a 256 -c -) <<'HASHES'
30721e496a8d73cfc50658923c34eb2c0fbe15ee6835005e43ee624d8dedf200  twitter.json
f4dce055a1d9e06a6d8b88fd364aca268871db041e0e0856d149f633b99cd782  original.hpp
HASHES
# Replace only the benchmark registration and harness type, retain both run bodies.
sed '/^BENCHMARK_TEMPLATE(/d' "$tmp/original.hpp" > "$tmp/upstream.hpp"
cat > "$tmp/top_tweet.h" <<'HEADER'
#pragma once
namespace top_tweet {
template<class S> struct top_tweet_result { int64_t retweet_count{}; S screen_name{}, text{}; };
}
HEADER
bash ../../../scripts/compile_state_adapter.sh tweets.vstate "$tmp"
prefix=${SIMDJSON_PREFIX:-/opt/homebrew/opt/simdjson}
"${CXX:-c++}" -std=c++17 -O3 -DNDEBUG -I"$prefix/include" -I"$tmp" top_tweet.cpp "$tmp/plan.s" -L"$prefix/lib" -lsimdjson -o "$tmp/bench"
"$tmp/bench" "$tmp/twitter.json"
