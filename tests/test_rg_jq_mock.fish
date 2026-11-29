set -l repo_root (path resolve (status dirname)/..)
source "$repo_root/extract_json_field.fish"

function test_jq_mocked_output
  set -l tmpdir (mktemp -d)
  set -l input_file "$tmpdir/events.jsonl"
  set -l mock_bin "$tmpdir/bin"
  mkdir -p "$mock_bin"

  printf '%s\n' \
    '{"type":"alert","code":500}' \
    '{"type":"info","code":200}' > "$input_file"

  # jq のダミー実行ファイルを作成（引数を記録しつつ固定値を返す）
  set -l args_log "$tmpdir/jq_args.log"
  printf '%s\n' \
    '#!/bin/sh' \
    "printf '%s\\n' \"\$*\" >> \"$args_log\"" \
    'echo "MOCKED_FIELD"' > "$mock_bin/jq"
  chmod +x "$mock_bin/jq"

  set -l old_path $PATH
  set -gx PATH "$mock_bin" $PATH

  set -l actual (extract_json_field '"type":"alert"' '.code' "$input_file" | string collect)
  set -l code $status
  set -l logged_args (cat "$args_log" | string collect)

  set -gx PATH $old_path
  rm -rf "$tmpdir"

  assert_status 0 $code "モックjq利用時は終了ステータス0"
  assert_eq "MOCKED_FIELD" "$actual" "モックjqの出力が返る"
  assert_contains "-r .code" "$logged_args" "jqに期待する引数が渡されている"
end

function test_rg_and_jq_no_match
  set -l tmpdir (mktemp -d)
  set -l input_file "$tmpdir/events.jsonl"
  printf '%s\n' '{"type":"info","code":200}' > "$input_file"

  # rg で該当行が0件の場合、jq に渡らず空出力になる
  set -l actual (extract_json_field '"type":"not_found"' '.code' "$input_file" | string collect)
  rm -rf "$tmpdir"

  assert_empty "$actual" "該当行なしの場合は空出力になる"
end
