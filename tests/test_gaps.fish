set -g ftest_bin (path resolve (status dirname)/../bin/ftest)
set -g ftest_fn (path resolve (status dirname)/../functions/ftest.fish)

set -g tmpdir ""

function setup
    set -g tmpdir (mktemp -d)
end

function teardown
    if test -n "$tmpdir"; and test -d "$tmpdir"
        rm -rf "$tmpdir"
    end
    set -g tmpdir ""
end

function __run --description 'bin/ftest を子プロセスで実行して出力を返す'
    command fish -c "'$ftest_bin' $argv" 2>&1 | string collect
end

# ---- オプション
function test_unknown_option_returns_1
    set -l out (command fish -c "'$ftest_bin' --bogus" 2>&1 | string collect)
    set -l code $pipestatus[1]
    assert_status 1 $code "未知のオプションは終了ステータス1"
    assert_contains "--bogus" "$out" "エラーに未知のオプション名が出る"
end

function test_version_format
    set -l out (__run --version)
    string match -qr '^ftest: \d+\.\d+\.\d+$' -- "$out"
    assert_status 0 $status "バージョンは ftest: X.Y.Z の形式"
end

function test_help_shape_and_content
    set -l out (__run --help)
    assert_contains "Options:" "$out" "Options: がある"
    assert_contains "Arguments:" "$out" "Arguments: がある"
    assert_contains "-h, --help" "$out" "-h, --help の説明行がある"
    assert_contains "-V, --version" "$out" "-V, --version の説明行がある"
    assert_contains "最初の FAIL で実行を中断" "$out" "--abort の説明行がある"
    assert_contains "デフォルト: ./tests" "$out" "target の説明行がある"
end

# ---- 出力の形
function test_file_headers_and_separator
    printf '%s\n' 'function test_a' '    assert_eq 1 1 "A"' 'end' > "$tmpdir/test_a.fish"
    printf '%s\n' 'function test_b' '    assert_eq 2 2 "B"' 'end' > "$tmpdir/test_b.fish"
    set -l out (__run "'$tmpdir'")
    assert_contains "test_a.fish:" "$out" "1つ目のファイル名が見出しとして出る"
    assert_contains "test_b.fish:" "$out" "2つ目のファイル名が見出しとして出る"
    assert_contains (printf -- '---\nPassed: 2, Failed: 0') "$out" "区切り線の直後に集計が出る"
end

function test_abort_does_not_start_later_files
    printf '%s\n' 'function test_ng' '    assert_eq a b "NG"' 'end' > "$tmpdir/test_a.fish"
    printf '%s\n' 'function test_ok' '    assert_eq c c "OK"' 'end' > "$tmpdir/test_b.fish"
    set -l out (__run --abort "'$tmpdir'")
    assert_contains "test_a.fish:" "$out" "最初のファイルは始まる"
    set -l later (string split \n -- "$out" | string match -r 'test_b\.fish:')
    assert_empty "$later" "FAIL の後のファイルは見出しも出ない"
end

# ---- アサーション
function test_assert_status_rejects_non_integer_on_either_side
    printf '%s\n' \
        'function test_bad_actual' '    assert_status 1 abc "L1"' 'end' \
        'function test_bad_expected' '    assert_status abc 1 "L2"' 'end' > "$tmpdir/test_bad.fish"
    set -l out (__run "'$tmpdir'")
    set -l msgs (string split \n -- "$out" | string match -r '整数で指定してください')
    assert_eq 2 (count $msgs) "どちらが非整数でも専用メッセージが出る"
end

function test_assert_contains_treats_glob_literally
    printf '%s\n' 'function test_glob' '    assert_contains "a*c" "abc" "glob"' 'end' > "$tmpdir/test_glob.fish"
    set -l out (__run "'$tmpdir'")
    set -l summary (string split \n -- "$out" | string match -r '^Passed: .*')
    assert_eq "Passed: 0, Failed: 1" "$summary" "a*c は abc にマッチしない(assert_eq で確認)"
end

# ---- 後片付け(同じセッションで確かめる)
function test_session_is_left_clean_and_preexisting_tests_are_kept
    printf '%s\n' 'function test_x' '    assert_eq 1 1 "X"' 'end' > "$tmpdir/test_x.fish"
    set -l out (command fish -c "
        source '$ftest_fn'
        function test_preexisting; end
        ftest '$tmpdir' >/dev/null 2>&1
        functions -q test_x; and echo LEAK_test_x
        functions -q test_preexisting; and echo KEPT; or echo LEAK_lost_preexisting
        for fn in setup teardown __ftest_pass __ftest_fail assert_eq assert_status assert_contains assert_empty assert_not_empty
            functions -q \$fn; and echo LEAK_fn_\$fn
        end
        set -q __ftest_pass_count; and echo LEAK_pass_count
        set -q __ftest_fail_count; and echo LEAK_fail_count
        echo DONE" 2>&1 | string collect)
    assert_contains DONE "$out" "セッションの確認が最後まで走った"
    assert_contains KEPT "$out" "実行前から存在した test_* 関数は削除されない"
    assert_empty "$(string split \n -- "$out" | string match -r '^LEAK_')" "関数・変数・実行した test_* が残らない"
end

function test_teardown_does_not_leak_into_next_file
    printf '%s\n' 'function teardown' '    echo T >> "$LOGFILE"' 'end' 'function test_a' '    assert_eq 1 1 "A"' 'end' > "$tmpdir/test_a.fish"
    printf '%s\n' 'function test_b' '    assert_eq 2 2 "B"' 'end' > "$tmpdir/test_b.fish"
    LOGFILE="$tmpdir/log" command fish -c "'$ftest_bin' '$tmpdir'" >/dev/null 2>&1
    assert_eq 1 (count (cat "$tmpdir/log")) "teardown は定義したファイルの分だけ走る"
end

function test_coverage_session_is_left_clean
    mkdir -p "$tmpdir/proj/functions" "$tmpdir/proj/tests"
    printf '%s\n' \
        'function greet' \
        '    echo hi' \
        'end' >"$tmpdir/proj/functions/greet.fish"
    printf '%s\n' \
        'source (path resolve (status dirname)/../functions/greet.fish)' \
        'function test_greet' \
        '    assert_eq hi (greet) "挨拶"' \
        'end' >"$tmpdir/proj/tests/test_greet.fish"

    set -l out (command fish -c "
        source '$ftest_fn'
        cd '$tmpdir/proj'
        ftest --coverage >/dev/null 2>&1
        for fn in __ftest_cov_run __ftest_cov_report __ftest_cov_lcov __ftest_cov_rows __ftest_cov_instrument __ftest_cov_ranges __ftest_cov_is_fish
            functions -q \$fn; and echo LEAK_\$fn
        end
        echo DONE" 2>&1 | string collect)

    assert_contains DONE "$out" "セッションの確認が最後まで走った"
    set -l leaks (string split \n -- "$out" | string match -r '^LEAK_' | string collect)
    assert_empty "$leaks" "--coverage の後片付けでカバレッジ関数が残らない"
end

function test_helpers_and_globals_do_not_leak
    printf '%s\n' 'function my_helper' '    echo helper' 'end' 'set -g my_global 42' 'function test_uses_helper' '    assert_eq helper (my_helper) "補助関数が使える"' '    assert_eq 42 "$my_global" "グローバル変数が使える"' 'end' > "$tmpdir/test_a.fish"

    set -l out (command fish -c "
        source '$ftest_fn'
        ftest '$tmpdir'
        functions -q my_helper; and echo LEAK_FN
        set -q my_global; and echo LEAK_VAR
        echo DONE" 2>&1 | string collect)
    assert_contains "Passed: 2, Failed: 0" "$out" "ファイル内では補助関数とグローバル変数が使える"
    assert_contains DONE "$out" "セッションの確認が最後まで走った"
    set -l leaked (string match -r 'LEAK_(FN|VAR)' -- "$out" | string collect)
    assert_empty "$leaked" "補助関数とグローバル変数はセッションに残らない"
end

function test_helpers_are_not_shared_between_files
    printf '%s\n' 'function my_helper' '    echo helper' 'end' 'function test_a' '    assert_eq helper (my_helper) "A は補助関数を使える"' 'end' > "$tmpdir/test_a.fish"
    printf '%s\n' 'function test_b' '    assert_eq helper (my_helper) "B からは見えないはず"' 'end' > "$tmpdir/test_b.fish"

    set -l out (__run "'$tmpdir'")
    assert_contains "Passed: 1, Failed: 1" "$out" "補助関数は他のファイルから見えない"
end

function test_nested_ftest_in_same_session_is_rejected
    mkdir "$tmpdir/a" "$tmpdir/b"
    printf '%s\n' 'function test_b' '    assert_eq 1 1 "B のテスト"' 'end' > "$tmpdir/b/test_b.fish"
    printf '%s\n' 'function test_nested' \
        '    set -l nested_out (ftest '"$tmpdir/b"' 2>&1 | string collect)' \
        '    set -l nested_code $pipestatus[1]' \
        '    assert_status 1 $nested_code "入れ子の ftest はステータス1"' \
        '    assert_contains "同一セッション" "$nested_out" "理由が表示される"' \
        'end' > "$tmpdir/a/test_a.fish"

    set -l out (command fish -c "source '$ftest_fn'; ftest '$tmpdir/a'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    assert_status 0 $code "外側の実行は正常終了する"
    assert_contains "Passed: 2, Failed: 0" "$out" "外側のカウンタは壊れていない"
end
