# ftest --coverage の実装。ftest.fish が --coverage 指定時にだけ source する。
#
# 方式: 計装（instrumentation）
#   各ソース行の先頭に「echo <ファイル>:<行番号> >>$FTEST_COV_FILE;」を同一行内で前置する。
#   行番号がずれず、環境変数経由で子プロセス（テストが起動する fish）にも伝播する。
#   元のファイルは変更せず、作業用コピーの中だけを計装してテストを走らせる。
#
# 計装しない行（分母に含めない）:
#   - 空行、コメント行、end / else / case / and / or で始まる行
#   - 行継続（\）の続き、複数行にまたがる引用符・コマンド置換の内側
#   - $status / $pipestatus を読む行、引数なしの return / exit
#     （プローブが直前のステータスを上書きして意味が変わってしまうため）

# 行頭に前置するプローブ付きでソースを stdout に出し、計装した行を manifest に追記する
function __ftest_cov_instrument --description 'fish ソースを計装して stdout に出力する' --argument-names src label manifest
    if not test -f "$src"; or not test -r "$src"
        echo "ftest: 計装対象のファイルを読めません: $src" >&2
        return 1
    end
    set -l lines (string split \n -- (string collect -N <"$src"))
    if test (count $lines) -gt 0; and test -z "$lines[-1]"
        set -e lines[-1]
    end

    set -l total (count $lines)
    set -l q ""       # 引用符の内側なら ' または "
    set -l depth 0    # ( ) のネストの深さ
    set -l cont 0     # 直前の行が \ で継続しているか
    set -l n 0

    for line in $lines
        set n (math $n + 1)
        set -l t (string trim -- "$line")

        # --- この行にプローブを置けるか ---
        set -l probe 0
        if test $cont -eq 0; and test -z "$q"; and test $depth -eq 0; and test -n "$t"
            if not string match -qr '^(#|[|&;<>]|(end|else|case|and|or)($|[\s;|&<>]))' -- "$t"
                set probe 1
            end
        end

        if test $probe -eq 1
            # 継続行を連結して、ステータスを読む文かどうかを調べる
            set -l logical "$t"
            set -l j $n
            while string match -qr '\\\\$' -- "$logical"; and test $j -lt $total
                set j (math $j + 1)
                set logical "$logical "(string trim -- "$lines[$j]")
            end
            if string match -qr '\$(pipestatus|status)\b|^(return|exit)\s*(;|$)' -- "$logical"
                set probe 0
            end
        end

        if test $probe -eq 1
            printf '%s\n' "echo "(string escape -- "$label:$n")" >>\$FTEST_COV_FILE; $line"
            printf '%s\n' "$label:$n" >>"$manifest"
        else
            printf '%s\n' "$line"
        end

        # --- 引用符・括弧・行継続の状態を更新する ---
        # 特殊文字を含まない行は状態が変わらないので、文字単位の走査を省く
        if not string match -qr "['\"()\\\\#]" -- "$line"
            set cont 0
            continue
        end

        set -l esc 0
        set -l prev " "
        for ch in (string split '' -- "$line")
            if test $esc -eq 1
                set esc 0
            else if test "$ch" = '\\'
                set esc 1
            else if test -n "$q"
                test "$ch" = "$q"; and set q ""
            else if test "$ch" = "'"; or test "$ch" = '"'
                set q "$ch"
            else if test "$ch" = "#"; and string match -qr '^[\s;]$' -- "$prev"
                break
            else if test "$ch" = "("
                set depth (math $depth + 1)
            else if test "$ch" = ")"; and test $depth -gt 0
                set depth (math $depth - 1)
            end
            set prev "$ch"
        end

        if test $esc -eq 1; and test -z "$q"
            set cont 1
        else
            set cont 0
        end
    end
end

# 昇順の行番号を「1, 4-6, 9」の形にまとめる
function __ftest_cov_ranges --description '行番号の列を範囲表記にまとめる'
    set -l segs
    set -l s
    set -l p

    for n in $argv
        if test -n "$s"; and test $n -eq (math $p + 1)
            set p $n
            continue
        end
        if test -n "$s"
            test $s -eq $p; and set -a segs $s; or set -a segs "$s-$p"
        end
        set s $n
        set p $n
    end
    if test -n "$s"
        test $s -eq $p; and set -a segs $s; or set -a segs "$s-$p"
    end

    string join ", " $segs
end

# manifest の各行に実行回数を付けた「ラベル:行<TAB>実行回数」の列を出す。
# 突き合わせは awk のハッシュで1回だけ行う（行ごとに hits を走査すると二重ループになるため）
function __ftest_cov_rows --description '計装行ごとに実行回数を付けた列を出力する' --argument-names manifest hits_file
    test -s "$manifest"; or return 0

    set -l hits "$hits_file"
    test -f "$hits"; or set hits /dev/null

    awk -v hits_file="$hits" '
        FILENAME == hits_file { count[$0]++; next }
        { print $0 "\t" (count[$0] + 0) }
    ' "$hits" "$manifest"
end

# manifest（計装した行）と hits（実行された行）からカバレッジを表示する
function __ftest_cov_report --description 'カバレッジのレポートを出力する' --argument-names manifest hits_file
    set -l rows (__ftest_cov_rows "$manifest" "$hits_file")
    if test (count $rows) -eq 0
        echo "Coverage: 計装対象の行がありません"
        return 0
    end

    set -l labels (string replace -r ':\d+\t\d+$' '' -- $rows | uniq)
    set -l width 5
    for label in $labels
        set width (math "max($width, "(string length -- "$label")")")
    end

    echo "Coverage:"
    set -l all_total 0
    set -l all_covered 0

    for label in $labels
        set -l pattern '^'(string escape --style=regex -- "$label")':(\d+)\t(\d+)$'
        set -l lines (string replace -rf -- $pattern '$1,$2' $rows)
        set -l covered (string match -rv -- ',0$' $lines | count)
        set -l missing (string replace -rf -- '^(\d+),0$' '$1' $lines)

        set -l count (count $lines)
        set all_total (math $all_total + $count)
        set all_covered (math $all_covered + $covered)

        printf '  %-*s %9s %6.1f%%\n' $width "$label" "$covered/$count" (math "$covered * 100 / $count")
        if test (count $missing) -gt 0
            echo "    uncovered: "(__ftest_cov_ranges $missing)
        end
    end

    printf '  %-*s %9s %6.1f%%\n' $width TOTAL "$all_covered/$all_total" (math "$all_covered * 100 / $all_total")
end

# manifest（計装した行）と hits（実行された行。実行のたびに1行）から LCOV 形式を stdout に出す
#   DA:<行番号>,<実行回数>  /  LF: 計装した行数  /  LH: 実行された行数
function __ftest_cov_lcov --description 'LCOV 形式のカバレッジを出力する' --argument-names manifest hits_file
    # manifest の各行に実行回数を付ける（行全体をキーにして突き合わせる。hits が空でも崩れない）
    set -l rows (__ftest_cov_rows "$manifest" "$hits_file")

    for label in (string replace -r ':\d+\t\d+$' '' -- $rows | uniq)
        set -l pattern '^'(string escape --style=regex -- "$label")':(\d+)\t(\d+)$'
        set -l lines (string replace -rf -- $pattern '$1,$2' $rows)
        set -l hit_count (string match -rv -- ',0$' $lines | count)

        echo "TN:"
        echo "SF:$label"
        printf 'DA:%s\n' $lines
        echo "LF:"(count $lines)
        echo "LH:$hit_count"
        echo "end_of_record"
    end
end

# fish スクリプトかどうか（拡張子 .fish、または shebang に fish を含む）
function __ftest_cov_is_fish --description 'fish スクリプトか判定する' --argument-names file
    string match -q -- '*.fish' "$file"; and return 0
    head -n 1 -- "$file" | string match -qr '^#!.*\bfish\b'
end

# ftest --coverage の本体
#   使い方: __ftest_cov_run --ftest-file PATH [--abort] [--src PATH]... [--lcov FILE] -- テストファイル（絶対パス）...
function __ftest_cov_run --description 'コピーを計装してテストを実行し、カバレッジを出力する'
    argparse 'abort' 'ftest-file=' 'src=+' 'lcov=' -- $argv
    or return 1

    set -l root (path resolve .)
    set -l root_re '^'(string escape --style=regex -- "$root")'/'

    # 計装対象。省略時は存在する functions / bin
    set -l srcs $_flag_src
    if test (count $srcs) -eq 0
        for d in functions bin
            test -e "$root/$d"; and set -a srcs $d
        end
    end

    # テストファイルをルートからの相対パスにする
    set -l rel_targets
    for f in $argv
        set -l rel (string replace -r -- $root_re '' "$f")
        if test "$rel" = "$f"
            echo "ftest: --coverage のテスト対象はカレントディレクトリ配下に置いてください: $f" >&2
            return 1
        end
        set -a rel_targets $rel
    end

    # 計装するファイルを集める（--cov-src は相対パスでも絶対パスでもよい）
    set -l files
    set -l rel_srcs
    for s in $srcs
        # ルート相対に正規化する。まず文字列として正規化し（リンク先がルート外でも
        # リンク自体が配下にあれば対象にできる）、駄目なら実パスでも試す
        set -l abs "$s"
        string match -q '/*' -- "$s"; or set abs "$root/$s"
        set abs (path normalize "$abs")
        set -l rel (string replace -r -- $root_re '' "$abs")
        if test "$rel" = "$abs"
            set -l resolved (path resolve "$s")
            set -l rel2 (string replace -r -- $root_re '' "$resolved")
            if test "$rel2" != "$resolved"
                set abs "$resolved"
                set rel "$rel2"
            end
        end
        if test "$rel" = "$abs"
            echo "ftest: --cov-src はカレントディレクトリ配下を指定してください: $s" >&2
            return 1
        end
        if test -d "$abs"
            set -a rel_srcs "$rel"
            for f in (find -L "$abs" -type f | sort)
                __ftest_cov_is_fish "$f"; and set -a files "$f"
            end
        else if test -f "$abs"
            set -a rel_srcs "$rel"
            set -a files "$abs"
        else
            echo "ftest: --cov-src が見つかりません: $s" >&2
            return 1
        end
    end
    if test (count $files) -eq 0
        echo "ftest: 計装できる fish ファイルがありません（対象: $srcs）" >&2
        return 1
    end
    set files (printf '%s\n' $files | sort -u)

    # 作業用コピーを作る（元のファイルには触らない）
    set -l tmp (mktemp -d)
    set -l work "$tmp/work"
    set -l cov_file "$tmp/hits"
    set -l manifest "$tmp/manifest"
    mkdir "$work"; and touch "$cov_file" "$manifest"

    # fisher のプラグイン構成（functions / completions / conf.d）と bin / tests は常にコピーする
    set -l tops functions completions conf.d bin tests
    for p in $rel_srcs $rel_targets
        set -a tops (string split -m1 / -- "$p")[1]
    end
    for d in (printf '%s\n' $tops | sort -u)
        test -e "$root/$d"; or continue
        if not cp -a "$root/$d" "$work/"
            echo "ftest: コピーに失敗しました: $d" >&2
            rm -rf "$tmp"
            return 1
        end
    end

    # コピー内のシンボリックリンクは実体のコピーに置き換える。
    # リンクのまま計装版を書き込むと、リンク先の元ファイルを壊してしまうため。
    # 壊れたリンク（リンク先が存在しない）は、そのまま残す
    for link in (find "$work" -type l)
        set -l target (readlink -f -- "$link")
        if test -e "$target"
            rm -f "$link"
            if not cp -aL "$target" "$link"
                echo "ftest: コピーに失敗しました: $link" >&2
                rm -rf "$tmp"
                return 1
            end
        end
    end

    # コピー側のファイルを計装版に置き換える。
    # シンボリックリンクを書き換えると元ファイルを壊すので、先に消してから書く
    for f in $files
        set -l rel (string replace -r -- $root_re '' "$f")
        rm -f "$work/$rel"
        __ftest_cov_instrument "$f" "$rel" "$manifest" >"$work/$rel"
        if test $status -ne 0
            echo "ftest: 計装に失敗しました: $rel" >&2
            rm -rf "$tmp"
            return 1
        end
        test -x "$f"; and chmod +x "$work/$rel"
    end

    # 作業用コピーの中でテストを実行する（hits は環境変数で子プロセスにも伝わる）
    set -l flags
    set -q _flag_abort; and set -a flags --abort
    env FTEST_COV_FILE="$cov_file" (status fish-path) -c 'cd $argv[1]; or exit 1; source $argv[2]; ftest $argv[3..-1]' \
        "$work" "$_flag_ftest_file" $flags $rel_targets
    set -l rc $status

    echo ""
    __ftest_cov_report "$manifest" "$cov_file"

    # LCOV はテストの成否にかかわらず書き出す（失敗した実行でもカバレッジを CI に送れるように）
    if set -q _flag_lcov
        if __ftest_cov_lcov "$manifest" "$cov_file" >"$_flag_lcov"
            echo "LCOV: $_flag_lcov"
        else
            echo "ftest: LCOV を書き出せませんでした: $_flag_lcov" >&2
            test $rc -eq 0; and set rc 1
        end
    end

    rm -rf "$tmp"

    return $rc
end
