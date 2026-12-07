set -g ftest_bin (path resolve (status dirname)/../bin/ftest)
source (path resolve (status dirname)/../functions/ftest_coverage.fish)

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

# $tmpdir/$name を計装して実行し、標準出力を返す。manifest と hits は $tmpdir に残る
function __instrument_and_run --argument-names name
    : >"$tmpdir/manifest"
    : >"$tmpdir/hits"
    __ftest_cov_instrument "$tmpdir/$name" "$name" "$tmpdir/manifest" >"$tmpdir/inst_$name"
    env FTEST_COV_FILE="$tmpdir/hits" (status fish-path) "$tmpdir/inst_$name" 2>&1 | string collect
end

# manifest に記録された行番号を「1 2 4」のように返す
function __manifest_lines --argument-names name
    string replace -rf -- '^'(string escape --style=regex -- "$name")':(\d+)$' '$1' (cat "$tmpdir/manifest") | string join " "
end

# テスト用の小さなプロジェクトを作る（greet は分岐の片方と unused 関数が未実行になる）
function __make_project
    mkdir -p "$tmpdir/proj/functions" "$tmpdir/proj/tests"
    printf '%s\n' \
        'function greet' \
        '    if test (count $argv) -eq 0' \
        '        echo anon' \
        '    else' \
        '        echo $argv[1]' \
        '    end' \
        'end' \
        '' \
        'function unused' \
        '    echo never' \
        'end' >"$tmpdir/proj/functions/greet.fish"
    printf '%s\n' \
        'source (path resolve (status dirname)/../functions/greet.fish)' \
        'function test_greet_named' \
        '    assert_eq bob (greet bob) "named"' \
        'end' >"$tmpdir/proj/tests/test_greet.fish"
end

function __run_in_proj --description 'proj 内で bin/ftest を子プロセス実行し、出力を proj_out、終了コードを proj_code に入れる'
    set -g proj_out (command fish -c "cd '$tmpdir/proj'; '$ftest_bin' $argv" 2>&1 | string collect)
    set -g proj_code $pipestatus[1]
end

# ---- 計装器
function test_instrument_prefixes_only_executable_lines
    printf '%s\n' \
        'function f' \
        '    # コメント' \
        '    if true' \
        '        echo yes' \
        '    else' \
        '        echo no' \
        '    end' \
        'end' \
        '' \
        'f' >"$tmpdir/a.fish"

    set -l out (__instrument_and_run a.fish)
    set -l instrumented (string split \n -- (cat "$tmpdir/inst_a.fish"))

    assert_eq "yes" "$out" "計装後も元のコードと同じ動作をする"
    assert_eq 10 (count $instrumented) "計装しても行数が変わらない"
    assert_eq "1 3 4 6 10" (__manifest_lines a.fish) "end/else/コメント/空行は計装されない"
    assert_contains 'echo a.fish:3 >>$FTEST_COV_FILE;     if true' "$instrumented[3]" "プローブは同じ行の先頭に前置される"
    assert_eq "    # コメント" "$instrumented[2]" "コメント行はそのまま"
end

function test_instrument_records_hits_by_line
    printf '%s\n' \
        'function f' \
        '    if test $argv[1] = a' \
        '        echo A' \
        '    else' \
        '        echo B' \
        '    end' \
        'end' \
        'f a' \
        'f a' >"$tmpdir/b.fish"

    __instrument_and_run b.fish >/dev/null
    set -l hits (sort -u "$tmpdir/hits" | string join " ")

    assert_eq "b.fish:1 b.fish:2 b.fish:3 b.fish:8 b.fish:9" "$hits" "通った行だけが記録される（else 側の B は未実行）"
end

function test_instrument_skips_status_reading_lines
    printf '%s\n' \
        'function check' \
        '    false' \
        '    set -l c $status' \
        '    echo $c' \
        'end' \
        'check' >"$tmpdir/c.fish"

    set -l out (__instrument_and_run c.fish)

    assert_eq "1" "$out" "\$status を読む行は計装されず、直前のステータスが保たれる"
    assert_eq "1 2 4 6" (__manifest_lines c.fish) "\$status を読む行は分母に含めない"
end

function test_instrument_skips_bare_return_and_exit
    printf '%s\n' \
        'function r' \
        '    false' \
        '    return' \
        'end' \
        'r' \
        'echo "status=$status"' >"$tmpdir/d.fish"

    set -l out (__instrument_and_run d.fish)

    assert_eq "status=1" "$out" "引数なしの return は直前のステータスを返す（計装で 0 に変わらない）"
    assert_eq "1 2 5" (__manifest_lines d.fish) "引数なしの return と \$status を読む行は計装されない"
end

function test_instrument_skips_continuation_and_multiline_quote
    printf '%s\n' \
        'function m' \
        '    echo "a' \
        'b' \
        'c"' \
        '    printf "%s\n" \\' \
        '        x' \
        'end' \
        'm' >"$tmpdir/e.fish"

    set -l out (__instrument_and_run e.fish)

    assert_eq "1 2 5 8" (__manifest_lines e.fish) "複数行の引用符の内側と \\ 継続の続きは計装されない"
    assert_contains "a" "$out" "複数行の文字列も壊れずに実行できる"
    assert_contains "x" "$out" "継続行も壊れずに実行できる"
end

function test_instrument_keeps_switch_begin_and_cmdsub_valid
    printf '%s\n' \
        'function s --argument-names x' \
        '    switch $x' \
        '        case a' \
        '            echo A' \
        "        case '*'" \
        '            echo other' \
        '    end' \
        '    begin' \
        '        echo in-begin' \
        '    end' \
        '    set -l v (' \
        '        echo multi' \
        '    )' \
        '    echo $v' \
        'end' \
        's a' \
        's z' >"$tmpdir/f.fish"

    set -l out (__instrument_and_run f.fish)

    assert_eq "A in-begin multi other in-begin multi" (string join " " (string split \n -- "$out")) "switch/case・begin・複数行のコマンド置換が計装後も動く"
    assert_eq "1 2 4 6 8 9 11 14 16 17" (__manifest_lines f.fish) "case 行・複数行のコマンド置換の内側は計装されない"
end

function test_instrument_handles_missing_trailing_newline
    printf '%s' 'echo last' >"$tmpdir/g.fish"

    set -l out (__instrument_and_run g.fish)

    assert_eq "last" "$out" "末尾に改行のないファイルも計装できる"
    assert_eq "1" (__manifest_lines g.fish) "末尾行も計装される"
end

# ---- 範囲表記
function test_ranges_formatting
    assert_eq "1-3, 5, 7-8" (__ftest_cov_ranges 1 2 3 5 7 8) "連続した行番号は範囲にまとめる"
    assert_eq "4" (__ftest_cov_ranges 4) "1件だけならそのまま"
    assert_eq "2, 4, 6" (__ftest_cov_ranges 2 4 6) "離れた行番号はカンマ区切り"
    set -l none (__ftest_cov_ranges | string collect)
    assert_empty "$none" "空なら何も出さない"
end

# ---- レポート
function test_report_counts_and_uncovered_lines
    printf '%s\n' 'a.fish:1' 'a.fish:2' 'a.fish:3' 'b.fish:1' >"$tmpdir/manifest"
    printf '%s\n' 'a.fish:1' 'a.fish:3' 'a.fish:3' 'b.fish:1' >"$tmpdir/hits"

    set -l out (__ftest_cov_report "$tmpdir/manifest" "$tmpdir/hits" | string collect)

    assert_contains "2/3" "$out" "a.fish は 3 行中 2 行"
    assert_contains "66.7%" "$out" "a.fish のカバレッジ率"
    assert_contains "uncovered: 2" "$out" "未実行の行番号が出る"
    assert_contains "3/4" "$out" "TOTAL は全ファイルの合算"
    assert_contains "75.0%" "$out" "TOTAL のカバレッジ率"
end

function test_report_treats_label_as_literal
    printf '%s\n' 'x.fish:1' 'xafish:1' >"$tmpdir/manifest"
    printf '%s\n' 'x.fish:1' >"$tmpdir/hits"

    set -l out (__ftest_cov_report "$tmpdir/manifest" "$tmpdir/hits" | string collect)

    assert_contains "1/1" "$out" "x.fish は 1/1"
    assert_contains "uncovered: 1" "$out" "ラベル中の . を正規表現として扱わず xafish は別ファイル扱い"
end

function test_report_without_hits_file_is_zero_percent
    printf '%s\n' 'a.fish:1' >"$tmpdir/manifest"

    set -l out (__ftest_cov_report "$tmpdir/manifest" "$tmpdir/missing" | string collect)

    assert_contains "0/1" "$out" "hits がなければ 0 件"
    assert_contains "0.0%" "$out" "0%"
end

function test_report_with_empty_manifest
    : >"$tmpdir/manifest"

    set -l out (__ftest_cov_report "$tmpdir/manifest" "$tmpdir/hits" | string collect)

    assert_contains "計装対象の行がありません" "$out" "計装対象が無ければその旨を表示する"
end

# ---- LCOV
function test_lcov_counts_executions_per_line
    printf '%s\n' 'a.fish:1' 'a.fish:2' 'a.fish:3' 'b.fish:1' >"$tmpdir/manifest"
    printf '%s\n' 'a.fish:1' 'a.fish:1' 'a.fish:3' 'b.fish:1' 'b.fish:1' 'b.fish:1' >"$tmpdir/hits"

    set -l actual (__ftest_cov_lcov "$tmpdir/manifest" "$tmpdir/hits" | string collect)
    set -l expected (printf '%s\n' \
        TN: SF:a.fish DA:1,2 DA:2,0 DA:3,1 LF:3 LH:2 end_of_record \
        TN: SF:b.fish DA:1,3 LF:1 LH:1 end_of_record | string collect)

    assert_eq "$expected" "$actual" "行ごとの実行回数とファイルごとの LF/LH が出る"
end

function test_lcov_without_hits_file_counts_zero
    printf '%s\n' 'a.fish:1' 'a.fish:2' >"$tmpdir/manifest"

    set -l actual (__ftest_cov_lcov "$tmpdir/manifest" "$tmpdir/missing" | string collect)

    assert_contains "DA:1,0" "$actual" "hits がなければ実行回数は 0"
    assert_contains "LH:0" "$actual" "LH は 0"
    assert_contains "LF:2" "$actual" "LF は計装した行数"
end

function test_lcov_with_empty_hits_file_counts_zero
    printf '%s\n' 'a.fish:1' >"$tmpdir/manifest"
    : >"$tmpdir/hits"

    set -l actual (__ftest_cov_lcov "$tmpdir/manifest" "$tmpdir/hits" | string collect)

    assert_contains "DA:1,0" "$actual" "hits が空でも実行回数は 0（突き合わせが崩れない）"
end

function test_lcov_treats_label_as_literal
    printf '%s\n' 'a+b.fish:1' 'aab.fish:1' >"$tmpdir/manifest"
    printf '%s\n' 'a+b.fish:1' 'a+b.fish:1' >"$tmpdir/hits"

    set -l actual (__ftest_cov_lcov "$tmpdir/manifest" "$tmpdir/hits" | string collect)
    set -l expected (printf '%s\n' \
        TN: SF:a+b.fish DA:1,2 LF:1 LH:1 end_of_record \
        TN: SF:aab.fish DA:1,0 LF:1 LH:0 end_of_record | string collect)

    assert_eq "$expected" "$actual" "ラベルを正規表現として扱わない（a+b が aab に当たらない）"
end

function test_lcov_handles_spaces_in_path
    printf '%s\n' 'my dir/x.fish:5' >"$tmpdir/manifest"
    printf '%s\n' 'my dir/x.fish:5' 'my dir/x.fish:5' >"$tmpdir/hits"

    set -l actual (__ftest_cov_lcov "$tmpdir/manifest" "$tmpdir/hits" | string collect)

    assert_contains "SF:my dir/x.fish" "$actual" "空白を含むパスもそのまま出る"
    assert_contains "DA:5,2" "$actual" "空白を含むパスでも実行回数を数えられる"
end

function test_lcov_empty_manifest_outputs_nothing
    : >"$tmpdir/manifest"

    set -l actual (__ftest_cov_lcov "$tmpdir/manifest" "$tmpdir/hits" | string collect)

    assert_empty "$actual" "計装対象が無ければ何も出さない"
end

# ---- fish スクリプトの判定
function test_is_fish_by_extension_and_shebang
    printf '%s\n' 'echo hi' >"$tmpdir/x.fish"
    printf '%s\n' '#!/usr/bin/env fish' 'echo hi' >"$tmpdir/tool"
    printf '%s\n' '#!/bin/bash' 'echo hi' >"$tmpdir/other"

    __ftest_cov_is_fish "$tmpdir/x.fish"
    assert_status 0 $status ".fish 拡張子は fish スクリプト"
    __ftest_cov_is_fish "$tmpdir/tool"
    assert_status 0 $status "shebang に fish があれば fish スクリプト"
    __ftest_cov_is_fish "$tmpdir/other"
    assert_status 1 $status "bash の shebang は対象外"
end

# ---- ftest --coverage（E2E）
function test_coverage_end_to_end
    __make_project

    __run_in_proj --coverage --cov-src functions

    assert_status 0 $proj_code "テストが通れば終了ステータス0"
    assert_contains "Passed: 1, Failed: 0" "$proj_out" "テスト結果が表示される"
    assert_contains "functions/greet.fish" "$proj_out" "ファイル別のカバレッジが出る"
    assert_contains "4/6" "$proj_out" "greet.fish は 6 行中 4 行が実行された"
    assert_contains "uncovered: 3, 10" "$proj_out" "未実行の行（anon 側の echo と unused の本体）が出る"
    assert_contains "TOTAL" "$proj_out" "TOTAL 行が出る"
end

function test_coverage_copies_plugin_dirs_for_tests
    __make_project
    mkdir -p "$tmpdir/proj/completions" "$tmpdir/proj/conf.d"
    printf '%s\n' 'function __proj_completion_marker' '    echo comp' 'end' >"$tmpdir/proj/completions/proj.fish"
    printf '%s\n' 'set -g __proj_conf_marker 1' >"$tmpdir/proj/conf.d/proj.fish"
    printf '%s\n' \
        'source (path resolve (status dirname)/../completions/proj.fish)' \
        'source (path resolve (status dirname)/../conf.d/proj.fish)' \
        'function test_plugin_dirs_are_copied' \
        '    assert_eq comp (__proj_completion_marker) "completions/ が作業用コピーに入っている"' \
        '    assert_eq 1 "$__proj_conf_marker" "conf.d/ が作業用コピーに入っている"' \
        'end' >"$tmpdir/proj/tests/test_plugin_dirs.fish"

    __run_in_proj --coverage --cov-src functions tests/test_plugin_dirs.fish

    assert_status 0 $proj_code "completions/ と conf.d/ を参照するテストが通る"
    assert_contains "Passed: 2, Failed: 0" "$proj_out" "両方のアサーションが実行される"
end

function test_coverage_writes_lcov
    __make_project

    __run_in_proj --coverage --cov-src functions --cov-lcov "$tmpdir/lcov.info"
    set -l lcov (cat "$tmpdir/lcov.info" | string collect)

    assert_status 0 $proj_code "LCOV を指定しても終了ステータスは変わらない"
    assert_contains "LCOV: $tmpdir/lcov.info" "$proj_out" "書き出し先が表示される"
    assert_contains "SF:functions/greet.fish" "$lcov" "ソースはルートからの相対パスで出る"
    assert_contains "DA:2,1" "$lcov" "実行された行は回数が出る"
    assert_contains "DA:3,0" "$lcov" "実行されなかった行は 0"
    assert_contains "LF:6" "$lcov" "計装した行数"
    assert_contains "LH:4" "$lcov" "実行された行数"
    assert_contains "end_of_record" "$lcov" "レコードが閉じている"
end

function test_coverage_lcov_relative_path_is_relative_to_cwd
    __make_project

    __run_in_proj --coverage --cov-src functions --cov-lcov lcov.info

    assert_status 0 $proj_code "相対パスの LCOV 出力でも成功する"
    test -f "$tmpdir/proj/lcov.info"
    assert_status 0 $status "相対パスはカレントディレクトリ基準で書き出される"
end

function test_coverage_lcov_is_written_even_when_tests_fail
    __make_project
    printf '%s\n' \
        'function test_greet_fails' \
        '    assert_eq wrong (greet bob) "わざと失敗"' \
        'end' >>"$tmpdir/proj/tests/test_greet.fish"

    __run_in_proj --coverage --cov-src functions --cov-lcov "$tmpdir/lcov.info"

    assert_status 1 $proj_code "テストが失敗したら終了ステータス1"
    test -s "$tmpdir/lcov.info"
    assert_status 0 $status "失敗した実行でも LCOV は書き出される"
end

function test_coverage_lcov_unwritable_path_fails
    __make_project

    __run_in_proj --coverage --cov-src functions --cov-lcov "$tmpdir/no/such/dir/lcov.info"

    assert_status 1 $proj_code "書き出せなければ終了ステータス1"
    assert_contains "LCOV を書き出せませんでした" "$proj_out" "理由が表示される"
end

function test_coverage_rejects_cov_lcov_without_coverage
    set -l out (command fish -c "'$ftest_bin' --cov-lcov lcov.info" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 1 $code "--cov-lcov だけの指定は終了ステータス1"
    assert_contains "--coverage と一緒に" "$out" "--coverage が必要だと伝える"
end

function test_coverage_does_not_modify_sources
    __make_project
    set -l before (cat "$tmpdir/proj/functions/greet.fish" | string collect)

    __run_in_proj --coverage --cov-src functions >/dev/null
    set -l after (cat "$tmpdir/proj/functions/greet.fish" | string collect)

    assert_eq "$before" "$after" "元のソースは計装されない"
    set -l leaked (string match -r 'FTEST_COV_FILE' -- "$after" | string collect)
    assert_eq "" "$leaked" "元のソースにプローブが残らない"
end

function test_coverage_default_src_is_functions_and_bin
    __make_project

    __run_in_proj --coverage

    assert_contains "functions/greet.fish" "$proj_out" "--cov-src 省略時は functions を対象にする"
end

function test_coverage_does_not_follow_symlinks_when_writing
    __make_project
    printf '%s\n' 'function ext' '    echo ext' 'end' >"$tmpdir/external.fish"
    ln -s "$tmpdir/external.fish" "$tmpdir/proj/functions/linked.fish"
    set -l before (cat "$tmpdir/external.fish" | string collect)

    __run_in_proj --coverage --cov-src functions
    set -l after (cat "$tmpdir/external.fish" | string collect)

    assert_eq "$before" "$after" "シンボリックリンク先の元ファイルを書き換えない"
    assert_contains "functions/linked.fish" "$proj_out" "リンクされたファイルも計測対象になる"
end

function test_coverage_propagates_failure_exit_code
    __make_project
    printf '%s\n' \
        'function test_greet_fails' \
        '    assert_eq wrong (greet bob) "わざと失敗"' \
        'end' >>"$tmpdir/proj/tests/test_greet.fish"

    __run_in_proj --coverage --cov-src functions

    assert_status 1 $proj_code "テストが失敗したら終了ステータス1"
    assert_contains "Coverage:" "$proj_out" "失敗してもカバレッジは表示される"
end

function test_coverage_forwards_abort
    __make_project
    printf '%s\n' \
        'function test_a_fails' \
        '    assert_eq 1 2 "1件目で失敗"' \
        'end' \
        'function test_b_never_runs' \
        '    assert_eq 1 1 "実行されないはず"' \
        'end' >"$tmpdir/proj/tests/test_abort.fish"

    __run_in_proj --coverage --abort --cov-src functions tests/test_abort.fish

    assert_contains "Failed: 1" "$proj_out" "--abort が子の ftest に渡る"
    set -l ran (string match -r '実行されないはず' -- "$proj_out" | string collect)
    assert_eq "" "$ran" "--abort で2件目は実行されない"
end

function test_coverage_rejects_cov_src_without_coverage
    set -l out (command fish -c "'$ftest_bin' --cov-src functions" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 1 $code "--cov-src だけの指定は終了ステータス1"
    assert_contains "--coverage と一緒に" "$out" "--coverage が必要だと伝える"
end

function test_coverage_rejects_missing_cov_src
    __make_project

    __run_in_proj --coverage --cov-src nosuchdir

    assert_status 1 $proj_code "存在しない --cov-src は終了ステータス1"
    assert_contains "--cov-src が見つかりません: nosuchdir" "$proj_out" "見つからない対象名が表示される"
end

function test_coverage_rejects_cov_src_without_fish_files
    __make_project
    mkdir "$tmpdir/proj/docs"
    printf '%s\n' '# memo' >"$tmpdir/proj/docs/readme.txt"

    __run_in_proj --coverage --cov-src docs

    assert_status 1 $proj_code "fish ファイルが無ければ終了ステータス1"
    assert_contains "計装できる fish ファイルがありません" "$proj_out" "理由が表示される"
end

function test_coverage_rejects_targets_outside_cwd
    __make_project
    printf '%s\n' 'function test_outside' '    assert_eq 1 1 "x"' 'end' >"$tmpdir/outside_test.fish"

    __run_in_proj --coverage --cov-src functions "$tmpdir/outside_test.fish"

    assert_status 1 $proj_code "カレントディレクトリ外のテストは終了ステータス1"
    assert_contains "カレントディレクトリ配下" "$proj_out" "配下に置くよう伝える"
end

function test_coverage_missing_coverage_file_returns_1
    __make_project
    mkdir -p "$tmpdir/fn"
    cp (path resolve (status dirname)/../functions/ftest.fish) "$tmpdir/fn/ftest.fish"

    set -l out (command fish -c "cd '$tmpdir/proj'; source '$tmpdir/fn/ftest.fish'; ftest --coverage --cov-src functions" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 1 $code "ftest_coverage.fish を source できなければステータス1"
    set -l cov (string match -r 'Coverage:' -- "$out" | string collect)
    assert_empty "$cov" "カバレッジは表示されない"
end

function test_coverage_does_not_depend_on_installed_ftest
    __make_project
    mkdir -p "$tmpdir/nohome"

    set -l out (env HOME="$tmpdir/nohome" XDG_CONFIG_HOME="$tmpdir/nohome/.config" fish -c "cd '$tmpdir/proj'; '$ftest_bin' --coverage --cov-src functions" 2>&1 | string collect)
    set -l code $pipestatus[1]

    assert_status 0 $code "ftest がインストールされていない環境でも --coverage が動く"
    assert_contains "Passed: 1, Failed: 0" "$out" "作業用コピー内の ftest でテストが実行される"
    assert_contains "functions/greet.fish" "$out" "カバレッジも表示される"
end

function test_coverage_does_not_modify_files_behind_symlinked_directory
    mkdir -p "$tmpdir/proj/functions" "$tmpdir/proj/tests" "$tmpdir/external"
    printf '%s\n' 'function ext' '    echo ext' 'end' >"$tmpdir/external/ext.fish"
    ln -s "$tmpdir/external" "$tmpdir/proj/functions/linked"
    printf '%s\n' \
        'source (path resolve (status dirname)/../functions/linked/ext.fish)' \
        'function test_ext' \
        '    assert_eq ext (ext) "リンク先の関数が呼ばれる"' \
        'end' >"$tmpdir/proj/tests/test_ext.fish"
    set -l before (cat "$tmpdir/external/ext.fish" | string collect)

    __run_in_proj --coverage --cov-src functions
    set -l after (cat "$tmpdir/external/ext.fish" | string collect)

    assert_status 0 $proj_code "リンク先ディレクトリのファイルも計測対象でテストが通る"
    assert_contains "functions/linked/ext.fish" "$proj_out" "リンク経由のパスでカバレッジが出る"
    assert_eq "$before" "$after" "リンク先の元ファイルは変更されない"
    set -l leaked (string match -r 'FTEST_COV_FILE' -- "$after" | string collect)
    assert_empty "$leaked" "リンク先の元ファイルにプローブが残らない"
end

function test_coverage_tolerates_dangling_symlink
    __make_project
    ln -s "$tmpdir/no_such_target" "$tmpdir/proj/functions/dangling"

    __run_in_proj --coverage

    assert_status 0 $proj_code "壊れたリンクがあってもカバレッジが動く"
    assert_contains "functions/greet.fish" "$proj_out" "通常のファイルは計測される"
end

function test_coverage_cov_src_absolute_path
    __make_project

    __run_in_proj --coverage --cov-src "$tmpdir/proj/functions"

    assert_status 0 $proj_code "絶対パスの --cov-src でも成功する"
    assert_contains "functions/greet.fish" "$proj_out" "相対パスでカバレッジが出る"
    assert_contains "4/6" "$proj_out" "計測結果も相対指定と同じ"
end

function test_coverage_cov_src_normalizes_dotdot
    __make_project

    __run_in_proj --coverage --cov-src functions/../functions

    assert_status 0 $proj_code ".. を含む --cov-src でも成功する"
    assert_contains "functions/greet.fish" "$proj_out" "正規化されてカバレッジが出る"
end

function test_coverage_rejects_cov_src_outside_cwd
    __make_project
    mkdir -p "$tmpdir/outside"
    printf '%s\n' 'echo hi' >"$tmpdir/outside/x.fish"

    __run_in_proj --coverage --cov-src "$tmpdir/outside"

    assert_status 1 $proj_code "ルート外の --cov-src はステータス1"
    assert_contains "カレントディレクトリ配下" "$proj_out" "配下を指定するよう伝える"
end

function test_instrument_missing_file_fails
    __ftest_cov_instrument "$tmpdir/no_such.fish" no_such.fish "$tmpdir/manifest" >/dev/null 2>&1
    assert_status 1 $status "存在しないファイルの計装はステータス1"
end
