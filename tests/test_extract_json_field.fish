set -l repo_root (path resolve (status dirname)/..)
source "$repo_root/tests/helpers/extract_json_field.fish"

function test_extract_error_messages
    set -l tmpfile (mktemp)
    printf '%s\n' \
        '{"level":"info","msg":"started"}' \
        '{"level":"error","msg":"disk full"}' \
        '{"level":"error","msg":"timeout"}' > "$tmpfile"

    set -l actual (extract_json_field '"level":"error"' '.msg' "$tmpfile")
    rm -f "$tmpfile"

    assert_not_empty "$actual" "正常系: 抽出結果が空でない"
    assert_contains "disk full" "$actual" "正常系: disk full が含まれる"
    assert_eq "disk full timeout" "$actual" "正常系: 全件一致"
end

function test_missing_args
    set -l err (extract_json_field "only_one" 2>&1)
    set -l code $status
    assert_status 2 $code "異常系: 引数不足でステータス2"
    assert_contains "Usage:" "$err" "異常系: Usage メッセージが出る"
end

function test_over_args
    set -l err (extract_json_field "one" "two" "three" "four" 2>&1)
    set -l code $status
    assert_status 2 $code "異常系: 引数過多でステータス2"
    assert_contains "Usage:" "$err" "異常系: Usage メッセージが出る"
end

function test_missing_file
    extract_json_field "error" '.msg' "/tmp/no_such_file_999.jsonl" >/dev/null 2>&1
    assert_status 1 $status "異常系: 存在しないファイルでステータス1"
end
