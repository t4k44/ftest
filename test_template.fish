# ftest テスト雛形
#
# 使い方:
#   1. このファイルを tests/test_<対象>.fish にコピーする
#   2. source の行をテスト対象に合わせて書き換える
#   3. bin/ftest tests/test_<対象>.fish で実行する (別プロセスで読み込まれる)
#
# 読み込み方をここで固定すること。autoload に頼ると、定義の上書き順で
# 結果が変わることがある。

set -l repo_root (path resolve (status dirname)/..)
# source "$repo_root/functions/<対象>.fish"

set -g test_tmpdir ""

function setup
    set -g test_tmpdir (mktemp -d)
end

function teardown
    if test -n "$test_tmpdir"; and test -d "$test_tmpdir"
        rm -rf "$test_tmpdir"
    end
    set -g test_tmpdir ""
end

function test_example
    # 準備
    echo "hello" >"$test_tmpdir/input.txt"

    # 実行
    set -l actual (cat "$test_tmpdir/input.txt" | string collect)

    # 確認
    assert_eq "hello" "$actual" "ファイルの内容が読める"
end

function test_example_status
    true
    assert_status 0 $status "成功時はステータス0"
end

function test_example_asserts
    assert_eq "expected" "expected" "値が一致する"
    assert_status 0 0 "ステータスが一致する"
    assert_contains "ell" "hello" "部分文字列を含む"
    assert_empty "" "空である"
    assert_not_empty "x" "空でない"
end
