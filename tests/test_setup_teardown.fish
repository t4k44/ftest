set -l repo_root (path resolve (status dirname)/..)
source "$repo_root/tests/fixtures/extract_json_field.fish"

set -g test_tmpdir ""
set -g test_sample_file ""

function setup
    set -g test_tmpdir (mktemp -d)
    set -g test_sample_file "$test_tmpdir/data.jsonl"
    printf '%s\n' \
        '{"level":"info","msg":"started"}' \
        '{"level":"error","msg":"disk full"}' > "$test_sample_file"
end

function teardown
    if test -n "$test_tmpdir"; and test -d "$test_tmpdir"
        rm -rf "$test_tmpdir"
    end
    set -g test_tmpdir ""
    set -g test_sample_file ""
end

function test_extract_from_setup_file
    set -l actual (extract_json_field '"level":"error"' '.msg' "$test_sample_file" | string collect)
    assert_eq "disk full" "$actual" "setupで作ったファイルから抽出できる"
end
