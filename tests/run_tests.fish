function run_tests --description '指定ディレクトリ内の test_*.fish を実行する'
    set -l test_dir (test (count $argv) -ge 1; and echo $argv[1]; or echo "./tests")
    set -l resolved_dir (path resolve "$test_dir")

    if not test -d "$resolved_dir"
        echo "Test directory not found: $test_dir" >&2
        return 1
    end

    set -g pass_count 0
    set -g fail_count 0

    function _pass --argument-names label
        set -g pass_count (math $pass_count + 1)
        echo (set_color green)"  PASS"(set_color normal) " $label"
    end

    function _fail --argument-names label detail
        set -g fail_count (math $fail_count + 1)
        echo (set_color red)"  FAIL"(set_color normal) " $label" >&2
        if test -n "$detail"
            printf "%s\n" "$detail" | sed 's/^/    /' >&2
        end
    end

    function assert_eq --argument-names expected actual label
        if test "$expected" = "$actual"
            _pass "$label"
        else
            _fail "$label" (printf "expected: %s\nactual  : %s" "$expected" "$actual")
        end
    end

    function assert_status --argument-names expected_code actual_code label
        if test "$expected_code" -eq "$actual_code"
            _pass "$label"
        else
            _fail "$label" (printf "expected status: %s\nactual status  : %s" "$expected_code" "$actual_code")
        end
    end

    function assert_contains --argument-names needle haystack label
        if string match -q -- "*$needle*" "$haystack"
            _pass "$label"
        else
            _fail "$label" (printf "expected substring: %s\nin actual         : %s" "$needle" "$haystack")
        end
    end

    function assert_empty --argument-names actual label
        if test -z "$actual"
            _pass "$label"
        else
            _fail "$label" (printf "expected empty, but got: %s" "$actual")
        end
    end

    function assert_not_empty --argument-names actual label
        if test -n "$actual"
            _pass "$label"
        else
            _fail "$label" "expected non-empty, but got empty"
        end
    end


    set -l test_files "$resolved_dir"/test_*.fish
    if test (count $test_files) -eq 0
        echo "No test_*.fish files found in: $resolved_dir" >&2
        return 1
    end

    for f in $test_files
        source "$f"
        echo (set_color blue)(basename $f)":"(set_color normal)
    end

    set -l test_funcs (functions -n | string match -r '^test_\S+')
    for fn in $test_funcs
        $fn
    end

    echo "---"
    echo "Passed: $pass_count, Failed: $fail_count"

    if test $fail_count -gt 0
        return 1
    end
end
