set -l repo_root (path resolve (status dirname)/..)
source "$repo_root/tests/fixtures/extract_json_field.fish"

set -g mock_tmpdir ""
set -g mock_input_file ""
set -g mock_old_path

function setup
  set -g mock_tmpdir (mktemp -d)
  set -g mock_input_file "$mock_tmpdir/events.jsonl"
  set -g mock_old_path $PATH

  printf '%s\n' \
    '{"type":"alert","code":500}' \
    '{"type":"info","code":200}' > "$mock_input_file"
end

function teardown
  if test (count $mock_old_path) -gt 0
    set -gx PATH $mock_old_path
  end
  if test -n "$mock_tmpdir"; and test -d "$mock_tmpdir"
    rm -rf "$mock_tmpdir"
  end

  set -eg mock_tmpdir
  set -eg mock_input_file
  set -eg mock_old_path
end

function test_jq_mocked_output
  set -l mock_bin "$mock_tmpdir/bin"
  mkdir -p "$mock_bin"

  # jq のダミー実行ファイルを作成（引数を記録しつつ固定値を返す）
  set -l args_log "$mock_tmpdir/jq_args.log"
  printf '%s\n' \
    '#!/bin/sh' \
    "printf '%s\\n' \"\$*\" >> \"$args_log\"" \
    'echo "MOCKED_FIELD"' > "$mock_bin/jq"
  chmod +x "$mock_bin/jq"

  set -gx PATH "$mock_bin" $PATH

  set -l actual (extract_json_field '"type":"alert"' '.code' "$mock_input_file" | string collect)
  set -l code $status
  set -l logged_args (cat "$args_log" | string collect)

  assert_status 0 $code "モックjq利用時は終了ステータス0"
  assert_eq "MOCKED_FIELD" "$actual" "モックjqの出力が返る"
  assert_contains "-r .code" "$logged_args" "jqに期待する引数が渡されている"
end

function test_rg_and_jq_no_match
  # rg で該当行が0件の場合、jq に渡らず空出力になる
  set -l actual (extract_json_field '"type":"not_found"' '.code' "$mock_input_file" | string collect)

  assert_empty "$actual" "該当行なしの場合は空出力になる"
end
