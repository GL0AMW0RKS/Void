# Sourced by scripts/voidc. File enumeration and archives stay in the launcher.

case $cmd in
    version|--version) native_cli version;;
    check)
        json=0 target_file=
        while (( $# )); do
            case $1 in
                --json) json=1;;
                *) [[ -z $target_file ]] || fail 'check accepts one source file'; target_file=$1;;
            esac
            shift
        done
        [[ -n $target_file && -f $target_file ]] || fail 'check requires an existing .void file'
        if compile_void "$target_file" "$tmp/check.vir" >"$tmp/check.out" 2>&1; then
            if (( json )); then
                printf '{"ok":true,"file":"%s","diagnostics":[]}\n' "${target_file//\"/\\\"}"
            else
                echo "ok $target_file"
            fi
            exit 0
        fi
        err_line=$(grep -E '^line [0-9]+:[0-9]+:' "$tmp/check.out" | head -n 1 || true)
        if [[ -z $err_line ]]; then
            err_line=$(tail -n 1 "$tmp/check.out" | tr -d '\r')
        fi
        line_no=1 col_no=1 msg="$err_line"
        if [[ $err_line =~ ^line\ ([0-9]+):([0-9]+):\ (.*)$ ]]; then
            line_no="${BASH_REMATCH[1]}"
            col_no="${BASH_REMATCH[2]}"
            msg="${BASH_REMATCH[3]}"
        fi
        code="E0001" hint="Check syntax near line $line_no column $col_no."
        case "$msg" in
            *"undefined variable"*) code="E0025"; hint="Declare the variable with an explicit type annotation before use, e.g. x: int = 0.";;
            *"undefined function"*) code="E0026"; hint="Define the function, import its module, or declare it with extern fn.";;
            *"unknown struct field"*) code="E0027"; hint="Verify the field or method name on the struct definition or impl block.";;
            *"conflicting types"*) code="E0004"; hint="Ensure the assigned expression matches the variable's annotated type.";;
            *"wrong number of arguments"*) code="E0003"; hint="Match the call argument count to the function parameter list.";;
            *"return type does not match"*) code="E0011"; hint="Return a value matching the function's -> ReturnType annotation.";;
            *"argument type does not match"*) code="E0012"; hint="Pass an argument matching the parameter's annotated type.";;
            *"requires a type annotation"*) code="E0019"; hint="Add an explicit type annotation, e.g. name: int = value.";;
            *"requires -> Type"*) code="E0022"; hint="Add an explicit return type annotation -> Type on the function signature.";;
            *"does not satisfy its trait bound"*) code="E0024"; hint="Implement the required trait for the concrete type argument.";;
            *"missing a method required by the trait"*) code="E0023"; hint="Implement all methods declared in the trait inside the impl block.";;
            *"cannot reassign constant"*) code="E0016"; hint="Remove const if the binding needs to be mutated.";;
        esac
        if (( json )); then
            esc_file=${target_file//\\/\\\\}; esc_file=${esc_file//\"/\\\"}
            esc_msg=${msg//\\/\\\\}; esc_msg=${esc_msg//\"/\\\"}
            esc_hint=${hint//\\/\\\\}; esc_hint=${esc_hint//\"/\\\"}
            printf '{"ok":false,"file":"%s","diagnostics":[{"line":%s,"col":%s,"severity":"error","code":"%s","message":"%s","hint":"%s"}]}\n' \
                "$esc_file" "$line_no" "$col_no" "$code" "$esc_msg" "$esc_hint"
        else
            echo "$target_file:$line_no:$col_no: error[$code]: $msg" >&2
            echo "  hint: $hint" >&2
        fi
        exit 1;;
    new)
        [[ $# == 1 && ! -e $1 ]] || fail 'new requires an unused directory'
        name=$(basename "$1")
        [[ $name =~ ^[A-Za-z0-9_-]+$ ]] || fail 'use letters, digits, underscores or hyphens'
        mkdir -p "$1/src" "$1/tests"
        native_cli new "$1" "$name"
        for f in void.toml void.lock void.project.json src/main.void tests/basic_test.void; do
            [[ -s "$1/$f" ]] || fail "could not write $f"
        done;;
    test)
        project=${1:-.}
        [[ -d "$project/tests" ]] || fail 'missing tests directory'
        passed=0; failed=0
        for f in "$project"/tests/*.{void,v,vo,vd}; do
            [[ -f $f ]] || continue
            if "$root/scripts/voidc" run "$f"; then
                echo "ok $f"; passed=$((passed+1))
            else
                echo "FAIL $f"; failed=$((failed+1))
            fi
        done
        echo "$passed passed, $failed failed"
        (( failed == 0 ));;
    doc|pack)
        project= out=
        while (( $# )); do
            case $1 in
                -o|--output) (( $# >= 2 )) || fail 'missing destination'; out=$2; shift;;
                *) [[ -z $project ]] || fail 'expected one path'; project=$1;;
            esac
            shift
        done
        project=${project:-.}
        if [[ $cmd == pack ]]; then
            project=$(cd "$project" && pwd)
            name=$(basename "$project")
            out=${out:-"$project/$name.tar.gz"}
            files=()
            for f in void.project.json void.toml void.lock src tests; do
                [[ ! -e "$project/$f" ]] || files+=("./$name/$f")
            done
            # Flat projects use the same pack command as scaffolded projects.
            if (( ${#files[@]} == 0 )); then
                for f in "$project"/*.{void,v,vo,vd,c,cc,cpp,h,hpp}; do
                    [[ -f $f ]] || continue
                    files+=("./$name/${f##*/}")
                done
                (( ${#files[@]} )) || fail 'no project files'
                for f in README.md LICENSE build.sh web assets include lib dist; do
                    [[ ! -e "$project/$f" ]] || files+=("./$name/$f")
                done
            fi
            archive_out="$(cd "$(dirname "$out")" && pwd)/$(basename "$out")"
            exclude=()
            if [[ $archive_out == "$project/"* ]]; then
                exclude=(--exclude="./$name/${archive_out#"$project/"}")
            fi
            tar -czf "$tmp/archive" "${exclude[@]}" -C "$(dirname "$project")" "${files[@]}"
            mv "$tmp/archive" "$out"
        else
            out=${out:-build/doc}
            mkdir -p "$out"
            printf '<!doctype html><meta charset="utf-8"><h1>Void</h1>\n' > "$tmp/index"
            if [[ -d $project ]]; then base=$project; else base=$(dirname "$project"); fi
            find "$project" -type f -name '*.void' -print0 > "$tmp/list"
            while IFS= read -r -d '' f; do
                module=${f#"$base"/}; module=${module%.void}; module=${module//\//.}
                [[ $module =~ ^[A-Za-z0-9_.-]+$ ]] || fail "unsupported module name $module"
                page=${module//./_}.html
                [[ $page != index.html && ! -e "$tmp/page-$page" ]] || fail "duplicate page $page"
                native_cli doc "$f" "$tmp/page-$page"
                cp "$tmp/page-$page" "$out/$page"
                printf '<p><a href="%s">%s</a></p>\n' "$page" "$module" >> "$tmp/index"
            done < "$tmp/list"
            cp "$tmp/index" "$out/index.html"
        fi;;
    list|ps)
        proc_dir="${VOIDC_PROC_DIR:-/tmp/voidc-procs}"
        mkdir -p "$proc_dir"
        found=0
        printf '%-8s %-20s %-19s %s\n' "PID" "NAME" "STARTED" "SOURCE"
        for pf in "$proc_dir"/*.proc; do
            [[ -f "$pf" ]] || continue
            p_pid="" p_name="" p_src="" p_started=""
            while IFS='=' read -r k v; do
                case "$k" in
                    pid) p_pid="$v";;
                    name) p_name="$v";;
                    source) p_src="$v";;
                    started) p_started="$v";;
                esac
            done < "$pf"
            if [[ -n "$p_pid" ]] && kill -0 "$p_pid" 2>/dev/null; then
                printf '%-8s %-20s %-19s %s\n' "$p_pid" "$p_name" "$p_started" "$p_src"
                found=1
            else
                rm -f "$pf"
            fi
        done
        if (( found == 0 )); then
            echo "(no running voidc processes)"
        fi;;
    stop)
        (( $# >= 1 )) || fail 'stop requires a process name, PID, or "all" (use "voidc list" to inspect)'
        target_proc="$1"
        proc_dir="${VOIDC_PROC_DIR:-/tmp/voidc-procs}"
        mkdir -p "$proc_dir"
        stopped=0
        stop_one() {
            local pid="$1" pname="$2" pfile="$3"
            if kill -0 "$pid" 2>/dev/null; then
                kill -TERM "$pid" 2>/dev/null || true
                for _ in 1 2 3 4 5 6 7 8 9 10; do
                    kill -0 "$pid" 2>/dev/null || break
                    sleep 0.1
                done
                if kill -0 "$pid" 2>/dev/null; then
                    kill -KILL "$pid" 2>/dev/null || true
                fi
                echo "stopped $pname (pid $pid)"
                stopped=$((stopped + 1))
            fi
            [[ -z "$pfile" ]] || rm -f "$pfile"
        }
        for pf in "$proc_dir"/*.proc; do
            [[ -f "$pf" ]] || continue
            p_pid="" p_name="" p_src=""
            while IFS='=' read -r k v; do
                case "$k" in
                    pid) p_pid="$v";;
                    name) p_name="$v";;
                    source) p_src="$v";;
                esac
            done < "$pf"
            if [[ -z "$p_pid" ]] || ! kill -0 "$p_pid" 2>/dev/null; then
                rm -f "$pf"
                continue
            fi
            if [[ "$target_proc" == "all" || "$target_proc" == "$p_pid" || "$target_proc" == "$p_name" || "$target_proc" == "$p_src" || "$p_name" == *"$target_proc"* ]]; then
                stop_one "$p_pid" "$p_name" "$pf"
            fi
        done
        if (( stopped == 0 )) && [[ "$target_proc" =~ ^[0-9]+$ ]]; then
            if kill -0 "$target_proc" 2>/dev/null; then
                stop_one "$target_proc" "pid-$target_proc" ""
            fi
        fi
        if (( stopped == 0 )); then
            fail "no running process matching '$target_proc' (run 'voidc list' to see active processes)"
        fi;;
    build|bindings|run) return 0;;
    *) fail 'expected version, check, new, build, run, list, stop, test, pack, doc or bindings';;
esac
exit 0
