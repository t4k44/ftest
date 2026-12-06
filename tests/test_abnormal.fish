# 異常終了・テスト0件の検出（レビュー指摘1への回帰テスト）
# いずれも bin/ftest を子プロセスで実行して、終了ステータスと集計を確認する

set -g abnormal_out ""
set -g abnormal_code 0

function __run_abnormal --description 'bin/ftest を子プロセスで実行し、結果を abnormal_out / abnormal_code に入れる'
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -g abnormal_out (command fish -c "'$ftest_bin' $argv" 2>&1 | string collect)
    set -g abnormal_code $pipestatus[1]
end

function test_function_abnormal_exit_after_pass_is_failure
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function test_crashes_at_end' \
        '    assert_eq 1 1 "先に通る"' \
        '    false' \
        'end' >"$tmpdir/test_crash.fish"

    __run_abnormal "'$tmpdir'"
    set -l out "$abnormal_out"
    set -l code $abnormal_code
    rm -rf "$tmpdir"

    assert_status 1 $code "アサーション後に異常終了したテストはステータス1"
    assert_contains "テスト関数が異常終了しました" "$out" "異常終了が理由として表示される"
    assert_contains "Passed: 1, Failed: 1" "$out" "通ったアサーションは数え、異常終了を1件の FAIL にする"
end

function test_file_without_any_test_function_is_failure
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function helper_only' '    echo hi' 'end' >"$tmpdir/test_empty.fish"

    __run_abnormal "'$tmpdir'"
    set -l out "$abnormal_out"
    set -l code $abnormal_code
    rm -rf "$tmpdir"

    assert_status 1 $code "test_* が0件のファイルはステータス1"
    assert_contains "テストが見つかりません" "$out" "テスト0件が理由として表示される"
    assert_contains "Passed: 0, Failed: 1" "$out" "集計は Failed: 1"
end

function test_source_failure_is_failure_and_tests_do_not_run
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function test_should_not_run' \
        '    assert_eq 1 1 "実行されないはず"' \
        'end' \
        'false' >"$tmpdir/test_broken_load.fish"

    __run_abnormal "'$tmpdir'"
    set -l out "$abnormal_out"
    set -l code $abnormal_code
    rm -rf "$tmpdir"

    assert_status 1 $code "source が失敗したファイルはステータス1"
    assert_contains "読み込み失敗" "$out" "読み込み失敗が理由として表示される"
    set -l ran (string match -r '実行されないはず' -- "$out" | string collect)
    assert_empty "$ran" "途中まで定義されたテストは実行されない"
    assert_contains "Passed: 0, Failed: 1" "$out" "集計は Failed: 1 のみ"
end

function test_setup_assertions_do_not_count_as_test_assertions
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function setup' \
        '    assert_eq 1 1 "setup のアサーション"' \
        'end' \
        'function test_no_assert' \
        '    echo hi >/dev/null' \
        'end' >"$tmpdir/test_noassert.fish"

    __run_abnormal "'$tmpdir'"
    set -l out "$abnormal_out"
    set -l code $abnormal_code
    rm -rf "$tmpdir"

    assert_status 1 $code "本体のアサーションが0件ならステータス1"
    assert_contains "アサーションが1件も実行されませんでした" "$out" "0件の理由が表示される"
    assert_contains "Passed: 1, Failed: 1" "$out" "setup の分は Passed に数えるが、テストの0件判定は逃れられない"
end

function test_setup_failure_skips_test_and_fails
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function setup' \
        '    false' \
        'end' \
        'function test_body' \
        '    assert_eq 1 1 "実行されないはず"' \
        'end' >"$tmpdir/test_setupfail.fish"

    __run_abnormal "'$tmpdir'"
    set -l out "$abnormal_out"
    set -l code $abnormal_code
    rm -rf "$tmpdir"

    assert_status 1 $code "setup が失敗したらステータス1"
    assert_contains "setup が異常終了しました" "$out" "setup の異常終了が理由として表示される"
    set -l ran (string match -r '実行されないはず' -- "$out" | string collect)
    assert_empty "$ran" "setup 失敗時はテスト本体は実行されない"
end

function test_teardown_failure_does_not_leak_into_next_file
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function teardown' \
        '    false' \
        'end' \
        'function test_a' \
        '    assert_eq 1 1 "Aは通る"' \
        'end' >"$tmpdir/test_a_failtd.fish"
    printf '%s\n' \
        'function test_b' \
        '    assert_eq 2 2 "Bは通る"' \
        'end' >"$tmpdir/test_b_plain.fish"

    __run_abnormal "'$tmpdir'"
    set -l out "$abnormal_out"
    set -l code $abnormal_code
    rm -rf "$tmpdir"

    assert_status 1 $code "teardown 失敗を含むのでステータス1"
    assert_contains "Passed: 2, Failed: 1" "$out" "teardown 失敗の FAIL は A の分だけ"
    set -l td_msgs (string split \n -- "$out" | string match -r 'teardown が異常終了しました')
    assert_eq 1 (count $td_msgs) "teardown を持たない次のファイルに失敗が漏れない"
end

function test_teardown_failure_is_failure
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function teardown' \
        '    false' \
        'end' \
        'function test_body' \
        '    assert_eq 1 1 "本体は通る"' \
        'end' >"$tmpdir/test_teardownfail.fish"

    __run_abnormal "'$tmpdir'"
    set -l out "$abnormal_out"
    set -l code $abnormal_code
    rm -rf "$tmpdir"

    assert_status 1 $code "teardown が失敗したらステータス1"
    assert_contains "teardown が異常終了しました" "$out" "teardown の異常終了が理由として表示される"
    assert_contains "Passed: 1, Failed: 1" "$out" "本体の PASS は数え、teardown 失敗を FAIL にする"
end
