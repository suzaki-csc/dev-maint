# wt — multi-repo × multi-worktree

multi-repo × multi-worktree を VS Code で扱うためのコマンドです。**タスク単位**で worktree をまとめ、タスクごとに 1 つの multi-root workspace を作ります。

インストール（`setup.sh`）と `~/dev/` の構成は、[README](../README.md) を参照してください。このドキュメントは、`wt` の使い方だけを扱います。

## 最短手順

先に、[README の「インストール」](../README.md#インストール)（`./setup.sh` と PATH の設定）を済ませてください。そのうえで、`wt` 向けの推奨の git 設定を入れるため、dev-maint フォルダで `./setup.sh --apply-git-config` を実行します（何度実行しても安全です。[内容](#推奨の-git-設定)）。

```bash
# 1. GitHub に認証する (https + PAT の場合、初回だけ。Password 欄に PAT を貼る)
git ls-remote https://github.com/example-org/shop-app.git

# 2. clone して、タスク用の worktree を作り、VS Code で開く
wt init
wt new login-fix shop-app     # login-fix は好きなタスク名
wt open login-fix
```

- `~/dev/repos.json` には、雛形の内容が入ります。リポジトリや setup コマンドは、あとから [repos.json](#reposjson) を編集して変えます。
- 1 の PAT の作り方や SSO の注意は、後ろの「[git 認証](#git-認証-https--pat)」にあります。
- `repos.json` を読むために **`jq` が必要**です（`brew install jq`）。

## 作業場所の構成

`~/dev/` のうち、`wt` が使う部分です（全体は [README](../README.md#dev-の中身setupsh-が作る) を参照）。

```
~/dev/
├── repos.json                 # 管理する repo の一覧 (wt が読む。jq が必要)
├── repos/                     # 本体の clone (ここでは作業しない。常に最新の main を置く場所)
│   ├── frontend/
│   └── backend/
└── work/                      # タスクごとの作業場所
    └── PROJ-123-login-fix/
        ├── frontend/          # git worktree (branch: PROJ-123-login-fix)
        ├── backend/           # git worktree
        ├── PROJ-123-login-fix.code-workspace
        ├── .wt.env            # WT_PORT_BASE など (タスクごとに別のポート帯)
        └── .envrc             # direnv 用 (`dotenv .wt.env`)
```

設定ファイルも対になっています。**本物は `~/dev/repos.json`** で、`wt` が読むのはこちらだけです。dev-maint フォルダの `repos.json.example` は、その初期値になる雛形です。`setup.sh` が `~/dev/repos.json` を作るときに一度だけコピーし、すでにあれば上書きしません。以後に編集するのは `~/dev/repos.json` だけです。

## 考え方

- **タスク = ディレクトリ = workspace = VS Code のウィンドウ = ブランチ名**です。タスク（例: `PROJ-123-login-fix`）を 1 つ決めると、複数の repo にまたがる作業が 1 か所にまとまります。ブランチ名は、`BRANCH_PREFIX` を設定していればそれが先頭に付き、なければタスク名と同じです。
- **編集・commit・push は、`work/<task>/<repo>/` の worktree の中だけで行います。** `repos/<name>/` は worktree の元になる本体で、作業場所ではありません。ここを `main`（base）のまま clean に保つことで、新しいタスクの分岐元がずれません。`wt repos` で、`dirty` や `off-base` が出ていないかを確認できます。
- **worktree を repo の中（`.worktrees/` など）に作りません。** 検索、ファイルウォッチ、ESLint や TypeScript の探索が、二重に拾ってしまうためです。
- **作成と削除は `wt` で行います。** `git worktree add/remove` を直接使ったり、ディレクトリを `rm -rf` したりしません（`wt rm` が、未コミット・未 push の変更を確認してくれます）。
- **同じブランチを 2 つの worktree でチェックアウトすることはできません**（Git の仕様）。同じ repo を別のタスクで使うときは、タスク名を変えます。

## git 認証 (https + PAT)

`repos.json` の `url` は https でも ssh でもかまいません。https で使う場合は、**`wt init` の前に一度だけ認証**しておきます。`wt` は `git clone` / `git fetch` を呼ぶだけなので、認証は git の標準の仕組みに任せています。

1. **認証情報の保存先を設定する。** `./setup.sh --apply-git-config` で `credential.helper=osxkeychain` が入ります（既に設定があれば触りません）。手動なら次のとおりです。

   ```bash
   git config --global credential.helper osxkeychain
   ```

2. **PAT を作る** (GitHub → Settings → Developer settings → Personal access tokens)。
   - Fine-grained: Resource owner を `example-org` にし、対象 repo を選ぶ。権限は `Contents: Read and write`（push しないなら Read-only）。PR を作るなら `Pull requests` も付ける。
   - Classic: `repo` スコープ。
   - 組織が SSO を要求している場合、classic PAT は「Configure SSO」で組織を Authorize する必要があります。fine-grained PAT は組織側の承認が必要な場合があります。

3. **初回だけターミナルで認証する。** Password 欄に PAT を貼ります（以降はキーチェーンから自動で使われます）。

   ```bash
   git ls-remote https://github.com/example-org/shop-app.git
   # Username: GitHub のユーザー名 / Password: PAT
   ```

注意点:

- PAT を `repos.json` の URL（`https://user:token@...`）や `.env` に書かないでください。`.git/config` やプロセス一覧に残ります。
- `wt` は fetch の出力を抑えています。認証が通っていないと `fetch に失敗` の警告が出て、その後 `origin/<base> がありません` で止まります。この場合は上の手順 3 を確認してください。
- PAT の有効期限が切れた場合は、新しい PAT を作り、古い認証情報を消してからやり直します。

  ```bash
  printf 'protocol=https\nhost=github.com\n\n' | git credential-osxkeychain erase
  ```

- `gh` CLI を使っている場合は、`gh auth login` と `gh auth setup-git` でも https の認証を設定できます。

## 使い方

```bash
wt repos                                     # repos.json の repo と clone 状況を表で一覧 (REPO STATE BRANCH STATUS URL)
wt repos -H | awk '$2 == "not-cloned" {print $1}'   # ヘッダなし。まだ clone していない repo だけ
wt repos pull all                            # repos/ の clone を、git pull --ff-only で最新にする (repo 名を渡せば、その repo だけ)
wt repos prune -n                            # repos.json に載っていない clone (orphan) を表示 (-n を外すと、消す)
wt new PROJ-123-login-fix frontend backend   # worktree 作成 + .env コピー + セットアップコマンド + workspace 生成
wt open PROJ-123-login-fix                   # VS Code で開く
wt claude PROJ-123-login-fix frontend        # frontend の worktree で Claude Code を起動 (同じタスクの他の repo も参照できる)
wt add PROJ-123-login-fix infra              # 途中で repo を追加
wt new PROJ-123-login-fix shop-app   # 同じ project の repo も一緒に作る (repos.json の projects)
wt new --only PROJ-123-login-fix shop-app   # 渡した repo だけ作る
wt ls                                        # 全 worktree を表で一覧 (TASK PORTS REPO BRANCH STATUS)
wt ls -H | awk '$5 != "-"'                   # ヘッダなし。変更が残っている worktree だけ (STATUS: dirty / unpushed / dirty,unpushed)
wt rm PROJ-123-login-fix                     # 変更があれば拒否される。-f で強制、-k でブランチを残す
```

`wt rm` は、何かを消す前にすべての worktree の状態を確認します。未コミット、または未 push の変更が 1 つでもあれば、何も消さずに止まります。ブランチは `git branch -d` で安全に削除し、未マージなら残します。

`.gitignore` されたファイル（`.env`、`.venv`、`node_modules` など）は、この確認の対象外で、worktree と一緒に消えます。worktree の中だけで書き換えた `.env` がある場合は、削除する前に控えを取ってください。

### `wt new` が行うこと

`wt new <task> <repo>...` は、次の順に進みます。事前に、タスク名（英数字と `.` `_` `-` だけ）、`repos.json` への登録、同名のタスクが無いことを確認します。渡した名前（repo 名または project 名）は、手順 1 の前に、worktree を作る repo の一覧に展開されます（[プロジェクト](#プロジェクト関連する-repo-をまとめる)）。

1. タスク用のディレクトリを作り、ポート帯を払い出す（`.wt.env`）
2. repo ごとに、`fetch --prune origin` する（失敗しても警告を出して、手元の状態で続ける）
3. ブランチを決めて、worktree を作る
   - 同名のブランチが手元にあれば、それを使う
   - なければ、`origin` に同名のブランチがあればそれを追跡する
   - どちらもなければ、`origin/<base>` から新しいブランチを作る
4. `copy` に書いたファイルを、本体からコピーする
5. `setup` のコマンドを、上から順に実行する
6. `<task>.code-workspace` を生成する

ある repo が失敗しても、ほかの repo は続けます。最後に「失敗した repo」を表示して、終了コード 1 で終わります。`setup` の失敗は警告だけで、worktree は作成済みのまま残ります。

### `wt repos` の見方

| STATE | 意味 |
|---|---|
| `cloned` | `repos/<name>/` に clone 済み。`wt init` は不要 |
| `not-cloned` | `repos.json` にあるが、まだ clone していない。`wt init` で clone できる（未 clone があれば、最後に stderr で知らせる） |
| `broken` | `repos/<name>/` はあるが、git のリポジトリではない |
| `orphan` | `repos/` にあるが、`repos.json` に載っていない（`repos.json` から消した repo の clone など） |

`STATUS` は、`cloned` のときだけ付きます（なければ `-`）。複数あればカンマ区切りです。

| STATUS | 意味 |
|---|---|
| `dirty` | 未コミットの変更がある（追跡中ファイルの変更、`git add` 済み、gitignore されていない新規ファイル） |
| `unpushed` | どのリモートにもない commit がある |
| `off-base` | clone が base ブランチ以外に切り替わっている |
| `behind:N` | `origin/<base>` に、手元に無い commit が N 件ある（= `pull` が必要） |
| `fetch-failed` | `-f` で `fetch` に失敗した（認証や通信の問題。`behind` は古い情報のまま） |

`repos/` は worktree の元で、普段は触らない場所なので、`dirty` や `off-base` が出ていたら誤って作業していないかを確認してください。

### `pull` が必要かどうか

`behind:N` は、手元に残っている `origin` の情報と比べて数えます。**既定ではネットワークに出ない**ので、最後に `fetch` した時点の情報です（`wt new` や `wt add` は毎回 `fetch` します）。最新の状態で判定したいときは `-f` を付けます。

```bash
wt repos -f                              # 全 repo を fetch してから判定 (数秒かかる。認証が必要)
wt repos pull all                        # 全 repo を git pull --ff-only で更新
wt repos pull shop-app           # この repo だけ更新
```

`wt repos pull` は、`repos/` の各 clone で `git pull --ff-only` を実行して、結果を 1 行ずつ表示します。

| 結果 | 意味 |
|---|---|
| `updated` | 更新した（commit 数を表示） |
| `up-to-date` | 新しい commit が無かった |
| `skipped` | 飛ばした。未 clone、または base 以外のブランチにいる clone（`off-base`。ブランチは動かしません） |
| `failed` | 失敗した（手元に独自の commit があって早送りできない、認証、通信など。git の出力を表示します） |

- `all`（または引数なし）なら `repos.json` の全 repo、repo 名を渡せば、その repo だけです。`all` は他の repo 名と一緒には指定できません。`repos.json` に無い名前は、何もせずに止まります。
- 1 件が失敗しても、残りは続けます。1 件でも失敗したら、終了コードは 1 です。
- `--ff-only` なので、マージ commit は作りません。手元に独自の commit があれば失敗して気づけます。
- 認証プロンプトは出さずに失敗させます（`GIT_TERMINAL_PROMPT=0`）。
- `wt repo pull` のように、`repo` と書いても同じです。
- 既存の worktree（`work/<task>/<repo>/`）は更新しません。タスクのブランチに取り込むときは、worktree の中で `git merge origin/<base>` などを使います。

`-f` は認証プロンプトを出さずに失敗させます（`GIT_TERMINAL_PROMPT=0`）。PAT がキーチェーンに保存されていれば通ります。失敗した repo は `fetch-failed` と表示されるので、古い情報を最新と取り違えることはありません。

### `orphan` の clone を消す

`repos.json` から消した repo の clone は、`repos/` に残ります（`wt repos` で `orphan` と表示）。消すには、`wt repos prune` を使います。

```bash
wt repos prune -n               # 消さずに、対象を表示するだけ
wt repos prune                  # orphan の clone をすべて消す
wt repos prune old-repo         # この orphan だけ消す
```

- 対象は、`repos.json` に載っていないものだけです。載っている repo の名前を渡すと、何もせずに止まります（clone が壊れていても同じです）。
- **中身のチェックはしません。** `repos/` は作業場所ではない（編集や commit をしない）ためです。未 push の commit や、未追跡のファイルがあっても、消えます。
- その clone から作った worktree が `work/` に残っていると、その worktree は壊れます。先に `wt rm` で、タスクを消してください。
- Claude のメモリ（`~/.claude/projects/-Users-...-repos-<repo>`）は、消えません。

## VS Code での使い方

```bash
wt open login-fix        # ~/dev/work/login-fix/login-fix.code-workspace を開く
```

- **開くのは、タスクの `.code-workspace` です。** worktree がすでに multi-root でまとまっています。`~/dev/repos/` の clone や、`~/dev`・`work/` を丸ごと開かないでください（本体を汚す、検索が二重になる）。手動で開くときは、VS Code の「ファイル > ファイルでワークスペースを開く...」から `.code-workspace` を選びます。
- **1 タスク = 1 ウィンドウ**です。別のタスクは別のウィンドウで開きます。同時に開くのは 3〜4 個までが目安です（拡張機能ホストと言語サーバーが、ウィンドウごとに動くため）。
- **ウィンドウを見分けられます。** ウィンドウのタイトルの先頭に `[タスク名]` が付き、タイトルバーの色はタスク名から決まります（8 色）。
- **`wt add` したあとは、開いているウィンドウを閉じて、`wt open` し直します。** workspace が再生成され、追加した repo がフォルダに加わります。
- **テンプレートは `~/dev/templates/workspace.code-workspace.tmpl` です。** 自由に編集できますが、反映されるのは、次に workspace を生成するとき（`wt new` / `wt add`）です。アンダースコア 2 つで囲んだ大文字の語（タスク名・色・フォルダ一覧の置換キーワード）は `wt` が置換します。**コメントの中に書かないでください**（フォルダ一覧が展開されて、JSON が壊れます）。
- **ファイルウォッチから、`node_modules`、`.venv`、`dist`、`.next`、`target`、`.git/objects` を外しています。** worktree ごとに依存が増えるためです。おすすめの拡張（GitLens、Git Graph）も、workspace に書いてあります。

## repos.json

```json
{
  "repos": {
    "shop-app": {
      "url": "https://github.com/example-org/shop-app.git",
      "base": "main",
      "setup": ["cd api && pyenv install -s && poetry install"],
      "copy": ["api/.env"]
    }
  }
}
```

`repos` の下のキー（`shop-app`）が repo 名です。`repos/<名前>/` に clone され、worktree も同じ名前で作られます。英数字と `.` `_` `-` だけが使えます。

| キー | 必須 | 内容 |
|---|---|---|
| `url` | ○ | `wt init` で clone する URL |
| `base` | | 新しいタスクの分岐元。省略すると `origin/HEAD` |
| `setup` | | worktree 作成後に、worktree の中で**上から順に**実行するコマンドの配列。`WT_TASK` と `WT_PORT_BASE` が渡される。途中で失敗したら、その repo の残りは実行しない |
| `copy` | | 本体から worktree へコピーする未追跡ファイル (`.env` など) の配列。repo 直下からの相対パス |

- `setup` の各コマンドは、**worktree の直下から別々のシェルで**実行されます。サブディレクトリで実行したいときは、`"cd agents && poetry install"` のように、同じ文字列の中で `cd` します。`cd` は次の要素には引き継がれません。
- `setup` と `copy` は、1 つだけなら配列にせず文字列でも書けます（`"setup": "uv sync"`）。
- JSON なのでコメントは書けません。末尾のカンマも不可です。
- 書き間違えると、`wt` が `jq` のエラー（行と桁つき）を表示して止まります。確認だけしたいときは `jq . ~/dev/repos.json` を実行してください。
- 旧形式の `repos.conf` は読まれません。`repos.json` に書き写してください。

`copy` と `setup` の注意:

- **`copy` のコピーは、worktree を作るときに一度だけです。** 本体の `.env` をあとで変えても、すでにある worktree には反映されません。新しい値が必要なときは、worktree の `.env` を直接直すか、`wt rm` してから `wt new` し直します。本体にファイルがなければ、警告を出してスキップします（worktree は作られます）。
- **`setup` が追跡対象のファイルを書き換えると、その worktree は作成直後から `dirty` になります。** たとえば `pyenv local 3.13.17` は `.python-version` を書き換えるため、`wt rm` は `-f` なしでは拒否します。コミットする意図がなければ、`PYENV_VERSION=3.13.17 poetry install` のように環境変数で渡すなど、ファイルを書き換えない方法にします。
- **`setup` が使うツールは、先に入れておきます。** 例として、`pyenv install -s` が使う Python のビルドには、Xcode Command Line Tools などが要ります（失敗したときは、後ろの「困ったとき」を参照）。

## プロジェクト（関連する repo をまとめる）

関連する repo（たとえばアプリとインフラ）を、`repos.json` の `projects` にまとめておくと、片方の worktree を作るときに、もう片方も一緒に作られます。`projects` は省略できます。

```json
{
  "projects": {
    "shop": ["shop-app", "shop-infra"]
  },
  "repos": { "...": "repos の中身は、上の「repos.json」と同じ" }
}
```

| 操作 | 結果 |
|---|---|
| `wt new T shop-app` | `shop-app` に加えて、同じ project の `shop-infra` の worktree も `work/T/` にできる（何を足したかをメッセージで知らせる） |
| `wt new T shop` | project 名を渡すと、全メンバーの worktree ができる |
| `wt new T shop-infra` | この repo が複数の project（`shop` と `batch` など）に入っているときは、**この repo だけ**作る。メンバーも作るなら、`wt new T shop` のように project 名を渡す |
| `wt new --only T shop-app` | 渡した repo だけ作る（`-1` でも同じ） |
| `wt add T shop-infra` | あとから足すときも、同じ project の repo も足す。**タスクに作成済みの repo は飛ばす** |
| `wt add T shop` | project の中で、まだ無い repo だけを足す。全部あれば「追加する repo がありません」で止まる |

決まりごとは、次のとおりです。違反があると、`wt` は何もせずに止まり、問題を一覧で表示します（`wt repos` でも確認できます）。

- **repo は、複数の project に入れられます。** ただし、複数の project に入っている repo の名前だけを渡したときは、どの project を足すか決められないので、**その repo だけ**を作ります（`wt` が、入っている project を知らせます）。全メンバーを作りたいときは、project 名を渡します。
- **project 名は、repo 名と同じにできません。** `wt new` には、どちらの名前も渡せるためです。
- **メンバーは、`repos` にある repo だけです。** 英数字と `.` `_` `-` のみで、先頭の `.` は使えません（project 名も同じ）。

どの repo も project に入れなければ、今までどおり、渡した repo だけが作られます。

## Claude Code で使う

Claude Code は、**起動したフォルダ**によって、メモリと会話履歴の置き場所が変わります。複数の repo を同じフォルダから扱うと、メモリが混ざります。そこで、`wt claude` で repo の worktree から起動し、同じタスクの他の repo は `--add-dir` で参照させます。

```bash
wt claude first-task shop-app                # タスクが無ければ作ってから、shop-app の worktree で起動。shop-infra も参照できる
wt claude first-task                                 # repo を省略 (タスクに worktree が 1 つだけのとき)
wt claude first-task shop-app -- --continue  # claude に渡す引数は、-- の後ろに書く
wt claude --only first-task shop-app         # 他の worktree を作らず、足さない
wt claude -n first-task shop-app             # 起動せず、実行するコマンドを表示するだけ
wt claude --desktop first-task shop-app      # ターミナルではなく Claude Desktop で、shop-app の worktree を開く (左のセッション一覧に出る。shop-infra も参照できる)
```

`wt claude` は、次のことをします。

1. **タスクや repo の worktree が無ければ、先に作る。** タスクが無ければ `wt new`、タスクはあるがその repo が無ければ `wt add` と同じです（同じ project の repo も一緒に作ります。`--only` なら単独）。タスクが無いときに repo を省略すると、止まります
2. 指定した repo の worktree に移動して、`claude` を起動する（repo を省略できるのは、worktree が 1 つのときだけ）
3. 同じタスクの他の worktree を、`--add-dir` で足す（`--only` なら足さない）。`--add-dir` は複数のフォルダを取る形式なので、引数の最後に付ける
4. `WT_TASK` と `WT_PORT_BASE`（`.wt.env` の値）を環境変数で渡す
5. `CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1` を付けて、足したフォルダの `CLAUDE.md` も読ませる（`=0` を付けて実行すれば、読ませない）

### Claude Desktop で開く（`--desktop`）

`wt claude --desktop first-task shop-app` は、shop-app の worktree で Claude Desktop の Code タブを開きます。Desktop のセッションとして、左側の一覧に出ます。ターミナルの `wt claude` と同じく、タスクや worktree が無いときは、先に作ります。repo を省略できるのは、worktree が 1 つのときだけです。

`claude --desktop` は、フォルダの追加（`--add-dir`）やプロンプトを渡せません。そこで、同じタスクの他の worktree は、起動する worktree の `.claude/settings.local.json` に書いて足します。

```json
{
  "permissions": { "additionalDirectories": [".../work/first-task/shop-infra"] },
  "env": {
    "WT_TASK": "first-task",
    "WT_PORT_BASE": "4000",
    "CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD": "1"
  }
}
```

- **メモリは、起動した repo のものです**（worktree は、元の repo と共有）。足した worktree のメモリは、読まれません。実機で確認しました。
- 既にある設定は残します。追加フォルダは、足し込みで、重複しません。JSON として読めないときは、上書きせずに止まります。
- 個人用の設定なので、git に載せません。repo の `.gitignore` が `.claude/settings.local.json` を無視していなければ、そのリポジトリの `info/exclude` に足します。
- `--only` なら、他の worktree は足しません。`-n` なら、書き込みも起動もせず、内容を表示するだけです。
- 書き込みに `jq` を使うので、`--desktop` には `jq` が必要です。
- **Desktop の「Worktree」ボタンは、既定でオフです。** オフのままなら、選んだフォルダ（`wt` の worktree）でそのまま作業します。オンにすると、アプリが別の worktree を作るので、`wt` の worktree と二重になります。
- CLI v2.1.285 以降と、macOS が必要です。

### 起動場所と、メモリ・履歴の置き場所

| 起動場所 | メモリ | 会話履歴 |
|---|---|---|
| worktree（`work/<task>/<repo>/`） | **元の repo のもの**（`repos/<repo>` と共有。タスクをまたいで残る） | worktree のパスごと |
| 足したフォルダ（`--add-dir`） | **読まれない**（`CLAUDE.md` は読まれる） | — |
| `~/dev` や `work/<task>/`（git の外） | そのフォルダ用に溜まる（**全 repo が混ざる**）。`--desktop` では使いません | そのパス |

- メモリは、git リポジトリ単位です。worktree は、元の clone と同じメモリを共有します（公式ドキュメントの記述と、実機の状態が一致しています）。`wt rm` で worktree を消しても、メモリは元の repo に残ります。
- そのため、**関連 repo についての覚え書きは、メモリではなく、その repo の `CLAUDE.md` に書く**運用が向いています。足したフォルダのメモリは読まれないためです。
- 初めて入る worktree では、Claude が「このフォルダを信頼するか」の確認を出すことがあります（実機で確認しました）。ドキュメントには、worktree の信頼は元の clone のルートに紐づくとありますが、実際には新しい worktree で確認が出ました。出たら、自分の repo であることを確認して、進めてください。
- VS Code の拡張から Claude を使うとき、multi-root の workspace でどのフォルダが起動場所になるかは、ドキュメントに書かれていません。ターミナルから `wt claude` で起動するのが確実です。拡張から使う場合は、Claude に `pwd` を実行させて、起動場所を確認してください。

## 設定 (環境変数 または `~/.config/wt/config`)

| 変数 | 既定 | 内容 |
|---|---|---|
| `DEV_ROOT` | `~/dev` | 置き場所 |
| `BRANCH_PREFIX` | 空 | ブランチ名の接頭辞 (例: `k.suzaki/`)。ディレクトリ名には付かない |
| `PORT_START` / `PORT_STEP` | `4000` / `10` | タスクごとのポート帯 (1 つ目のタスクが 4000–4009、2 つ目が 4010–4019) |

## 推奨の git 設定

`./setup.sh --apply-git-config` を付けて実行すると、次の設定を `~/.gitconfig`（グローバル）に書きます。付けなければ、何も変更しません。

| 設定 | 効果 |
|---|---|
| `worktree.useRelativePaths true` | worktree をフォルダごと移動しても壊れにくくなる（Git 2.48 以降。古い Git では無視される） |
| `fetch.prune true` | リモートで消えたブランチの追跡を、`fetch` のたびに自動で消す |
| `rerere.enabled true` | 同じコンフリクトの解決を、worktree をまたいで再利用する |
| `credential.helper osxkeychain` | https の認証情報（PAT）をキーチェーンに保存する。**すでに設定があれば変更しない** |

## ポートと環境変数

タスクごとに `.wt.env` へ `WT_PORT_BASE` を払い出します。各 repo のポートは `WT_PORT_BASE + N` のように決めておくと、worktree を並行して起動しても衝突しません。

- Docker Compose は `COMPOSE_PROJECT_NAME`（`.wt.env` に入っている）でコンテナ名やボリュームが分かれます。
- direnv を使う場合は、タスクのディレクトリで一度だけ `direnv allow` を実行します。

## Mac での置き場所の注意

- **`~/dev` は、iCloud Drive や Dropbox の同期対象にしないでください。** `~/Documents` や `~/Desktop` の配下に置かないのが確実です。`node_modules` や `.git` のファイルが大量にあるため、同期が重くなったり、競合したりします。
- **Spotlight から外します。** システム設定 > Spotlight > 検索プライバシー に、`~/dev` を追加します。
- **Time Machine から、`node_modules` や `.venv` を除外します。** `tmutil addexclusion <パス>` で追加できます。
- **worktree ごとに、依存（`node_modules`、`.venv`）が増えます。** pnpm や uv のように、キャッシュを共有するツールを使うと、ディスクとインストールの時間を減らせます。

## 困ったとき

- **worktree を Finder などで移動・削除して壊れた**: `git -C ~/dev/repos/<repo> worktree repair` / `git worktree prune`
- **同じブランチを 2 つの worktree でチェックアウトできない**: Git の仕様です。別のタスク名にするか、片方を `wt rm` してください。
- **`setup` が `pyenv: version '3.12.2' is not installed`（exit 127）で失敗する**: repo の `.python-version` が指す Python が入っていません（`wt` の問題ではありません）。`pyenv install 3.12.2` のようにそのバージョンを入れてください（`.python-version` のあるディレクトリで `pyenv install -s` を実行すると、そのファイルのバージョンを、入っていなければ入れます。入っていれば何もしません）。worktree は作成済みなので、入れたあとは worktree の中で `setup` のコマンドを手動で実行すれば足ります。
- **`pyenv install` が `Modules/_tkinter.c` の `Tcl_Size` エラーで BUILD FAILED になる**: Homebrew の `tcl-tk` が 9 系で、Python 3.12 以前は Tcl 9 に対応していません。`brew install tcl-tk@8` を実行してから、もう一度 `pyenv install -s` を実行してください。`python-build` は `tcl-tk@8` があればそちらを優先します。
- **`code` コマンドがない**: VS Code で `Cmd+Shift+P` → `Shell Command: Install 'code' command in PATH`
