function test_run_tests_single_file
    set -l tmpdir (mktemp -d)
    set -l target_file "$tmpdir/test_one.fish"
    printf '%s\n' \
        'function test_only_this' \
        '    assert_eq "ok" "ok" "単体ファイル実行"' \
        'end' > "$target_file"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$target_file'" 2>&1 | string collect)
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

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir'" 2>&1 | string collect)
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

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "失敗がある場合は終了ステータス1"
    assert_contains "不一致テスト" "$out" "FAIL表示が出力される"
    assert_contains "Passed: 0, Failed: 1" "$out" "集計結果がPassed: 0, Failed: 1になる"
end

function test_run_tests_missing_target
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l err (command fish -c "'$ftest_bin' '/tmp/nonexistent_test_target_99999'" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 1 $code "存在しないパス指定時はステータス1"
    assert_contains "Test target not found:" "$err" "エラーメッセージが出力される"
end

function test_run_tests_no_test_files
    set -l tmpdir (mktemp -d)
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l err (command fish -c "'$ftest_bin' '$tmpdir'" 2>&1 | string collect)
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

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "構文エラーがある場合は終了ステータス1"
    assert_contains "構文チェック失敗" "$out" "構文エラーのFAIL表示が出る"
    assert_contains "後続テストも実行される" "$out" "continueで後続テストも実行される"
    assert_contains "Passed: 1, Failed: 1" "$out" "PassedとFailedがそれぞれ1になる"
end

function test_run_tests_help
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' --help" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 0 $code "--help は終了ステータス0を返す"
    assert_contains "Usage: ftest" "$out" "--help で Usage が表示される"
end

function test_run_tests_version
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' --version" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 0 $code "--version は終了ステータス0を返す"
    assert_contains "ftest" "$out" "--version でバージョン文字列が表示される"
end

function test_run_tests_short_version_flag
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' -V" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 0 $code "-V は終了ステータス0を返す"
    assert_contains "ftest:" "$out" "-V でバージョン文字列が表示される"
end

function test_run_tests_multiple_targets
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_a' '    assert_eq 1 1 "A"' 'end' > "$tmpdir/test_a.fish"
    printf '%s\n' 'function test_b' '    assert_eq 2 2 "B"' 'end' > "$tmpdir/test_b.fish"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir/test_a.fish' '$tmpdir/test_b.fish'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 0 $code "複数ファイル指定は終了ステータス0"
    assert_contains "Passed: 2, Failed: 0" "$out" "複数ファイルの結果が合算される"
end

function test_run_tests_cleanup_after_failure
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_ng' '    assert_eq a b "NG"' 'end' > "$tmpdir/test_ng.fish"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir' >/dev/null 2>&1; functions -q assert_eq; and echo LEAK; or echo CLEAN" 2>&1 | string collect)
    rm -rf "$tmpdir"

    assert_contains "CLEAN" "$out" "失敗時もアサーション関数が残らない"
end

function test_assert_contains_is_literal
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_glob' '    assert_contains "a*c" "abc" "グロブ文字はリテラル扱い"' 'end' > "$tmpdir/test_glob.fish"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir'" 2>&1 | string collect)
    rm -rf "$tmpdir"

    assert_contains "Passed: 0, Failed: 1" "$out" "a*c は abc にマッチしない"
end

function test_bin_ftest_exit_codes
    set -l bin (path resolve (status dirname)/../bin/ftest)
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_ok' '    assert_eq a a "OK"' 'end' > "$tmpdir/test_ok.fish"
    printf '%s\n' 'function test_ng' '    assert_eq a b "NG"' 'end' > "$tmpdir/test_ng.fish"

    $bin "$tmpdir/test_ok.fish" >/dev/null 2>&1
    set -l ok_code $status
    $bin "$tmpdir/test_ng.fish" >/dev/null 2>&1
    set -l ng_code $status
    rm -rf "$tmpdir"

    assert_status 0 $ok_code "bin/ftest は成功時に0を返す"
    assert_status 1 $ng_code "bin/ftest は失敗時に1を返す"
end

function test_run_tests_zero_assertions_fails
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_no_assert' '    echo hello > /dev/null' 'end' > "$tmpdir/test_none.fish"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "アサーション0件のテストは終了ステータス1"
    assert_contains "アサーションが1件も実行されませんでした" "$out" "理由が表示される"
end

function test_run_tests_abort_stops_at_first_failure
    set -l tmpdir (mktemp -d)
    printf '%s\n' \
        'function test_a_first' '    assert_eq a b "最初の失敗"' 'end' \
        'function test_b_second' '    assert_eq c c "中断後は実行されない"' 'end' > "$tmpdir/test_abort.fish"
    printf '%s\n' 'function test_other_file' '    assert_eq d d "別ファイルも実行されない"' 'end' > "$tmpdir/test_zzz.fish"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' --abort '$tmpdir'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "--abort でも終了ステータス1"
    assert_contains "最初の失敗" "$out" "最初のFAILは表示される"
    assert_contains "Passed: 0, Failed: 1" "$out" "最初のFAILで中断され、集計が出る"
end

function test_run_tests_help_mentions_abort
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' --help" 2>&1 | string collect)
    assert_contains "--abort" "$out" "--help に --abort が載っている"
end

function test_run_tests_multiple_directories
    set -l tmpdir (mktemp -d)
    mkdir -p "$tmpdir/dir1" "$tmpdir/dir2"
    printf '%s\n' 'function test_d1' '    assert_eq 1 1 "dir1のテスト"' 'end' > "$tmpdir/dir1/test_1.fish"
    printf '%s\n' 'function test_d2' '    assert_eq 2 2 "dir2のテスト"' 'end' > "$tmpdir/dir2/test_2.fish"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir/dir1' '$tmpdir/dir2'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 0 $code "複数ディレクトリ指定は終了ステータス0"
    assert_contains "dir1のテスト" "$out" "1つ目のディレクトリのテストが実行される"
    assert_contains "dir2のテスト" "$out" "2つ目のディレクトリのテストが実行される"
    assert_contains "Passed: 2, Failed: 0" "$out" "複数ディレクトリの結果が合算される"
end

function test_run_tests_mixed_valid_and_missing_targets
    set -l tmpdir (mktemp -d)
    printf '%s\n' 'function test_valid' '    assert_eq 1 1 "実行されないはず"' 'end' > "$tmpdir/test_valid.fish"

    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' '$tmpdir/test_valid.fish' '/tmp/nonexistent_mixed_99999'" 2>&1 | string collect)
    set -l code $pipestatus[1]
    rm -rf "$tmpdir"

    assert_status 1 $code "存在しないターゲットが混在すると終了ステータス1"
    assert_contains "Test target not found:" "$out" "未検出エラーが表示される"
    set -l matched (string match -r '実行されないはず' -- "$out" | string collect)
    assert_eq "" "$matched" "ターゲット検証で早期終了し、有効なファイルも実行されない"
end

function test_unknown_option_returns_1
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' --bogus" 2>&1 | string collect)
    set -l code $pipestatus[1]
    assert_status 1 $code "未知のオプションは終了ステータス1"
    assert_contains "--bogus" "$out" "エラーに未知のオプション名が出る"
end

function test_version_format
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' --version" 2>&1 | string collect)
    string match -qr '^ftest: \d+\.\d+\.\d+$' -- "$out"
    assert_status 0 $status "バージョンは ftest: X.Y.Z の形式"
end

function test_help_line_count
    set -l ftest_bin (path resolve (status dirname)/../bin/ftest)
    set -l out (command fish -c "'$ftest_bin' --help" 2>&1 | string collect)
    assert_eq 12 (count (string split \n -- "$out")) "help は12行"
end
