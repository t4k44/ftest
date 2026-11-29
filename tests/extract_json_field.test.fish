function test_extract_error_messages
    set -l tmpfile (mktemp)
    printf '%s\n' \
        '{"level":"info","msg":"started"}' \
        '{"level":"error","msg":"disk full"}' \
        '{"level":"error","msg":"timeout"}' > "$tmpfile"

    set -l actual (extract_json_field '"level":"error"' '.msg' "$tmpfile")
    set -l expected (printf 'disk full\ntimeout')
    rm -f "$tmpfile"

    assert_eq "$expected" "$actual" "正常系: error行のmsgを抽出できる"
end

function test_missing_args
    extract_json_field "only_one" >/dev/null 2>&1
    assert_status 1 $status "異常系: 引数不足でステータス1"
end

function test_missing_file
    extract_json_field "error" '.msg' "/tmp/no_such_file_999.jsonl" >/dev/null 2>&1
    assert_status 1 $status "異常系: 存在しないファイルでステータス1"
end
