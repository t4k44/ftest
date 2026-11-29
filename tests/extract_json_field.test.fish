source ./extract_json_field.fish

set -l tmpfile (mktemp)
printf '%s\n' \
    '{"level":"info","msg":"started"}' \
    '{"level":"error","msg":"disk full"}' \
    '{"level":"error","msg":"timeout"}' > "$tmpfile"

set -l actual (extract_json_field '"level":"error"' '.msg' "$tmpfile")
set -l expected (printf 'disk full\ntimeout')
@test "正常系: rgで絞り込んだJSONから指定フィールドを抽出できる" "$actual" = "$expected"

rm -f "$tmpfile"

extract_json_field "only_one_arg" >/dev/null 2>&1
set -l code $status
@test "異常系: 引数が足りない場合は終了ステータス1を返す" $code -eq 1

extract_json_field "error" '.msg' "/tmp/definitely_missing_file_12345.jsonl" >/dev/null 2>&1
set -l missing_code $status
@test "異常系: 存在しないファイルを指定した場合は終了ステータス1を返す" $missing_code -eq 1
