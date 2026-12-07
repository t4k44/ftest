function ftest --description '指定ディレクトリ内の test_*.fish または指定テストファイルを実行する'
    set -l scrname "ftest"
    set -l scr_ver "0.2.0"

    argparse -n $scrname 'h/help' 'V/version' 'abort' 'coverage' 'cov-src=+' 'cov-lcov=' -- $argv
    or return 1

    if set -q _flag_help
        echo "Usage: $scrname [-h|--help] [-V|--version] [--abort] [--coverage [--cov-src PATH]... [--cov-lcov FILE]] [target...]"
        echo ""
        echo "Options:"
        echo "  -h, --help     このヘルプを表示します"
        echo "  -V, --version  バージョンを表示します"
        echo "      --abort    最初の FAIL で実行を中断します（終了ステータスは 1）"
        echo "      --coverage 行カバレッジを計測して表示します（元のファイルは変更しません）"
        echo "      --cov-src  計測対象のファイルまたはディレクトリ（複数指定可。デフォルト: functions bin）"
        echo "      --cov-lcov カバレッジを LCOV 形式で FILE に書き出します（--coverage と併用）"
        echo ""
        echo "Arguments:"
        echo "  target         テストディレクトリ（デフォルト: ./tests）または .fish ファイル（複数指定可）"
        return 0
    end

    if set -q _flag_version
        echo "$scrname: $scr_ver"
        return 0
    end

    # 入れ子実行の防止（カウンタやアサーション関数が同名で衝突し、外側の実行が壊れるため）。
    # 入れ子にしたい場合は bin/ftest や fish -c で子プロセスとして実行する
    if set -q __ftest_running
        echo "$scrname: ftest の実行中に同一セッションで ftest を呼ぶことはできません（子プロセスで実行してください）" >&2
        return 1
    end

    # ターゲットの検証は、ヘルパー関数を定義する前に行う（早期 return で何も残さないため）
    set -l targets $argv
    test (count $targets) -eq 0; and set targets ./tests
    set -l test_files

    for target in $targets
        set -l resolved (path resolve "$target")

        if test -f "$resolved"
            set -a test_files "$resolved"
        else if test -d "$resolved"
            set -l dir_tests "$resolved"/test_*.fish
            if test (count $dir_tests) -eq 0
                echo "No test_*.fish files found in: $resolved" >&2
                return 1
            end
            set -a test_files $dir_tests
        else
            echo "Test target not found: $target" >&2
            return 1
        end
    end

    if set -q _flag_cov_src; and not set -q _flag_coverage
        echo "$scrname: --cov-src は --coverage と一緒に指定してください" >&2
        return 1
    end
    if set -q _flag_cov_lcov; and not set -q _flag_coverage
        echo "$scrname: --cov-lcov は --coverage と一緒に指定してください" >&2
        return 1
    end

    # --coverage: 作業用コピーを計装し、その中でこの関数自身を通常モードで実行する
    if set -q _flag_coverage
        source (path resolve (status dirname)/ftest_coverage.fish)
        or return 1

        set -l cov_args --ftest-file (path resolve (status filename))
        set -q _flag_abort; and set -a cov_args --abort
        for src in $_flag_cov_src
            set -a cov_args --src $src
        end
        set -q _flag_cov_lcov; and set -a cov_args --lcov (path resolve "$_flag_cov_lcov")

        __ftest_cov_run $cov_args -- $test_files
        set -l cov_rc $status

        functions -e __ftest_cov_run __ftest_cov_report __ftest_cov_lcov __ftest_cov_rows __ftest_cov_instrument __ftest_cov_ranges __ftest_cov_is_fish
        return $cov_rc
    end

    # 実行前から存在した同名関数は退避し、終了時に復元する
    # （ftest が定義するアサーション関数や、テストファイルが使う setup / teardown に
    #   ユーザー自身の関数があった場合に、実行後に消えてしまわないようにするため）
    set -l managed_funcs setup teardown __ftest_pass __ftest_fail assert_eq assert_status assert_contains assert_empty assert_not_empty
    for name in $managed_funcs
        functions -q $name; and functions -c $name __ftest_saved_$name
    end

    set -g __ftest_running 1
    set -g __ftest_pass_count 0
    set -g __ftest_fail_count 0

    function __ftest_pass --argument-names label
        set -g __ftest_pass_count (math $__ftest_pass_count + 1)
        echo (set_color green)"  PASS"(set_color normal) " $label"
    end

    function __ftest_fail --argument-names label
        set -l detail $argv[2..-1]
        set -g __ftest_fail_count (math $__ftest_fail_count + 1)
        echo (set_color red)"  FAIL"(set_color normal) " $label" >&2
        for line in $detail
            echo "    $line" >&2
        end
    end

    function assert_eq --argument-names expected actual label
        if test (count $argv) -ne 3
            __ftest_fail "assert_eq: 引数の数が違います" "3 個必要ですが "(count $argv)" 個渡されました（複数行の値は string collect で1要素にしてください）"
            return
        end
        if test "$expected" = "$actual"
            __ftest_pass "$label"
        else
            __ftest_fail "$label" "expected: $expected" "actual  : $actual"
        end
    end

    function assert_status --argument-names expected_code actual_code label
        if test (count $argv) -ne 3
            __ftest_fail "assert_status: 引数の数が違います" "3 個必要ですが "(count $argv)" 個渡されました（複数行の値は string collect で1要素にしてください）"
            return
        end
        if not string match -qr -- '^-?\d+$' "$expected_code"; or not string match -qr -- '^-?\d+$' "$actual_code"
            __ftest_fail "$label" "ステータスは整数で指定してください" "expected status: $expected_code" "actual status  : $actual_code"
        else if test "$expected_code" -eq "$actual_code"
            __ftest_pass "$label"
        else
            __ftest_fail "$label" "expected status: $expected_code" "actual status  : $actual_code"
        end
    end

    function assert_contains --argument-names needle haystack label
        if test (count $argv) -ne 3
            __ftest_fail "assert_contains: 引数の数が違います" "3 個必要ですが "(count $argv)" 個渡されました（複数行の値は string collect で1要素にしてください）"
            return
        end
        # needle はリテラルとして扱う（* ? [ をグロブ解釈しない）
        set -l pattern (string escape --style=regex -- "$needle")
        if string match -qr -- "$pattern" "$haystack"
            __ftest_pass "$label"
        else
            __ftest_fail "$label" "expected substring: $needle" "in actual         : $haystack"
        end
    end

    function assert_empty --argument-names actual label
        if test (count $argv) -ne 2
            __ftest_fail "assert_empty: 引数の数が違います" "2 個必要ですが "(count $argv)" 個渡されました（複数行の値は string collect で1要素にしてください）"
            return
        end
        if test -z "$actual"
            __ftest_pass "$label"
        else
            __ftest_fail "$label" "expected empty, but got: $actual"
        end
    end

    function assert_not_empty --argument-names actual label
        if test (count $argv) -ne 2
            __ftest_fail "assert_not_empty: 引数の数が違います" "2 個必要ですが "(count $argv)" 個渡されました（複数行の値は string collect で1要素にしてください）"
            return
        end
        if test -n "$actual"
            __ftest_pass "$label"
        else
            __ftest_fail "$label" "expected non-empty, but got empty"
        end
    end

    for f in $test_files
        if set -q _flag_abort; and test $__ftest_fail_count -gt 0
            break
        end

        echo (set_color blue)(basename $f)":"(set_color normal)

        set -l syntax_err (fish --no-execute "$f" 2>&1 | string collect)
        if test $pipestatus[1] -ne 0
            __ftest_fail "構文チェック失敗: "(basename $f) "fish --no-execute でエラーが発生しました" (string split \n -- "$syntax_err")
            continue
        end

        functions -q setup;    and functions -e setup
        functions -q teardown; and functions -e teardown

        # ファイルが追加した関数・グローバル変数をファイル終了時に片付けるため、
        # source 前の状態を控える
        set -l funcs_all_before (functions -a -n)
        set -l gvars_before (set -gn)

        # source 前の test_* は、定義をコピーしてから消しておく。
        # こうすると source 後に存在する test_* はすべてこのファイルが定義した
        # ものになり、同名の再定義もそのまま実行対象になる。
        # （定義テキストの比較は、fish のバージョンで `functions` の出力形式が
        #   変わると判定が崩れるため使わない）
        set -l funcs_before (functions -n | string match -r '^test_\S+')
        for fn in $funcs_before
            functions -c $fn __ftest_before_$fn
            functions -e $fn
        end

        source "$f"
        set -l source_status $status

        set -l file_test_funcs (functions -n | string match -r '^test_\S+')

        if test $source_status -ne 0
            # 読み込み自体が失敗したファイルは、途中まで定義されたテストを実行せず FAIL にする
            __ftest_fail "読み込み失敗: "(basename $f) "source の終了ステータス: $source_status"
        else if test (count $file_test_funcs) -eq 0
            # test_* が1件もないファイルは、テストの書き忘れ・命名ミスとして FAIL にする
            __ftest_fail "テストが見つかりません: "(basename $f) "test_* 関数が定義されていません"
        else
            for fn in $file_test_funcs
                if set -q _flag_abort; and test $__ftest_fail_count -gt 0
                    break
                end

                set -l setup_status 0
                if functions -q setup
                    setup
                    set setup_status $status
                end

                set -l fn_status 0
                set -l asserts_ran 0
                if test $setup_status -ne 0
                    __ftest_fail "$fn" "setup が異常終了しました (ステータス: $setup_status)"
                else
                    # アサーション数の基準は setup の後にする（setup のアサーションはテストの分に数えない）
                    set -l asserts_before (math $__ftest_pass_count + $__ftest_fail_count)
                    $fn
                    set fn_status $status
                    set asserts_ran (math $__ftest_pass_count + $__ftest_fail_count - $asserts_before)
                end

                # teardown はテストの成否にかかわらず実行し、その失敗も FAIL にする
                set -l teardown_status 0
                if functions -q teardown
                    teardown
                    set teardown_status $status
                end

                if test $setup_status -eq 0
                    if test $fn_status -ne 0
                        # アサーション実行後に異常終了した場合もここで拾う
                        __ftest_fail "$fn" "テスト関数が異常終了しました (ステータス: $fn_status)"
                    else if test $asserts_ran -eq 0
                        __ftest_fail "$fn" "アサーションが1件も実行されませんでした"
                    end
                end
                if test $teardown_status -ne 0
                    __ftest_fail "$fn" "teardown が異常終了しました (ステータス: $teardown_status)"
                end
            end
        end

        # このファイルが定義した test_* を片付け、退避しておいた元の test_* を戻す
        for fn in $file_test_funcs
            functions -e $fn
        end
        for fn in $funcs_before
            functions -c __ftest_before_$fn $fn
            functions -e __ftest_before_$fn
        end

        # このファイルが追加した test_* 以外の関数（補助関数）とグローバル変数も片付ける。
        # これでファイル同士は互いの補助関数や変数を共有しない。
        # （既存の同名関数・変数をファイルが上書きした場合は元に戻せないため対象外）
        for fn in (functions -a -n)
            contains -- $fn $funcs_all_before; or functions -e $fn
        end
        for v in (set -gn)
            contains -- $v $gvars_before; or set -eg $v
        end
    end

    echo "---"
    echo "Passed: $__ftest_pass_count, Failed: $__ftest_fail_count"

    set -l rc 0
    test $__ftest_fail_count -gt 0; and set rc 1

    # 成功・失敗にかかわらず後片付けし、退避しておいた元の関数を復元する
    for name in $managed_funcs
        functions -q $name; and functions -e $name
        if functions -q __ftest_saved_$name
            functions -c __ftest_saved_$name $name
            functions -e __ftest_saved_$name
        end
    end
    set -e __ftest_running __ftest_pass_count __ftest_fail_count

    return $rc
end
