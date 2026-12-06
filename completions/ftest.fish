# オプション（オプション未入力時、または '-' で始まるときに出す）
complete -c ftest -s h -l help -d 'ヘルプを表示'
complete -c ftest -s V -l version -d 'バージョンを表示'
complete -c ftest -l abort -d '最初の FAIL で中断'
complete -c ftest -l coverage -d '行カバレッジを計測'

# --cov-src / --cov-lcov は --coverage と一緒に使うオプションなので、--coverage があるときだけ候補に出す。
# 値はテストターゲットと違い、ファイルもディレクトリも拡張子を問わず補完する
# （-r: 値が必須、-F: 下の -x に関係なくファイル補完を有効にする）
complete -c ftest -l cov-src -n '__fish_seen_argument -l coverage' -r -F -d '計測対象のファイルまたはディレクトリ'
complete -c ftest -l cov-lcov -n '__fish_seen_argument -l coverage' -r -F -d 'LCOV 形式の出力先ファイル'

# 引数: ディレクトリと .fish ファイルだけを補完する
# -x でデフォルトの全ファイル補完を止め、独自候補を返す
function __ftest_complete_targets
    # トークンはエスケープを解いた字面として扱う（空白を含むパスでも補完できるように）
    set -l token (commandline -ct | string unescape)

    # 入力済みの「最後の / まで」を接頭辞として、その中身を候補にする
    # （'tests/' のように / で終わっていても、'./te' のように ./ から始まっていても扱える）
    set -l prefix (string replace -r '[^/]*$' '' -- "$token")
    set -l dir "$prefix"
    test -z "$dir"; and set dir "./"

    test -d "$dir"; or return

    # 隠しファイルも含めて列挙する（グロブでは . で始まる名前が漏れる）。
    # -H: 先頭がディレクトリへのリンクでも辿る
    for p in (find -H "$dir" -maxdepth 1 -mindepth 1 2>/dev/null | sort)
        set -l name (basename -- "$p")
        if test -d "$p"
            # ディレクトリ候補（末尾に / を付けて辿りやすくする）
            set -l candidate "$prefix$name/"
            # トークンはグロブではなく前方一致で比べる（* や [ を打っても誤動作しない）
            if test (string sub -l (string length -- "$token") -- "$candidate") = "$token"
                printf '%s\tディレクトリ\n' "$candidate"
            end
        else if string match -q -- '*.fish' "$name"
            set -l candidate "$prefix$name"
            if test (string sub -l (string length -- "$token") -- "$candidate") = "$token"
                printf '%s\tテストファイル\n' "$candidate"
            end
        end
    end
end

complete -c ftest -x -a '(__ftest_complete_targets)'
