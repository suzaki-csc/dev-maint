# dev-maint

開発環境と Mac を保守するものの置き場です。コマンド（`tools/`）、Claude Code のスキル（`skills/`）、`~/dev/CLAUDE.md` の元を、`setup.sh` で `~/dev/` に配って使います。git で管理します。

## ツール

| コマンド（使い方へのリンク） | 用途 |
|---|---|
| [`wt`](docs/wt.md) | multi-repo × multi-worktree の開発を、タスク単位で VS Code で扱う |
| [`brew-maint`](docs/brew-maint.md) | Homebrew を `~/.Brewfile` で保守する。Mac の状態を Brewfile に反映する（`dump`）、Brewfile を元に最新にする（`update`）、定期実行 |

使い方は、コマンド名のリンク先のドキュメント（[wt](docs/wt.md)、[brew-maint](docs/brew-maint.md)）を参照してください。

## まず全体像: フォルダは 2 つあります

| 場所 | 役割 |
|---|---|
| **このフォルダ**（`setup.sh` があるところ） | **元**。git で管理する。コマンド・スキル・`CLAUDE.md` の元がある |
| **`~/dev/`** | **実際に使う場所**。`setup.sh` が作る。このマシンの設定（`repos.json` など）もここにある |

```
このフォルダ ──(./setup.sh)──▶ ~/dev/   ← 以後はここのコマンド・スキルを使う
```

どのファイルを、どちらで直すかは、次の「配布と修正の決まり」で決まっています。

## 配布と修正の決まり

### ファイルごとの持ち主

ファイルごとに、**直す場所は決まっています**。決まった場所以外で直すと、直した内容が消えたり、止まったりします。

| 区分 | 元（このフォルダ） | 配り先（`~/dev/`） | 直す場所 | `setup.sh` の動き |
|---|---|---|---|---|
| **A. 配るだけ** | `tools/` | `tools/` | **このフォルダだけ** | 毎回上書き。`~/dev` 側で直すと、次の実行で消える |
| | `dev-root/CLAUDE.md` | `CLAUDE.md` | **このフォルダだけ** | 毎回上書き。`~/dev` 側で直してあれば、`CLAUDE.md.bak-<日時>` に退避してから上書き |
| **B. このマシンのもの** | `repos.json.example` | `repos.json` | **`~/dev` だけ** | 無いときだけ作る。以後は触らない |
| | `templates/` | `templates/` | **`~/dev` だけ** | 同上 |
| | `dev-root/CLAUDE.local.md.example` | `CLAUDE.local.md` | **`~/dev` だけ** | 同上。このマシン固有の規則（repo 名・project・Jira など）を書く |
| **C. 両方で直す** | `skills/<名前>/` | `.claude/skills/<名前>/` | **どちらでも**（下の 2 つの流れ） | 前回配った内容と比べ、`~/dev` 側に未取り込みの変更があれば、上書きせず止まる |

- B の元（`*.example`、`templates/`）は、初めて配るときの**初期値**です。このフォルダで直しても、すでにある `~/dev` 側には反映されません。
- B は、このマシンだけのものなので、git には入りません（`~/dev` は、このフォルダの外です）。

### 業務フロー

直す内容で、どちらかを選びます。どちらも、最後は PR までです。

**流れ1: `~/dev` を直す**（作業中に気づいた、スキルの小さな修正。C のスキルだけ）

1. このフォルダを最新にする（`git pull`）
2. `./setup.sh` で、最新を `~/dev` に配る（`~/dev` 側に未取り込みの変更があれば、ここで止まる。先に手順 4 を実行する）
3. `~/dev/.claude/skills/` のスキルを直す
4. `./setup.sh --pull-skills` で、このフォルダに取り込む
5. このフォルダで、ブランチを切って commit し、PR を作る

**流れ2: このフォルダを直す**（スキルの修正が目的のとき、または A の `tools/`・`CLAUDE.md` を直すとき）

1. このフォルダを最新にする（`git pull`）
2. `./setup.sh --pull-skills` で、`~/dev` 側の変更を取り込む
3. このフォルダの `skills/`、`tools/`、`dev-root/CLAUDE.md` を直す
4. `./setup.sh` で、`~/dev` に配って確かめる
5. 修正の単位ごとに commit し、PR を作る

流れ2は、修正の単位で commit を分けられます。流れ1は、取り込みで差分がまとまります。

### 止まったとき

- スキルの状態は `./setup.sh --skills-status` で見られます（`same` / `src-changed` / `dst-changed` / `conflict` / `unknown`）。
- `conflict` などで止まったときは、差分が表示されます。`~/dev` 側を採用するなら `--pull-skills`、このフォルダを採用するなら `--force-skills`（`~/dev` 側は `~/dev/.claude/skills-backup/` に退避）。
- スキルの中身には、repo・project・業務に固有の情報を書きません（`skills/wt-task/SKILL.md` の「このスキルに書くこと・書かないこと」）。固有の規則は、`~/dev/CLAUDE.local.md` と、各 repo の `CLAUDE.md` に書きます。

## インストール

```bash
# 1. このフォルダで実行する (~/dev ができて、コマンド・スキル・CLAUDE.md が配られる)
./setup.sh

# 2. コマンドを使えるようにする (一度だけ)
echo 'export PATH="$HOME/dev/tools:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

あとは、使うツールのドキュメントに進んでください。このフォルダは消さずに残してください。更新したいときに、`./setup.sh` をもう一度実行します。

### setup.sh のオプション

```bash
./setup.sh                      # ~/dev を作って、コマンド・スキル・CLAUDE.md を配置 (既存の repos.json / templates / CLAUDE.local.md は上書きしない)
./setup.sh --skills-status      # スキルの状態を見る (same / src-changed / dst-changed / conflict / unknown)
./setup.sh --pull-skills        # ~/dev 側で直したスキルを、このフォルダに取り込む
./setup.sh --force-skills       # このフォルダの内容で、~/dev 側のスキルを上書きする (~/dev 側は先に退避)
./setup.sh --apply-git-config   # 上に加えて、推奨の git グローバル設定も適用する (詳細: docs/wt.md)
DEV_ROOT=~/work ./setup.sh      # ~/dev 以外に作る (その場合は ~/.zshrc にも export DEV_ROOT=~/work が必要)
```

何度実行しても安全です。何が上書きされ、何が残るかは「配布と修正の決まり」の表のとおりです。

## `~/dev/` の中身（`setup.sh` が作る）

```
~/dev/
├── CLAUDE.md                  # Claude Code 向けのルール (このフォルダの dev-root/CLAUDE.md が元。毎回上書きされる。末尾で CLAUDE.local.md を読み込む)
├── CLAUDE.local.md            # このマシン固有の規則 (repo 名・project・Jira など)。上書きされない。このフォルダの管理の外
├── .claude/skills/            # Claude Code のスキル (このフォルダの skills/ が元)
├── repos.json                 # wt の設定
├── repos/                     # wt の clone 置き場
├── work/                      # wt のタスクごとの作業場所
├── templates/                 # wt の workspace テンプレート
└── tools/
    ├── wt                     # multi-worktree の管理
    └── brew-maint             # Homebrew の保守
```

`wt` が使うもの（`repos.json`、`repos/`、`work/`、`templates/`）の中身は、[docs/wt.md](docs/wt.md) にあります。`brew-maint` が使う設定や状態は、`~/dev/` ではなく `~/.config/brew-maint/` と `~/.local/state/brew-maint/` に置かれます（[docs/brew-maint.md](docs/brew-maint.md)）。

## このフォルダの構成

```
dev-maint/
├── README.md             # このファイル (入口)
├── docs/
│   ├── wt.md             # wt の使い方
│   └── brew-maint.md     # brew-maint の使い方
├── setup.sh              # インストーラ (tools/ の全コマンドと templates/ を ~/dev に配置)
├── tools/                # コマンド本体 (1 コマンド = 1 ファイル)
│   ├── wt
│   └── brew-maint
├── templates/            # wt の workspace テンプレート
├── skills/               # Claude Code のスキル (1 スキル = 1 フォルダ)。~/dev/.claude/skills/ に配る
│   └── wt-task/
├── dev-root/
│   ├── CLAUDE.md                 # ~/dev/CLAUDE.md の元 (汎用の規則だけ)
│   └── CLAUDE.local.md.example   # ~/dev/CLAUDE.local.md の雛形
├── repos.json.example    # wt の repos.json の雛形
└── tests/smoke.sh        # 全コマンドの動作確認
```

## git での管理

このフォルダは git のリポジトリです。次のものは管理に入れません（`.gitignore`）。

- `OLD/`: 修正前の写し
- `wt-task-notes/`: スキルの経緯のメモ（チケット番号などの業務固有の情報を含む）
- `.claude/`: Claude Code の作業用フォルダ

`repos.json`（実際の設定）や `CLAUDE.local.md`（このマシン固有の規則）は、`~/dev/` にあり、このフォルダには入りません。

## 動作確認

```bash
/bin/bash tests/smoke.sh   # wt と brew-maint を確認。一時ディレクトリ内で完結する (~/dev・~/.config・本物の brew や ~/.Brewfile には触れない)
```

## コマンドを足すとき

`tools/` のコマンドは、次の約束を揃えています。新しく足すときも、これに合わせてください。

1. **`tools/<名前>` に置く。** bash（macOS 標準の 3.2 で動くこと）で、`set -euo pipefail`、冒頭のコメントに使い方を書く。`setup.sh` が `tools/*` をまとめて配置するので、`setup.sh` の修正は要りません。
2. **設定は、環境変数か `~/.config/<名前>/config`** で変えられるようにする。状態（ログやバックアップ）は `~/.local/state/<名前>/` に置く。
3. **メッセージは `<名前>: ...` の形**（`die` / `warn` / `info`）にする。確認だけしたいときの `-n`（`--dry-run`）を用意する。
4. **`docs/<名前>.md` を書き**、この README の「ツール」の表に足す。
5. **`tests/smoke.sh` にテストを足す。** 本物の `~/dev`・`~/.config`・外部コマンド（`brew` など）には触れず、一時ディレクトリとスタブで確認する。
