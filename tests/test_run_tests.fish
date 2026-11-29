function test_run_tests_single_file
    set -l tmpdir (mktemp -d)
    set -l target_file "$tmpdir/test_one.fish"
    printf '%s\n' \
        'function test_only_this' \
        '    assert_eq "ok" "ok" "単体ファイル実行"' \
        'end' > "$target_file"

    set -l out (command fish -c "ftest '$target_file'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 0 $code "ファイル指定時は終了ステータス0"
    assert_contains "単体ファイル実行" "$out" "指定ファイルのテスト結果が出る"
    assert_contains "Passed: 1, Failed: 0" "$out" "集計結果がPassed: 1, Failed: 0になる"
end

function test_run_tests_all_pass
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function test_sample_ok' \
        '    assert_eq "abc" "abc" "一致テスト"' \
        '    assert_status 0 0 "ステータス一致"' \
        'end' > "$tmpdir/test_dummy.fish"

    set -l out (command fish -c "ftest '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 0 $code "全テスト成功時は終了ステータス0"
    assert_contains "一致テスト" "$out" "PASS表示が出力される"
    assert_contains "Passed: 2, Failed: 0" "$out" "集計結果がPassed: 2, Failed: 0になる"
end

function test_run_tests_with_failure
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function test_sample_ng' \
        '    assert_eq "expected_val" "actual_val" "不一致テスト"' \
        'end' > "$tmpdir/test_fail.fish"

    set -l out (command fish -c "ftest '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "失敗がある場合は終了ステータス1"
    assert_contains "不一致テスト" "$out" "FAIL表示が出力される"
    assert_contains "Passed: 0, Failed: 1" "$out" "集計結果がPassed: 0, Failed: 1になる"
end

function test_run_tests_missing_target
    set -l err (command fish -c "ftest '/tmp/nonexistent_test_target_99999'" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 1 $code "存在しないパス指定時はステータス1"
    assert_contains "Test target not found:" "$err" "エラーメッセージが出力される"
end

function test_run_tests_no_test_files
    set -l tmpdir (mktemp -d)
    set -l err (command fish -c "ftest '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "test_*.fish が無いディレクトリはステータス1"
    assert_contains "No test_*.fish files found" "$err" "未検出メッセージが出力される"
end

function test_run_tests_syntax_error_continues
    set -l tmpdir (mktemp -d)

    # 1つ目: 構文エラー（if の閉じ忘れ）
    printf '%s\n' \
        'function test_syntax_ng' \
        '    if test 1 -eq 1' \
        '        echo "no end"' \
        'end' > "$tmpdir/test_01_broken.fish"

    # 2つ目: 正常なテスト
    printf '%s\n' \
        'function test_syntax_ok' \
        '    assert_eq "yes" "yes" "後続テストも実行される"' \
        'end' > "$tmpdir/test_02_valid.fish"

    set -l out (command fish -c "ftest '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "構文エラーがある場合は終了ステータス1"
    assert_contains "構文チェック失敗" "$out" "構文エラーのFAIL表示が出る"
    assert_contains "後続テストも実行される" "$out" "continueで後続テストも実行される"
    assert_contains "Passed: 1, Failed: 1" "$out" "PassedとFailedがそれぞれ1になる"
end

function test_run_tests_help
    set -l out (command fish -c "ftest --help" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 0 $code "--help は終了ステータス0を返す"
    assert_contains "Usage: ftest" "$out" "--help で Usage が表示される"
end

function test_run_tests_version
    set -l out (command fish -c "ftest --version" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 0 $code "--version は終了ステータス0を返す"
    assert_contains "ftest" "$out" "--version でバージョン文字列が表示される"
end

function test_run_tests_short_version_flag
    set -l out (command fish -c "ftest -v" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 0 $code "-v は終了ステータス0を返す"
    assert_contains "ftest:" "$out" "-v でバージョン文字列が表示される"
end

function test_run_tests_multiple_targets
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_a' '    assert_eq 1 1 "A"' 'end' > "$tmpdir/test_a.fish"
    printf '%s\n' 'function test_b' '    assert_eq 2 2 "B"' 'end' > "$tmpdir/test_b.fish"

    set -l out (command fish -c "ftest '$tmpdir/test_a.fish' '$tmpdir/test_b.fish'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 0 $code "複数ファイル指定は終了ステータス0"
    assert_contains "Passed: 2, Failed: 0" "$out" "複数ファイルの結果が合算される"
end

function test_run_tests_cleanup_after_failure
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_ng' '    assert_eq a b "NG"' 'end' > "$tmpdir/test_ng.fish"

    set -l out (command fish -c "ftest '$tmpdir' >/dev/null 2>&1; functions -q assert_eq; and echo LEAK; or echo CLEAN" 2>&1 | string collect)
    rm -rf "$tmpdir"

    assert_contains "CLEAN" "$out" "失敗時もアサーション関数が残らない"
end

function test_assert_contains_is_literal
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_glob' '    assert_contains "a*c" "abc" "グロブ文字はリテラル扱い"' 'end' > "$tmpdir/test_glob.fish"

    set -l out (command fish -c "ftest '$tmpdir'" 2>&1 | string collect)
    rm -rf "$tmpdir"

    assert_contains "Passed: 0, Failed: 1" "$out" "a*c は abc にマッチしない"
end
