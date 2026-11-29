function ftest --description '指定ディレクトリ内の test_*.fish または指定テストファイルを実行する'
    set -l scr_ver "0.1.0"
    set -l scrname (basename -s .fish (status -f))

    argparse -n $scrname 'h/help' 'v/version' -- $argv
    or return 1

    if set -q _flag_help
        echo "Usage: $scrname [-h|--help] [-v|--version] [target]"
        echo ""
        echo "Options:"
        echo "  -h, --help     このヘルプを表示します"
        echo "  -v, --version  バージョンを表示します"
        echo ""
        echo "Arguments:"
        echo "  target         テストディレクトリ（デフォルト: ./tests）または単一の .fish ファイル"
        return 0
    end

    if set -q _flag_version
        echo "$scrname: $scr_ver"
        return 0
    end

    set -l target (test (count $argv) -ge 1; and echo $argv[1]; or echo "./tests")
    set -l resolved (path resolve "$target")

    set -l test_files
    if test -f "$resolved"
        set test_files "$resolved"
    else if test -d "$resolved"
        set test_files "$resolved"/test_*.fish
        if test (count $test_files) -eq 0
            echo "No test_*.fish files found in: $resolved" >&2
            return 1
        end
    else
        echo "Test target not found: $target" >&2
        return 1
    end

    set -g pass_count 0
    set -g fail_count 0

    function _pass --argument-names label
        set -g pass_count (math $pass_count + 1)
        echo (set_color green)"  PASS"(set_color normal) " $label"
    end

    function _fail --argument-names label
        set -l detail $argv[2..-1]
        set -g fail_count (math $fail_count + 1)
        echo (set_color red)"  FAIL"(set_color normal) " $label" >&2
        for line in $detail
            echo "    $line" >&2
        end
    end

    function assert_eq --argument-names expected actual label
        if test "$expected" = "$actual"
            _pass "$label"
        else
            _fail "$label" "expected: $expected" "actual  : $actual"
        end
    end

    function assert_status --argument-names expected_code actual_code label
        if test "$expected_code" -eq "$actual_code"
            _pass "$label"
        else
            _fail "$label" "expected status: $expected_code" "actual status  : $actual_code"
        end
    end

    function assert_contains --argument-names needle haystack label
        if string match -q -- "*$needle*" "$haystack"
            _pass "$label"
        else
            _fail "$label" "expected substring: $needle" "in actual         : $haystack"
        end
    end

    function assert_empty --argument-names actual label
        if test -z "$actual"
            _pass "$label"
        else
            _fail "$label" "expected empty, but got: $actual"
        end
    end

    function assert_not_empty --argument-names actual label
        if test -n "$actual"
            _pass "$label"
        else
            _fail "$label" "expected non-empty, but got empty"
        end
    end

    for f in $test_files
        echo (set_color blue)(basename $f)":"(set_color normal)

        if not fish --no-execute "$f" > /dev/null 2>&1
            _fail "構文チェック失敗: "(basename $f) "fish --no-execute でエラーが発生しました"
            continue
        end

        functions -q setup;    and functions -e setup
        functions -q teardown; and functions -e teardown

        source "$f"

        set -l file_test_funcs (functions -n | string match -r '^test_\S+')
        for fn in $file_test_funcs
            functions -q setup; and setup
            $fn
            functions -q teardown; and teardown
        end

        if test (count $file_test_funcs) -gt 0
            functions -e $file_test_funcs
        end
    end

    echo "---"
    echo "Passed: $pass_count, Failed: $fail_count"

    if test $fail_count -gt 0
        return 1
    end

    functions -e _pass _fail assert_eq assert_status assert_contains assert_empty assert_not_empty
end
