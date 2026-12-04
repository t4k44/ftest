# `ftest` — Fish Shell Test Runner

Fish シェルの関数やスクリプトを軽量かつ読みやすい出力でテストするためのテストランナーです。`test_*.fish` ファイル内の `test_*` 関数を検出し、`PASS` / `FAIL` と差分・終了ステータスをわかりやすく表示します。

## 特徴

* **柔軟なターゲット指定:** 単一の `.fish` ファイル、ディレクトリ（配下の `test_*.fish`）、またはそれらを複数組み合わせた指定に対応（引数省略時は `./tests`）。
* **ライフサイクルフック:** テスト関数ごとの `setup` / `teardown` に対応し、テストごとの環境構築や一時ファイルの後片付けを分離可能。
* **豊富なアサーション:** `assert_eq`、`assert_status`、`assert_contains`、`assert_empty`、`assert_not_empty` を組み込みで提供。
* **セッションのクリーンアップ:** テストの成功・失敗にかかわらず、実行後にテスト用関数やアサーション関数（`functions -e`）を片付け、現在のシェルセッションを汚さない設計。実行前から存在した `test_*` 関数は削除しません。
* **タブ補完:** オプション（`-h`/`--help`、`-V`/`--version`）に加え、引数としてディレクトリと `.fish` ファイルのみを補完。

## インストール

### Fisher でのインストール

```fish
fisher install t4k44/ftest.git
fisher install /path/to/ftest   # ローカルディレクトリからインストール
```

コードを更新した際は、必要に応じて再インストールまたは `fisher update` で反映します。

### 手動インストール

TODO

## 使い方

```fish
# ./tests 内の test_*.fish を実行
ftest

# 特定のディレクトリまたは単一ファイルを指定
ftest tests/
ftest tests/test_example.fish

# 複数のファイル・ディレクトリをまとめて指定
ftest tests/test_a.fish tests/test_b.fish tests/integration/

# 最初の FAIL で中断
ftest --abort

# ヘルプ・バージョン表示
ftest --help
ftest --version
```

`ftest`のテストもftestにて記述してあります。
`git clone https://github.com/t4k44/ftest.git`したディレクトリにて、`bin/ftest tests/`とすることでテスト実行のサンプルが確認できます。

## テストの書き方

テストファイルは `test_*.fish` という命名規則で配置し、テストケースとなる関数は `test_` で始まる名前で定義します。

```fish
# tests/test_example.fish
set -l repo_root (path resolve (status dirname)/..)
source "$repo_root/my_helper.fish"

set -g tmpdir ""

function setup
    set -g tmpdir (mktemp -d)
end

function teardown
    if test -n "$tmpdir"; and test -d "$tmpdir"
        rm -rf "$tmpdir"
    end
    set -g tmpdir ""
end

function test_greet_output
    set -l actual (greet "Fish")
    assert_eq "Hello, Fish" "$actual" "挨拶メッセージが一致する"
    assert_not_empty "$actual" "出力が空でない"
end

function test_failing_command
    false
    assert_status 1 $status "失敗コマンドはステータス1を返す"
end
```

### 実行の仕様

* テストファイルは現在のシェルに `source` されます。`exit` やグローバル変数の変更は呼び出し元に影響します。
* 終了ステータスは、全て成功で `0`、失敗・構文エラー・ターゲット不在で `1` です。
* `PASS` は標準出力、`FAIL` と詳細は標準エラー出力に出ます。パイプやリダイレクトすると表示順が前後することがあります。
* 構文エラーのあるファイルは `FAIL` として扱い、後続ファイルの実行を続けます（`--abort` 指定時は中断）。
* アサーションが 1 件も実行されなかった `test_*` 関数は `FAIL` になります（途中で異常終了した場合の見逃し防止）。アサーションを使わない補助関数に `test_` 接頭辞を付けないでください。

## ミューテーションテスト（mutate）から使う

`bin/ftest` は `functions/ftest.fish` を読み込んで実行するラッパーです。fish 関数をインストールしていない環境や、`subprocess` からの呼び出しでも使えます。

```fish
bin/ftest tests/            # 全て成功なら終了ステータス 0、失敗があれば 1
bin/ftest --abort tests/    # 最初の FAIL で中断（mutant ごとの実行を速くする）
```

* 結果は終了ステータスで判断できます（`bats` と同じ扱い）。
* プロジェクトを複製して並列実行する場合に備え、テストでは固定の `/tmp/...` を使わず `mktemp` を使い、`teardown` で片付けてください。
* テストファイルは `(status dirname)` からの相対で対象コードを `source` してください。複製先のコードが読み込まれます。

## アサーション一覧

| 関数 | 引数 | 説明 |
| --- | --- | --- |
| `assert_eq` | `expected actual label` | 文字列が完全一致するか検証します |
| `assert_status` | `expected_code actual_code label` | 終了ステータス（数値）が一致するか検証します |
| `assert_contains` | `needle haystack label` | `haystack` に部分文字列 `needle` が含まれるか検証します（`*` `?` はリテラル扱い） |
| `assert_empty` | `actual label` | 値が空文字であるか検証します |
| `assert_not_empty` | `actual label` | 値が空文字でないか検証します |

## 外部コマンドのモック（`PATH` 利用）

`rg` や `jq` などの外部コマンドに依存する処理をテストする場合は、`setup` で一時ディレクトリを作成し、ダミー実行ファイルを置いて `PATH` の先頭に追加する方法が使えます。

```fish
function setup
    set -g mock_bin (mktemp -d)
    printf '#!/usr/bin/env fish\necho "mocked"\n' > "$mock_bin/jq"
    chmod +x "$mock_bin/jq"
    set -gx PATH "$mock_bin" $PATH
end

function teardown
    set -l idx (contains -i -- "$mock_bin" $PATH)
    and set -e PATH[$idx]
    test -n "$mock_bin"; and rm -rf "$mock_bin"
end
```

## 開発・確認のヒント

* 構文チェックには `fish --no-execute <ファイル>` を活用できます。
* Fish スクリプトの整形には `fish_indent` を使うとスタイルを揃えやすくなります。
