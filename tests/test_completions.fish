set -g comp_file (path resolve (status dirname)/../completions/ftest.fish)

set -g tmpdir ""

function setup
    set -g tmpdir (mktemp -d)
    mkdir -p "$tmpdir/sub" "$tmpdir/bin"
    : >"$tmpdir/sub/a_test.fish"
    : >"$tmpdir/sub/other.txt"
    : >"$tmpdir/plain.txt"
    : >"$tmpdir/bin/tool"
end

function teardown
    if test -n "$tmpdir"; and test -d "$tmpdir"
        rm -rf "$tmpdir"
    end
    set -g tmpdir ""
end

# $tmpdir をカレントにして、$argv[1] を入力した時点の補完候補を1行1件で返す
function __complete --argument-names line
    command fish -c "cd '$tmpdir'; source '$comp_file'; complete -C '$line'" 2>&1
end

# ---- オプション
function test_completion_offers_all_options
    set -l out (__complete "ftest -")

    string match -qr '^-h\t' -- $out
    assert_status 0 $status "-h が補完される"
    string match -qr '^--help\t' -- $out
    assert_status 0 $status "--help が補完される"
    string match -qr '^-V\t' -- $out
    assert_status 0 $status "-V が補完される"
    string match -qr '^--version\t' -- $out
    assert_status 0 $status "--version が補完される"
    string match -qr '^--abort\t' -- $out
    assert_status 0 $status "--abort が補完される"
    string match -qr '^--coverage\t' -- $out
    assert_status 0 $status "--coverage が補完される"
end

function test_completion_version_short_option_is_uppercase
    set -l out (__complete "ftest -")

    string match -qr '^-v\t' -- $out
    assert_status 1 $status "小文字の -v は補完しない（本体の短縮形は -V）"
end

function test_completion_cov_options_require_coverage
    set -l without (__complete "ftest --")
    set -l with (__complete "ftest --coverage --")

    string match -qr '^--cov-src\t' -- $without
    assert_status 1 $status "--coverage がなければ --cov-src は出さない"
    string match -qr '^--cov-lcov\t' -- $without
    assert_status 1 $status "--coverage がなければ --cov-lcov は出さない"
    string match -qr '^--cov-src\t' -- $with
    assert_status 0 $status "--coverage があれば --cov-src を出す"
    string match -qr '^--cov-lcov\t' -- $with
    assert_status 0 $status "--coverage があれば --cov-lcov を出す"
end

function test_completion_cov_lcov_value_completes_files
    set -l out (__complete "ftest --coverage --cov-lcov ")

    contains -- plain.txt $out
    assert_status 0 $status "--cov-lcov の値はファイルを補完する"
    contains -- sub/ $out
    assert_status 0 $status "--cov-lcov の値はディレクトリも補完する"
end

# ---- --cov-src の値
function test_completion_cov_src_value_completes_any_file_and_dir
    set -l out (__complete "ftest --coverage --cov-src ")

    contains -- plain.txt $out
    assert_status 0 $status "拡張子を問わずファイルを補完する"
    contains -- bin/ $out
    assert_status 0 $status "ディレクトリを補完する"
end

function test_completion_cov_src_value_inside_directory
    set -l out (__complete "ftest --coverage --cov-src bin/")

    contains -- bin/tool $out
    assert_status 0 $status "ディレクトリの中の拡張子なしファイルも補完する"
end

function test_completion_cov_src_value_with_equals
    set -l out (__complete "ftest --coverage --cov-src=su")

    contains -- --cov-src=sub/ $out
    assert_status 0 $status "--cov-src=PATH の形でも補完する"
end

# ---- テストターゲット
function test_completion_targets_are_only_dirs_and_fish_files
    set -l out (__complete "ftest ")

    contains -- (printf 'sub/\tディレクトリ') $out
    assert_status 0 $status "ディレクトリを候補に出す"
    contains -- plain.txt $out
    assert_status 1 $status ".fish 以外のファイルは候補に出さない"
end

function test_completion_targets_list_directory_contents_after_slash
    set -l out (__complete "ftest sub/")

    contains -- (printf 'sub/a_test.fish\tテストファイル') $out
    assert_status 0 $status "末尾が / のとき、そのディレクトリ内の .fish を候補に出す"
    contains -- sub/other.txt $out
    assert_status 1 $status "ディレクトリ内でも .fish 以外は出さない"
end

function test_completion_targets_work_with_dot_slash_prefix
    set -l out (__complete "ftest ./su")

    contains -- (printf './sub/\tディレクトリ') $out
    assert_status 0 $status "./ から始まる入力でも補完できる"
end

function test_completion_targets_skip_files_without_fish_extension
    set -l out (__complete "ftest bin/")

    assert_eq 0 (count $out) "bin/ の中に .fish がなければ候補なし"
end

function test_completion_targets_include_hidden_files_and_dirs
    : >"$tmpdir/.hidden.fish"
    mkdir -p "$tmpdir/.hdir"

    set -l out (__complete "ftest .h")

    contains -- (printf '.hidden.fish\tテストファイル') $out
    assert_status 0 $status "隠しファイルも候補に出す"
    contains -- (printf '.hdir/\tディレクトリ') $out
    assert_status 0 $status "隠しディレクトリも候補に出す"
end

function test_completion_token_is_not_treated_as_glob
    set -l out (__complete "ftest sub/*")

    assert_eq 0 (count $out) "* を打ってもグロブとして展開しない"
end

function test_completion_targets_with_space_in_path
    mkdir -p "$tmpdir/my dir"
    : >"$tmpdir/my dir/t.fish"

    set -l out (__complete 'ftest my\ dir/')

    contains -- (printf 'my dir/t.fish\tテストファイル') $out
    assert_status 0 $status "空白を含むパスでも補完できる"
end
