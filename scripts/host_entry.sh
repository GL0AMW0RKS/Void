#!/usr/bin/env bash
# Launch a hosted-language entry script against the compiled native shared library.
# Sourced by scripts/voidc with: root, host, cc, out, bind, entry, tmp.
export VOID_LIB="$out"
export VOID_BINDINGS="$bind"
export PYTHONPATH="$bind${PYTHONPATH:+:$PYTHONPATH}"
export RUBYLIB="$bind${RUBYLIB:+:$RUBYLIB}"
export NODE_PATH="$bind${NODE_PATH:+:$NODE_PATH}"
export LD_LIBRARY_PATH="$bind${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

build_plugin() {
    local src=$1 dst=$2 jni=${3:-}
    shift $(( $# >= 3 ? 3 : $# ))
    local pflags=(-shared -fPIC)
    if [[ $host == mac ]]; then
        if [[ $jni ]]; then pflags=(-dynamiclib); else pflags=(-bundle -undefined dynamic_lookup); fi
    fi
    "$cc" "${pflags[@]}" "$@" "$bind/$src" "$out" -o "$bind/$dst"
}

find_include() {
    local rt=$1 var=$2 bin
    if [[ -n ${!var:-} ]]; then printf '%s' "-I${!var}"; return; fi
    bin=$(command -v "$rt") || fail "$rt missing from PATH"
    printf '%s' "-I$(dirname "$bin")/../include/$rt"
}

ext=${entry##*.}
case $ext in
    py) "${PYTHON:-python3}" "$entry";;
    rb) ruby "$entry";;
    php) php "$entry";;
    dart)
        cp "$entry" "$bind/_entry.dart"
        dart "$bind/_entry.dart";;
    js|cjs|ts)
        build_plugin node.c void_api.node "" "$(find_include node NODE_INCLUDE)"
        node "$entry";;
    lua)
        build_plugin lua.c void_api.so "" "$(find_include lua LUA_INCLUDE)"
        export LUA_CPATH="$bind/?.so;${LUA_CPATH:-;}"
        lua "$entry";;
    java|kt|scala)
        jhome=${JAVA_HOME:-}
        if [[ -z $jhome && $host == mac && -d /opt/homebrew/opt/openjdk@21 ]]; then
            jhome=/opt/homebrew/opt/openjdk@21
        fi
        if [[ -z $jhome ]] && command -v javac >/dev/null 2>&1; then
            jhome=$(cd "$(dirname "$(command -v javac)")/.." && pwd)
        fi
        [[ -n $jhome && -d "$jhome/include" ]] || fail 'set JAVA_HOME to a JDK with JNI headers'
        jos=linux; [[ $host != mac ]] || jos=darwin
        build_plugin jni.c void_jni.so 1 -I"$jhome/include" -I"$jhome/include/$jos"
        export VOID_JNI="$bind/void_jni.so"
        "$jhome/bin/javac" -d "$bind" "$bind/VoidAPI.java"
        cls=$(basename "$entry")
        cls=${cls%.*}
        if [[ $ext == java ]]; then
            "$jhome/bin/javac" -cp "$bind" -d "$bind" "$entry"
            "$jhome/bin/java" -cp "$bind" "$cls"
        elif [[ $ext == kt ]]; then
            kotlinc -cp "$bind" -d "$bind" "$entry"
            kotlin -cp "$bind" "${cls}Kt"
        else
            scalac -cp "$bind" -d "$bind" "$entry"
            scala -cp "$bind" "$cls"
        fi;;
    *) fail "unsupported hosted entry $entry";;
esac
