function extract_json_field --description "rgで絞り込んだJSON行から指定フィールドを抽出する"
    function __is_argc_valid
        test $argv[1] -lt 2; or test $argv[1] -gt 3
    end

    set -l argc (count $argv)
    if __is_argc_valid $argc
        echo "Usage: extract_json_field <pattern> <jq_filter> [file]" >&2
        return 2
    end

    set -l pattern $argv[1]
    set -l jq_filter $argv[2]
    set -l target_file $argv[3]

    for cmd in rg jq
        if not command -q $cmd
            echo "$cmd not found" >&2
            return 127
        end
    end

    set -l rg_opts --no-heading --no-line-number --no-filename -- "$pattern"

    set -l rg_ret
    if test -n "$target_file"
        if not test -f "$target_file"
            echo "File not found: $target_file" >&2
            return 1
        end
        set rg_ret (rg $rg_opts "$target_file")
    else
        if isatty stdin
            echo "Error: no input file and stdin is a TTY" >&2
            return 2
        end
        set rg_ret (rg $rg_opts)
    end

    test (count $rg_ret) -eq 0; and return 1
    echo $rg_ret | jq -r "$jq_filter"
end
