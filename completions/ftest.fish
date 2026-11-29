# オプション（オプション未入力時、または '-' で始まるときに出す）
complete -c ftest -s h -l help -d 'ヘルプを表示'
complete -c ftest -s V -l version -d 'バージョンを表示'

# 引数: ディレクトリと .fish ファイルだけを補完する
# -x でデフォルトの全ファイル補完を止め、独自候補を返す
function __ftest_complete_targets
    set -l token (commandline -ct)
    set -l dir (dirname -- "$token")
    set -l base (basename -- "$token")

    # 入力中に '/' が含まれない場合はカレントディレクトリを対象にする
    if not string match -q -- '*/*' "$token"
        set dir "."
        set base "$token"
    end

    # ディレクトリ候補（末尾に / を付けて辿りやすくする）
    for p in "$dir"/*
        test -e "$p"; or continue
        set -l name (basename -- "$p")
        if test -d "$p"
            set -l candidate (test "$dir" = "."; and echo "$name/"; or echo "$dir/$name/")
            if string match -q -- "$token*" "$candidate"
                printf '%s\tディレクトリ\n' "$candidate"
            end
        else if string match -q -- '*.fish' "$name"
            set -l candidate (test "$dir" = "."; and echo "$name"; or echo "$dir/$name")
            if string match -q -- "$token*" "$candidate"
                printf '%s\tテストファイル\n' "$candidate"
            end
        end
    end
end

complete -c ftest -x -n 'not __fish_seen_argument' -a '(__ftest_complete_targets)'
