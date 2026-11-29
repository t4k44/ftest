# functions/extract_json_field.fish
function extract_json_field --description "rgで絞り込んだJSON行から指定フィールドを抽出する"
    if test (count $argv) -lt 2
        echo "Usage: extract_json_field <pattern> <jq_filter> [file]" >&2
        return 1
    end

    set -l pattern $argv[1]
    set -l jq_filter $argv[2]
    set -l target_file $argv[3]

    if not command -q rg
        echo "rg not found" >&2
        return 127
    end

    if not command -q jq
        echo "jq not found" >&2
        return 127
    end

    if test -n "$target_file"
        if not test -f "$target_file"
            echo "File not found: $target_file" >&2
            return 1
        end
        rg --no-heading -- "$pattern" "$target_file" | jq -r "$jq_filter"
    else
        rg --no-heading -- "$pattern" | jq -r "$jq_filter"
    end
end
