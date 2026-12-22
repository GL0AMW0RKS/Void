#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
voidc() { "$root/scripts/voidc" "$@"; }
case $(uname) in
 Darwin) host=mac; lib="$tmp/libvoid_api.dylib"; shared=(-dynamiclib); plugin=(-bundle -undefined dynamic_lookup); jni=darwin ;;
 Linux) host=linux; lib="$tmp/libvoid_api.so"; shared=(-shared -fPIC); plugin=(-shared -fPIC); jni=linux ;;
 *) exit 2 ;;
esac
export VOID_LIB="$lib"
voidc build --target="$host" --emit=shared examples/bindings/api.void -o "$lib"
voidc bindings examples/bindings/api.void -o "$tmp"
test "$(voidc run examples/bindings/api.void examples/bindings/main.py)" = "42 3.0"
echo "PASS Hosted Python Entry"
if command -v node; then
  test "$(voidc run examples/bindings/api.void examples/bindings/main.ts)" = "42 3"
  echo "PASS Hosted TypeScript Entry"
fi
if [[ -d /opt/homebrew/opt/openjdk@21 || -n ${JAVA_HOME:-} ]]; then
  test "$(voidc run examples/bindings/api.void examples/bindings/Main.java)" = "42 3.0"
  echo "PASS Hosted Java Entry"
fi
if command -v swiftc && command -v rustc; then
  test "$(voidc run examples/polyglot)" = 42
  echo "PASS Swift -> Void -> C++ -> Rust -> C"
fi
cd "$tmp"
python3 - <<'PY'
import os,void_api
api=void_api.load(os.environ["VOID_LIB"])
assert api.combine(8,2)==42 and api.scale(2)==3
PY
echo PASS Python
if command -v ruby; then
  ruby -r ./void_api.rb -e 'abort unless VoidAPI.combine(8,2)==42 && VoidAPI.scale(2.0)==3.0'
  echo PASS Ruby
fi
if command -v node; then
  inc=${NODE_INCLUDE:-$(dirname "$(command -v node)")/../include/node}
  cc "${plugin[@]}" -I"$inc" node.c "$lib" -o void_api.node
  node -e 'const v=require("./void_api.js");require("assert")(v.combine(8n,2n)===42n && v.scale(2)===3);require("assert").throws(()=>v.combine(1n<<80n,1n))'
  echo PASS Node
fi
if command -v lua; then
  inc=${LUA_INCLUDE:-$(dirname "$(command -v lua)")/../include/lua}
  cc "${plugin[@]}" -I"$inc" lua.c "$lib" -o void_api.so
  lua -e 'local v=require("void_api");assert(v.combine(8,2)==42 and v.scale(2)==3)'
  echo PASS Lua
fi
if [[ -z ${JAVA_HOME:-} && -d /opt/homebrew/opt/openjdk@21 ]]; then JAVA_HOME=/opt/homebrew/opt/openjdk@21; fi
if [[ -n ${JAVA_HOME:-} ]]; then
  export VOID_JNI="$tmp/jnilib.so"
  cc "${shared[@]}" -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/$jni" jni.c "$lib" -o "$VOID_JNI"
  echo 'class Check {public static void main(String[] a){if(VoidAPI.combine(8,2)!=42||VoidAPI.scale(2)!=3)throw new Error();}}' > Check.java
  "$JAVA_HOME/bin/javac" VoidAPI.java Check.java
  "$JAVA_HOME/bin/java" Check
  echo PASS Java
fi
if command -v rustc; then
  echo 'mod void_api; fn main(){unsafe{assert_eq!(void_api::combine(8,2),42);assert_eq!(void_api::scale(2.),3.);}}' > check.rs
  rustc check.rs -L . -l void_api -o rscheck
  LD_LIBRARY_PATH="$tmp" ./rscheck
  echo PASS Rust
fi
if command -v swiftc; then
  echo 'precondition(combine(8,2)==42 && scale(2)==3)' > main.swift
  swiftc main.swift VoidAPI.swift "$lib" -o swcheck
  LD_LIBRARY_PATH="$tmp" ./swcheck
  echo PASS Swift
fi
if command -v dart; then
  echo "import 'dart:ffi'; import 'void_api.dart'; void main(){final v=VoidAPI(DynamicLibrary.open('$lib')); if(v.combine(8,2)!=42||v.scale(2)!=3)throw 'mismatch';}" > check.dart
  # The Flutter launcher updates its own SDK cache even for `dart file.dart`,
  # which fails in a read-only sandbox. Invoke the bundled SDK binary directly
  # and keep every per-user cache inside the test directory.
  dart_bin=$(command -v dart)
  dart_dir=$(cd "$(dirname "$dart_bin")" && pwd -P)
  if [[ -x $dart_dir/cache/dart-sdk/bin/dart ]]; then
    dart_bin=$dart_dir/cache/dart-sdk/bin/dart
  fi
  mkdir -p "$tmp/dart-home" "$tmp/dart-pub"
  HOME="$tmp/dart-home" PUB_CACHE="$tmp/dart-pub" "$dart_bin" check.dart
  echo PASS Dart
fi
if command -v go; then
  mkdir api
  cp void_api.{go,h} api/
  echo 'package voidapi; import "testing"; func TestVoid(t *testing.T){if Call_combine(8,2)!=42 || Call_scale(2)!=3 {t.Fatal("mismatch")}}' > api/api_test.go
  (cd api && GO111MODULE=off CGO_LDFLAGS="$lib" LD_LIBRARY_PATH="$tmp" go test)
  echo PASS Go
fi
