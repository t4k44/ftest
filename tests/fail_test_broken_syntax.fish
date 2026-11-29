# わざと if の end を忘れた構文エラーファイル
function test_broken_case
    if test "a" = "a"
        echo "missing end"
end
