# brew-maint — Homebrew を Brewfile で保守する

Homebrew のパッケージを、`~/.Brewfile` を軸に保守するコマンドです。インストール（`setup.sh`）は [README](../README.md) を参照してください。

## できること

操作は**向きが逆の 2 つ**で、サブコマンドで分かれています。

| コマンド | 向き | やること |
|---|---|---|
| `brew-maint dump` | Mac → Brewfile | いま入っているパッケージで `~/.Brewfile` を作り直す（`brew bundle dump`）。差分があるときだけ、バックアップを取って差し替える |
| `brew-maint update` | Brewfile → Mac | `brew update`、Brewfile にあって未インストールのものの導入、アップグレードを行う（`brew bundle` 相当）。除外リストのものは上げない |

どちらも、定期的に自動実行できます（[自動実行](#自動実行-launchd)）。

## 使い方

```bash
brew-maint dump --dry-run               # 差分を見るだけ (何も書き換えない)。初回はまずこれ
brew-maint dump                         # Brewfile を更新
brew-maint update --dry-run             # 何が入り、何が上がるかを見るだけ
brew-maint update                       # アップデート実行
brew-maint install-agent dump           # 毎日 13:00 に dump を自動実行 (launchd に登録)
brew-maint install-agent update         # 毎週月曜 13:30 に update を自動実行 (使うかは任意)
brew-maint install-agent dump -n        # 登録せず、登録される plist を表示するだけ
brew-maint uninstall-agent <dump|update>    # 登録解除
brew-maint                              # 引数なしはヘルプを出すだけ (何もしない)
```

何が起きるかを確認したいときは、`-n`（`--dry-run`）を付けます。`dump` / `update` / `install-agent` のどれでも、何も書き換えずに内容だけ表示します。

## `dump`: Mac の状態を Brewfile に反映する

手動で `brew install` / `brew uninstall` した結果を、Brewfile に反映します。

- **差分があるときだけ書き換えます。** 書き換える前の Brewfile は、`~/.local/state/brew-maint/backups/` に最大 10 世代残ります。差分がなければ、何も書かず、バックアップも作りません。
- **初回は差分が大きく見えます。** `brew bundle dump` が名前順に並べ替え、説明コメントを付けるためです（重複行も消えます）。パッケージが消えていないかは、`-` の行が別の位置の `+` で再登場しているかで見分けられます。
- **npm のグローバルパッケージ（`corepack` など）は載せません**（`brew bundle dump --no-npm`）。nodenv などの Node バージョンごとに入るもので、Homebrew の管理外だからです。載せたい場合は、`DUMP_OPTIONS` を空にしてください（[設定](#設定)）。
- **除外リスト（`ignore`）は `dump` には効きません。** 入っているものは全部 Brewfile に載せます。

## `update`: Brewfile を元に最新にする

次の 3 段階を、この順に行います。

1. `brew update`（パッケージ情報の取得）
2. Brewfile にあって未インストールのものの導入（`brew bundle install --no-upgrade`。すでに入っているものは触りません）
3. `brew outdated` から除外リストを引いたものの、アップグレード（`brew upgrade <名前>...`）

注意点:

- **`brew-maint update` は、`brew` 自身の `brew update` とは別物です。** `brew update` は情報の取得だけですが、`brew-maint update` は導入とアップグレードまでまとめて行います。
- **手動で `brew uninstall` したものは、Brewfile どおりに入れ直されます**（2 の導入）。先に `brew-maint dump` を実行してから `update` するのが安全です。`dump` 直後なら、導入は何も起きません。
- **何かが起きるのは、新しいバージョンが出ているときです。** `dump` が記録するのは「何が入っているか」で、バージョンではありません。新しいバージョンがあれば 3 で上がり、依存が増える場合は、その依存も入ります。
- **手動で実行すると、`brew upgrade` が実行前に確認します**（y/N）。brew 7 の標準動作（ask モード）で、何が上がるか（サイズと、新しく入る依存）が表示されます。brew のドキュメントでは、TTY がない自動実行（launchd）では、この確認は省かれます。
- `update --dry-run` は、アップグレード予定を `brew update` 前の情報で表示します。最新とは限りません。新しく入る依存は、確認画面で分かります。
- cask のうち自動更新するもの（`auto_updates`）は、Homebrew の標準どおり `brew outdated` に出ないので上がりません。
- Brewfile の `vscode` の項目は、`update` の対象外です（アップグレードされるのは formula と cask です）。

### アップグレードしたくないパッケージ

`~/.config/brew-maint/ignore` に、1 行 1 名で書きます（`#` 以降はコメント）。Brewfile に載っていても上げません。

```
docker-desktop   # 勝手に上がると困る
node@20
```

除外されるのはアップグレードだけです。未インストールなら、2 の導入では入ります。

## 自動実行 (launchd)

`install-agent` は、launchd のエージェントを登録します。**対象（`dump` か `update`）を必須にしている**のは、何が自動実行されるかを、コマンドを読むだけで分かるようにするためです。

| 対象 | 既定の時刻 | 設定 |
|---|---|---|
| `dump` | 毎日 13:00 | `DUMP_SCHEDULE` |
| `update` | 毎週月曜 13:30 | `UPDATE_SCHEDULE` |

- 時刻は `13:00`（毎日）か、`Mon 13:30` のように曜日（`Sun` `Mon` `Tue` `Wed` `Thu` `Fri` `Sat`）を付けた形（毎週）で書きます。plist に書き込まれるので、変えたら `install-agent` をやり直してください。
- 既定では `update` は `dump` の 30 分後なので、両方登録しても、先に Brewfile が更新されます。`dump` だけ登録して、`update` は手動、という使い方もできます。
- `setup.sh` で配置した `~/dev/tools/brew-maint` を、PATH 経由で（`brew-maint install-agent dump`）実行して登録してください。dev-maint フォルダ内のファイルを直接実行すると、そのパスが登録され、フォルダを動かすと壊れます（警告が出ます）。
- スリープ中に時刻を過ぎても、復帰後に 1 回実行されます。Mac を使っている間だけ動き、ログアウト中は動きません。
- 登録の確認と、すぐに 1 回動かす方法:

  ```bash
  launchctl print gui/$(id -u)/local.brew-maint.dump        # 登録の状態
  launchctl kickstart gui/$(id -u)/local.brew-maint.dump    # 今すぐ 1 回実行
  cat ~/.local/state/brew-maint/dump.log                    # 結果
  ```

## 設定

環境変数か `~/.config/brew-maint/config`（`wt` の `~/.config/wt/config` と同じ書き方）で変えられます。

| 変数 | 既定 | 内容 |
|---|---|---|
| `BREWFILE` | `~/.Brewfile` | 対象の Brewfile |
| `IGNORE_FILE` | `~/.config/brew-maint/ignore` | `update` で除外するパッケージ名の一覧 |
| `KEEP` | `10` | `dump` が残すバックアップの世代数 |
| `DUMP_OPTIONS` | `--no-npm` | `dump` が `brew bundle dump` に渡すオプション（空白区切りで複数可）。空にすると npm も載る。例: `"--no-npm --no-vscode"`（`brew bundle dump --help` で一覧が見られる） |
| `DUMP_SCHEDULE` | `13:00` | `install-agent dump` の実行時刻 |
| `UPDATE_SCHEDULE` | `Mon 13:30` | `install-agent update` の実行時刻 |
| `DEV_ROOT` | `~/dev` | `install-agent` が登録するコマンドの場所 (`$DEV_ROOT/tools/brew-maint`) |

## ファイルの場所

| 場所 | 内容 |
|---|---|
| `~/.Brewfile` | `dump` が更新し、`update` が読む Brewfile |
| `~/.config/brew-maint/config` | 設定（任意） |
| `~/.config/brew-maint/ignore` | `update` で上げないパッケージ（任意） |
| `~/.local/state/brew-maint/backups/` | `dump` が書き換える前の Brewfile（最大 10 世代） |
| `~/.local/state/brew-maint/<dump\|update>.log` | 自動実行のログ |
| `~/Library/LaunchAgents/local.brew-maint.<dump\|update>.plist` | `install-agent` が作る plist |
