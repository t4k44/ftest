# `ftest` — Fish Shell Test Runner

[![MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![tests](https://github.com/t4k44/ftest/actions/workflows/test.yml/badge.svg)](https://github.com/t4k44/ftest/actions/workflows/test.yml)
[![codecov](https://codecov.io/gh/t4k44/ftest/graph/badge.svg)](https://codecov.io/gh/t4k44/ftest)
[![mutation](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/t4k44/ftest/badges/mutation.json)](https://github.com/t4k44/mutsh)
[![fish](https://img.shields.io/badge/fish-4.0+-blue.svg)](https://fishshell.com)
<!--
[![release](https://img.shields.io/github/v/release/t4k44/ftest)](https://github.com/t4k44/ftest/releases)
-->

Fish シェルの関数やスクリプトをテストするための、軽量なテストランナーです。`test_*.fish` ファイル内の `test_*` 関数を検出し、`PASS` / `FAIL` と差分・終了ステータスをわかりやすく表示します。

## 特徴

* **柔軟なターゲット指定:** 単一の `.fish` ファイル、ディレクトリ（配下の `test_*.fish`）、またはそれらを複数組み合わせた指定に対応（引数省略時は `./tests`）。
* **ライフサイクルフック:** テスト関数ごとの `setup` / `teardown` に対応し、テストごとの環境構築や一時ファイルの後片付けを分離可能。
* **豊富なアサーション:** `assert_eq`、`assert_status`、`assert_contains`、`assert_empty`、`assert_not_empty` を組み込みで提供。
* **セッションのクリーンアップ:** テストの成功・失敗にかかわらず、実行後にテスト用関数やアサーション関数を `functions -e` で片付け、現在のシェルセッションを汚さない設計。実行前から存在した `test_*` 関数は削除しません。テストファイルが定義した補助関数や `set -g` 変数もファイルごとに片付けるため、ファイル同士は互いの定義を共有しません。
* **入れ子実行の防止:** `ftest` の実行中に同一セッションで `ftest` を呼ぶとエラーになります（入れ子にしたい場合は `bin/ftest` や `fish -c` で子プロセスとして実行してください）。
* **行カバレッジ計測:** `--coverage` で、テストが実行したソースの行を計測し、ファイルごとの割合と未実行の行番号を表示。元のファイルは変更せず、作業用コピーを計装して実行します。`--cov-lcov` で LCOV 形式にも書き出せ、Codecov などに送れます。
* **タブ補完:** オプション（`-h`/`--help`、`-V`/`--version`、`--abort`、`--coverage`、`--cov-src`、`--cov-lcov`）に加え、テストターゲットとしてディレクトリと `.fish` ファイルのみを補完。`--cov-src`  と `--cov-lcov` の値には任意のファイル・ディレクトリが補完候補になります（`--coverage` があるときだけ候補に出ます）。

## インストール

### Fisher でのインストール

```fish
fisher install t4k44/ftest.git
fisher install /path/to/ftest   # ローカルディレクトリからインストール
```

### 手動インストール

```fish
git clone https://github.com/t4k44/ftest.git
cd ftest
mkdir -p ~/.config/fish/{completions,functions}
install -m 644 functions/ftest.fish          ~/.config/fish/functions/
install -m 644 functions/ftest_coverage.fish ~/.config/fish/functions/
install -m 644 completions/ftest.fish        ~/.config/fish/completions/
```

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

ftest 自身のテストも ftest で記述しています。
`git clone https://github.com/t4k44/ftest.git` で取得したディレクトリで `bin/ftest tests/` を実行すると、動作サンプルを確認できます。

### coverage

テストが実行したソースの行を計測し、ファイルごとのカバレッジと未実行の行番号を表示します。

```fish
ftest --coverage                            # functions/ と bin/ を計測(存在するもの)
ftest --coverage --cov-src functions lib    # 計測対象を指定(ファイルかディレクトリ、複数可)
ftest --coverage --abort tests/test_foo.fish
ftest --coverage --cov-lcov lcov.info       # LCOV 形式でファイルへ出力
```

例：ftest 自身のカバレッジ計測結果
```fish
$ ftest --coverage
…（中略）…
---
Passed: 158, Failed: 0

Coverage:
  bin/ftest                           2/2  100.0%
  functions/ftest.fish            108/116   93.1%
    uncovered: 111, 119, 126-127, 129, 134-135, 137
  functions/ftest_coverage.fish   165/169   97.6%
    uncovered: 239, 266-268
  TOTAL                           275/287   95.8%
```

仕組みと仕様:

* 各ソース行の先頭に「実行された行を記録するプローブ」を前置した**作業用コピー**を作り、その中でテストを実行します。元のファイルは変更しません。
* テストが `fish -c` で起動する子プロセス（`bin/ftest` など）の実行も記録されます。
* `--cov-src` は `--coverage` と一緒に指定します。ディレクトリを指定した場合は、`.fish` ファイルと shebang に `fish` を含むファイルが対象です（ファイルを直接指定した場合は拡張子を問いません）。
* 終了ステータスは通常実行と同じで、テストが失敗してもカバレッジは表示されます。`--abort` も使えます。
* 次の行は計測対象に含めません（分母に入りません）。
  * 空行、コメント行、`end` / `else` / `case` / `and` / `or` で始まる行
  * 複数行にまたがる引用符やコマンド置換の内側、`\` 継続の続きの行
  * `$status` / `$pipestatus` を読む行と、引数なしの `return` / `exit`（プローブが直前のステータスを書き換えてしまうため）
* 作業用コピーに含まれるのは、`functions/`、`completions/`、`conf.d/`、`bin/`、`tests/`、および `--cov-src` とテストターゲットの最上位のファイル・ディレクトリです。それ以外にあるファイルを参照するテストは、コピーの中では動きません。
* テストターゲットは、カレントディレクトリの配下に置いてください。
* `--cov-src` もカレントディレクトリ配下を指定してください（相対パスでも絶対パスでも指定できます）。配下にシンボリックリンクがある場合は、リンク先ではなく作業用コピー側を計装するので、リンク先のファイルは変更されません。
* ftest 自身を計測する場合、外側で動作している ftest は計測対象外です。作業用コピーの ftest が動くのは、テストが `bin/ftest` を起動したときだけです。

#### LCOV 形式と Codecov

`--cov-lcov FILE` で、カバレッジを [LCOV 形式](https://github.com/linux-test-project/lcov)のファイルに書き出します。`genhtml` による HTML レポートや、Codecov・Coveralls、エディタのカバレッジ表示プラグインで使えます。

```fish
$ ftest --coverage --cov-lcov lcov.info
$ head -6 lcov.info
TN:
SF:bin/ftest
DA:2,41
DA:3,41
LF:2
LH:2
```

* `SF:` はカレントディレクトリからの相対パスです。リポジトリのルートで実行してください。
* `DA:行番号,実行回数` は、計測対象にした行だけが出ます（実行されなかった行は `0`）。
* 関数単位・分岐単位のカバレッジ（`FN` / `BRDA`）は出力しません。

GitHub Actions から Codecov に送る例です。

```yaml
- uses: actions/checkout@v5

- name: install dependencies
  run: sudo apt-get update && sudo apt-get install -y fish jq ripgrep

- name: test with coverage
  run: fish bin/ftest --coverage --cov-lcov lcov.info tests/

- uses: codecov/codecov-action@v5
  if: always()
  with:
    files: ./lcov.info
    token: ${{ secrets.CODECOV_TOKEN }}
```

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

## ミューテーションテスト（[`mutsh`](https://github.com/t4k44/mutsh)）から使う

ミューテーションテストは、テストが「壊れたコードを見つけられるか」を確かめる手法です。コードに小さな変更(例: `&&` を `||` に、`return 1` を `return 0` に)を入れてもテストが通ってしまう場合、その部分のテストには不備があると判断します。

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

引数の数が合わない場合は FAIL になります。複数行の出力を値として渡すときは、`string collect` で1要素にしてください（例: `assert_eq 期待値 (some_command | string collect) ラベル`）。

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
