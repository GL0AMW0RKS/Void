#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
arch=${1:-$(uname -m)}
[[ $arch != aarch64 ]] || arch=arm64
for src in examples/[01]*.void compiler/tests/e2e/{83_closures,100*,101*,102*,103*,104_type_alias,map_strings}.void; do
    echo "$arch $src"
    input="$src"
    if [[ $src == compiler/tests/e2e/* ]] && grep -Fxq "${src##*/}" compiler/tests/e2e/legacy-0.3.txt; then
        input="$tmp/legacy.void"
        { echo '// @void03'; cat "$src"; } > "$input"
    fi
    scripts/voidc build --arch="$arch" "$input" -o "$tmp/demo"
    file "$tmp/demo" | grep -Eq "${arch}|$(if [[ $arch == arm64 ]]; then echo aarch64; else echo x86-64; fi)"
    args=()
    case $(basename "$src") in
        01*) expected='hello, void';;
        02*) expected='1\n2\nFizz\n4\nBuzz\nFizz\n7\n8\nFizz\nBuzz\n11\nFizz\n13\n14\nFizzBuzz';;
        03*) expected=25;;
        04*) expected='hello, void\n11\n1\nhello, void!\n';;
        05*) args=("$tmp/out file"); expected='9\n1\nline one\nline two';;
        06*) expected='2.000000\n1.414213\n12\n3.500000';;
        07*) expected='31\n9\n100\n3\n2';;
        08*) args=('two words' 'three'); expected='2\ntwo words\nthree';;
        09*) expected='score 30\nerror 1\nerror 2';;
        10_*) expected='3\n3\n2\n0';;
        11_*) expected='0\n1\n2\n2';;
        12_*) expected='2\n5';;
        13_*) expected='Void\nalice\nanonymous\n4';;
        *) args=(alpha beta gamma); cp "${src%.void}.expected" "$tmp/ref";;
    esac
    [[ $src != examples/* ]] || printf '%b\n' "$expected" > "$tmp/ref"
    printf 'one  two\n  three\tfour five\n' | "$tmp/demo" "${args[@]}" > "$tmp/out"
    diff -u "$tmp/ref" "$tmp/out"
done
