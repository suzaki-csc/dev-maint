# ~/dev のルール (multi-repo × multi-worktree)

<!-- このファイルは dev-maint の setup.sh が配るファイル。毎回上書きされるので、直接編集しない (元: ~/dev-maint/dev-root/CLAUDE.md)。このマシン固有の規則は CLAUDE.local.md に書く (末尾で読み込む) -->

この配下は `wt` コマンドで管理している。作業の前にこのルールを守ること。

## 構成

```
~/dev/
├── repos.json      # 管理する repo の一覧 (本物。`wt` が読む。url / base / setup[] / copy[])
├── repos/<name>/   # 本体の clone。worktree の元。作業場所ではない
├── work/<task>/    # タスクごとの作業場所
│   ├── <repo>/     #   git worktree (branch = タスク名。BRANCH_PREFIX があれば先頭に付く)
│   ├── <task>.code-workspace   # 生成物
│   ├── .wt.env     #   WT_TASK / WT_PORT_BASE / COMPOSE_PROJECT_NAME
│   └── .envrc      #   direnv 用 (`dotenv .wt.env`)
├── logs/           # 親が書く実行の記録 (`<task>-実行記録.md`) と、未回答の依頼 (`<task>-未回答の依頼.md`)。`wt rm` の後も残る。git の外
├── templates/      # workspace のテンプレート
└── tools/          # インストール済みのコマンド (wt, brew-maint。直接編集しない)
```

## 守ること

1. **編集・commit・push は `work/<task>/<repo>/` の worktree の中だけで行う。**
   - `repos/<name>/` では、ファイルの編集、commit、`checkout` / `switch`、ブランチ作成をしない。読み取りと `fetch` / `pull` だけ。
   - 新しい作業を頼まれて、該当する `work/<task>/` が無ければ、先に `wt new` を使う (勝手に `repos/` で作業を始めない)。
2. **worktree の作成・追加・削除は `wt` で行う。**
   - `git worktree add/remove` を直接使わない。ディレクトリを `rm -rf` しない。
   - `wt rm` は未コミット / 未 push の変更があると拒否する。**`-f` はユーザーが明示的に指示したときだけ使う。**
3. **ポートは `work/<task>/.wt.env` の `WT_PORT_BASE` から決める。** `3000` などをハードコードしない。タスクごとに帯が違うので、固定すると別タスクと衝突する。
4. **`<task>.code-workspace` は生成物。** 手で編集しない (`wt add` で再生成される)。変えたいときは `templates/` のテンプレートを直す。
5. **複数 repo にまたがる変更**は、各 repo の worktree で同じタスク名のブランチを使い、PR は repo ごとに作る。
6. **未追跡ファイル** (`.env` など) は、worktree 作成時に本体から一度だけコピーされる。本体の `.env` を後から変えても、既存の worktree には反映されない。
   - コピーするのは `repos.json` の各 repo の `copy` に書いたファイルだけ。本体に無ければ警告を出して飛ばす（worktree は作られる）。コピーしたいファイルは、ユーザーが本体に置いておく（アカウント ID などの値を含むため、Claude は `repos/` に書かない）。
7. **認証は https + PAT。** PAT を URL (`https://user:token@...`)、ファイル、ログ、コミットに書かない。認証情報の入力はユーザーが行う。`fetch に失敗` や `origin/<base> がありません` と出たら、まず認証を疑う。

## よく使うコマンド

```bash
wt init                               # repos.json の repo を repos/ に clone
wt repos [-H] [-f]                    # repos.json の repo と clone 状況を表で一覧 (STATE: cloned / not-cloned / broken / orphan)。-f: 先に fetch して、pull が必要か (STATUS の behind:N) を最新で判定
wt repos pull [all|repo...]           # repos/ の clone を git pull --ff-only で最新にする (all か repo 省略で全部。base 以外のブランチにいる clone は飛ばす)
wt repos prune [-n] [repo]...         # repos.json に載っていない clone (orphan) を repos/ から消す。中身はチェックしない。ユーザーが指示したときだけ実行する (先に -n で対象を見せる)
wt new [--only] <task> <repo|project>...   # タスク作成 (worktree + .env コピー + セットアップ + workspace)。同じ project の repo も自動で一緒に作る。--only で渡した repo だけ
wt add [--only] <task> <repo|project>...   # 既存タスクに repo を追加 (作成済みの repo は飛ばす)
wt ls [-H]                            # 全 worktree を表で一覧 (-H: ヘッダなし。awk 向け)
wt open <task>                        # VS Code でタスクの workspace を開く (1 タスク 1 ウィンドウ)
wt claude [-n] [--only] [--desktop] <task> [repo] # repo の worktree で Claude を起動し、同じタスクの他の worktree を参照させる (タスクや worktree が無ければ作る。メモリは起動した repo のもの)。--desktop は Desktop で開く (他の worktree は .claude/settings.local.json で足す)
wt rm [-f] [-k] <task>                # 削除 (-f: 強制, -k: ブランチを残す)
```

## Mac のメンテナンス (`brew-maint`)

`~/.Brewfile` を軸に Homebrew を保守する。向きが逆の 2 つがある。

```bash
brew-maint dump [-n]                  # Mac の状態 → ~/.Brewfile (バックアップあり)。-n は差分を見るだけ
brew-maint update [-n]                # ~/.Brewfile → Mac (brew update + 未インストール分の導入 + アップグレード)。-n は見るだけ
```

- `update` は cask (Docker, Slack など) も上げる。**ユーザーが指示したときだけ実行する。** 先に `-n` で内容を見せる。
- アップグレードしたくないものは `~/.config/brew-maint/ignore` に 1 行 1 名で書く (`dump` には影響しない)。
- `install-agent <dump|update>` / `uninstall-agent <dump|update>` は launchd の永続設定を変えるので、ユーザーが指示したときだけ実行する。

## `wt` / `brew-maint` / スキル / このファイルを直したいとき

元は `~/dev-maint/`（git 管理）。`~/dev/` の下のものは、そこから `./setup.sh` で配られたコピー。**直す場所は、ファイルごとに決まっている。** 詳細は `~/dev-maint/README.md` の「配布と修正の決まり」。

| 直すもの | 直す場所 | 注意 |
|---|---|---|
| `~/dev/tools/`、`~/dev/CLAUDE.md`（このファイル） | **`~/dev-maint` だけ**（`tools/`、`dev-root/CLAUDE.md`）。直したら `./setup.sh` | `~/dev` 側で直しても、次の `./setup.sh` で消える（`CLAUDE.md` は `.bak-<日時>` に退避される） |
| `~/dev/repos.json`、`~/dev/templates/`、`~/dev/CLAUDE.local.md` | **`~/dev` だけ** | このマシンのもの。`dev-maint` には入らない。`dev-maint` の `*.example` を直しても、既存には反映されない |
| `~/dev/.claude/skills/<名前>/` | 次の 2 つの流れのどちらか | |

**スキルの流れ1: `~/dev` を直す**（作業中に気づいた小さな修正）

1. `~/dev-maint` を最新にする（`git pull`）
2. `./setup.sh` で配る（`~/dev` 側に未取り込みの変更があれば止まる。先に手順 4 を実行する）
3. `~/dev/.claude/skills/` のスキルを直す
4. `./setup.sh --pull-skills` で `~/dev-maint` に取り込む
5. `~/dev-maint` でブランチを切って commit し、PR を作る

**スキルの流れ2: `~/dev-maint` を直す**（スキルの修正が目的のとき。`tools/` や `dev-root/CLAUDE.md` も、この流れ）

1. `~/dev-maint` を最新にする（`git pull`）
2. `./setup.sh --pull-skills` で、`~/dev` 側の変更を取り込む
3. `~/dev-maint` の `skills/` などを直す
4. `./setup.sh` で配って確かめる
5. 修正の単位ごとに commit し、PR を作る

状態は `./setup.sh --skills-status`。commit・push・PR は、ユーザーが指示したときだけ。

@CLAUDE.local.md
