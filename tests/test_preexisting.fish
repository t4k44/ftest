# 実行前から存在した関数の扱い（レビュー指摘2への回帰テスト）
# 同一セッションで ftest を実行し、既存関数の復元を確認する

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

function test_redefined_preexisting_test_runs_and_original_is_restored
    printf '%s\n' \
        'function setup' \
        '    set -g __inner_setup_ran 1' \
        'end' \
        'function test_dup' \
        '    assert_eq 1 1 "再定義版が実行される"' \
        'end' \
        'function test_new_one' \
        '    assert_eq 2 2 "新規テストも実行される"' \
        'end' >"$tmpdir/test_dup.fish"

    set -l out (command fish -c "
        source '$ftest_fn'
        function test_dup
            echo PREEXISTING_BODY
        end
        function setup
            set -g __user_setup_ran 1
        end
        function assert_eq
            echo USER_ASSERT_BODY
        end
        ftest '$tmpdir' 2>&1
        functions -q test_dup; and echo KEPT_DUP; or echo LOST_DUP
        functions test_dup | string match -q '*PREEXISTING_BODY*'; and echo DUP_RESTORED; or echo DUP_CHANGED
        functions -q setup; and echo KEPT_SETUP; or echo LOST_SETUP
        functions setup | string match -q '*__user_setup_ran*'; and echo SETUP_RESTORED; or echo SETUP_CHANGED
        functions -q assert_eq; and echo KEPT_ASSERT; or echo LOST_ASSERT
        functions assert_eq | string match -q '*USER_ASSERT_BODY*'; and echo ASSERT_RESTORED; or echo ASSERT_CHANGED
        for fn in (functions -a -n | string match -r '^__ftest_(saved|before)_')
            echo LEAK_COPY_\$fn
        end
        echo DONE" 2>&1 | string collect)

    assert_contains DONE "$out" "セッションの確認が最後まで走った"
    assert_contains "Passed: 2, Failed: 0" "$out" "再定義版と新規テストが実行される"
    assert_contains "再定義版が実行される" "$out" "同名の既存関数ではなく、ファイルの再定義版が実行される"
    assert_contains KEPT_DUP "$out" "既存の test_* 関数は残る"
    assert_contains DUP_RESTORED "$out" "既存の test_* 関数は元の定義に戻る"
    assert_contains KEPT_SETUP "$out" "既存の setup は残る"
    assert_contains SETUP_RESTORED "$out" "既存の setup は元の定義に戻る"
    assert_contains KEPT_ASSERT "$out" "既存の assert_eq は残る"
    assert_contains ASSERT_RESTORED "$out" "既存の assert_eq は元の定義に戻る"
    set -l leaks (string split \n -- "$out" | string match -r '^LEAK_COPY_' | string collect)
    assert_empty "$leaks" "退避用のコピー関数は残らない"
end

function test_preexisting_setup_is_not_used_and_is_restored
    printf '%s\n' \
        'function test_only' \
        '    assert_eq 1 1 "本体"' \
        'end' >"$tmpdir/test_only.fish"

    set -l out (command fish -c "
        source '$ftest_fn'
        function setup
            set -g __user_setup_ran 1
        end
        ftest '$tmpdir' 2>&1
        set -q __user_setup_ran; and echo USER_SETUP_RAN; or echo USER_SETUP_NOT_RAN
        functions -q setup; and echo KEPT_SETUP; or echo LOST_SETUP
        functions setup | string match -q '*__user_setup_ran*'; and echo SETUP_RESTORED; or echo SETUP_CHANGED
        echo DONE" 2>&1 | string collect)

    assert_contains DONE "$out" "セッションの確認が最後まで走った"
    assert_contains "Passed: 1, Failed: 0" "$out" "テスト本体が実行される"
    assert_contains USER_SETUP_NOT_RAN "$out" "既存の setup はテスト用には使われない"
    assert_contains KEPT_SETUP "$out" "既存の setup は残る"
    assert_contains SETUP_RESTORED "$out" "既存の setup は元の定義に戻る"
end

function test_non_redefined_preexisting_test_does_not_run
    printf '%s\n' \
        'function test_new_one' \
        '    assert_eq 2 2 "新規テストが実行される"' \
        'end' >"$tmpdir/test_new.fish"

    set -l out (command fish -c "
        source '$ftest_fn'
        function test_keep
            assert_eq 9 9 \"既存のテストが実行された\"
        end
        ftest '$tmpdir' 2>&1
        functions -q test_keep; and echo KEPT; or echo LOST
        echo DONE" 2>&1 | string collect)

    assert_contains DONE "$out" "セッションの確認が最後まで走った"
    assert_contains "Passed: 1, Failed: 0" "$out" "実行されるのはファイルのテストだけ"
    assert_contains KEPT "$out" "既存の test_* 関数は残る"
    set -l ran (string match -r '既存のテストが実行された' -- "$out" | string collect)
    assert_empty "$ran" "再定義されていない既存のテストは実行されない"
end
