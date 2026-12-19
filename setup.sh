#!/usr/bin/env bash
# 開発ディレクトリの雛形を作る。何度実行しても安全 (既存の repos.json / templates / CLAUDE.local.md は上書きしない)。
#
#   ./setup.sh                      ~/dev に作る
#   DEV_ROOT=~/work ./setup.sh      別の場所に作る
#   ./setup.sh --apply-git-config   上に加えて、推奨の git グローバル設定を適用する
#   ./setup.sh --skills-status      スキルの状態 (配布済みと同じか、どちらに変更があるか) を表示して終わる
#   ./setup.sh --pull-skills        ~/dev 側で直したスキルを、dev-maint に取り込んで終わる
#   ./setup.sh --force-skills       dev-maint の内容で、~/dev 側のスキルを上書きする (~/dev 側は、先に退避する)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_ROOT="${DEV_ROOT:-$HOME/dev}"
apply_git=0 skills_mode=deploy
for a in "$@"; do
  case "$a" in
    --apply-git-config) apply_git=1 ;;
    --skills-status)    skills_mode=status ;;
    --pull-skills)      skills_mode=pull ;;
    --force-skills)     skills_mode=force ;;
    *) echo "usage: ./setup.sh [--apply-git-config] [--skills-status | --pull-skills | --force-skills]" >&2; exit 1 ;;
  esac
done

# ---------- スキル (dev-maint/skills/<name>/ → $DEV_ROOT/.claude/skills/<name>/) ----------
# コピーで配る。スキルは使いながら ~/dev 側で直すので、~/dev 側に dev-maint へ取り込んでいない変更があれば、上書きしない。
# 最後に配った内容の控えを $SKILLS_STATE/<name> に置き、それと比べて、どちらが変わったかを判定する。
SKILLS_SRC="$HERE/skills"
SKILLS_DST="$DEV_ROOT/.claude/skills"
SKILLS_STATE="$DEV_ROOT/.claude/.dev-maint-skills"

tree_sig() { # <dir>: ファイルごとのハッシュの一覧 (.DS_Store と .claude/ は除く)
  ( cd "$1" && find . -type f ! -name .DS_Store ! -path '*/.claude/*' | LC_ALL=C sort | while IFS= read -r f; do
      printf '%s  %s\n' "$(shasum -a 256 < "$f" | cut -d' ' -f1)" "$f"
    done )
}
copy_tree() { # <元> <先>: 先を元と同じ内容にする (消えたファイルも消す)
  mkdir -p "$2"
  # --checksum: サイズと更新時刻が同じでも、内容が違えばコピーする (既定の簡易判定だと、同じサイズの変更を飛ばす)
  rsync -ac --delete --exclude=.DS_Store --exclude=.claude "$1/" "$2/"
}
remember() { mkdir -p "$SKILLS_STATE"; printf '%s\n' "$2" > "$SKILLS_STATE/$1"; }

# 各スキルの状態: same / new (未配布) / src-changed (dev-maint 側だけ) / dst-changed (~/dev 側だけ) / conflict (両方) / unknown (控えが無く、違う)
skill_state() { # <name>
  local name="$1" s d m=""
  [ -d "$SKILLS_DST/$name" ] || { echo new; return; }
  s=$(tree_sig "$SKILLS_SRC/$name"); d=$(tree_sig "$SKILLS_DST/$name")
  [ "$s" != "$d" ] || { echo same; return; }
  if [ -f "$SKILLS_STATE/$name" ]; then m=$(cat "$SKILLS_STATE/$name"); fi
  if [ -z "$m" ]; then echo unknown
  elif [ "$d" = "$m" ]; then echo src-changed
  elif [ "$s" = "$m" ]; then echo dst-changed
  else echo conflict
  fi
}

skills_rc=0
if [ -d "$SKILLS_SRC" ]; then
  case "$skills_mode" in
    status)
      for src in "$SKILLS_SRC"/*/; do
        [ -d "$src" ] || continue
        name=$(basename "$src")
        printf '%-24s %s\n' "$name" "$(skill_state "$name")"
      done
      exit 0 ;;
    pull)
      for src in "$SKILLS_SRC"/*/; do
        [ -d "$src" ] || continue
        name=$(basename "$src"); src="${src%/}"; dst="$SKILLS_DST/$name"
        case "$(skill_state "$name")" in
          same)        remember "$name" "$(tree_sig "$src")"; echo "same     : $name" ;;
          dst-changed) copy_tree "$dst" "$src"; remember "$name" "$(tree_sig "$src")"; echo "pulled   : $name  ($dst -> $src)" ;;
          src-changed) echo "skipped  : $name  (~/dev 側に変更はありません。dev-maint 側が新しいので、./setup.sh で配ります)" ;;
          *)           echo "conflict : $name  (両方に変更がある、または前回の配布の記録がありません。差分: diff -ru $src $dst)"; skills_rc=1 ;;
        esac
      done
      exit "$skills_rc" ;;
  esac
fi

mkdir -p "$DEV_ROOT/repos" "$DEV_ROOT/work" "$DEV_ROOT/tools" "$DEV_ROOT/templates"

# tools/ の下は全部コマンド (wt, brew-maint, ...)。毎回上書きする
for f in "$HERE"/tools/*; do
  install -m 0755 "$f" "$DEV_ROOT/tools/$(basename "$f")"
  echo "installed: $DEV_ROOT/tools/$(basename "$f")"
done

# スキル。~/dev 側に dev-maint へ取り込んでいない変更があるときは、上書きしない (--pull-skills で取り込む)
if [ -d "$SKILLS_SRC" ]; then
  mkdir -p "$SKILLS_DST"
  for src in "$SKILLS_SRC"/*/; do
    [ -d "$src" ] || continue
    name=$(basename "$src"); src="${src%/}"; dst="$SKILLS_DST/$name"
    state=$(skill_state "$name")
    if [ "$skills_mode" = force ] && [ "$state" != same ] && [ "$state" != new ]; then
      backup="$DEV_ROOT/.claude/skills-backup/$name-$(date +%Y%m%d%H%M%S)"
      copy_tree "$dst" "$backup"; echo "backup   : $backup"
      state=src-changed
    fi
    case "$state" in
      new)         copy_tree "$src" "$dst"; remember "$name" "$(tree_sig "$src")"; echo "installed: $dst" ;;
      same)        remember "$name" "$(tree_sig "$src")"; echo "kept     : $dst" ;;
      src-changed) copy_tree "$src" "$dst"; remember "$name" "$(tree_sig "$src")"; echo "updated  : $dst" ;;
      *)           echo "skipped  : $dst  ($state。~/dev 側に、dev-maint へ取り込んでいない変更があります)"
                   echo "           差分: diff -ru $src $dst"
                   echo "           ~/dev 側を取り込む: ./setup.sh --pull-skills / dev-maint の内容で上書き: ./setup.sh --force-skills"
                   skills_rc=1 ;;
    esac
  done
fi

# テンプレートは利用者が編集する前提なので、既にあれば上書きしない
for f in "$HERE"/templates/*; do
  dest="$DEV_ROOT/templates/$(basename "$f")"
  if [ -e "$dest" ]; then echo "kept     : $dest"; else cp "$f" "$dest"; echo "created  : $dest"; fi
done

if [ -e "$DEV_ROOT/repos.json" ]; then
  echo "kept     : $DEV_ROOT/repos.json"
else
  cp "$HERE/repos.json.example" "$DEV_ROOT/repos.json"
  echo "created  : $DEV_ROOT/repos.json  <- 自分のリポジトリに書き換える"
fi
if [ -f "$DEV_ROOT/repos.conf" ]; then
  echo "注意     : 旧形式の $DEV_ROOT/repos.conf は読まれません。repos.json に書き写してください"
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "注意     : jq が見つかりません。wt の実行に必要です: brew install jq"
fi

# Claude Code 向けのルール。CLAUDE.md は雛形から毎回作り直す (直接編集しない)。このマシン固有の規則は CLAUDE.local.md に書く
# (CLAUDE.md の末尾の @CLAUDE.local.md で読み込まれる。無ければ作るだけで、上書きしない)
# 前回配った内容 (のハッシュ) を控えておき、~/dev 側がそれとも雛形とも違えば、~/dev 側で直されたものとして退避してから上書きする
md_state="$DEV_ROOT/.claude/.dev-maint-managed/CLAUDE.md"
if [ -e "$DEV_ROOT/CLAUDE.md" ]; then
  cur=$(shasum -a 256 < "$DEV_ROOT/CLAUDE.md" | cut -d' ' -f1)
  tmpl=$(shasum -a 256 < "$HERE/dev-root/CLAUDE.md" | cut -d' ' -f1)
  last=""; if [ -f "$md_state" ]; then last=$(cat "$md_state"); fi
  if [ "$cur" != "$tmpl" ] && [ "$cur" != "$last" ]; then
    bak="$DEV_ROOT/CLAUDE.md.bak-$(date +%Y%m%d%H%M%S)"
    cp "$DEV_ROOT/CLAUDE.md" "$bak"
    echo "backup   : $bak  (~/dev 側で直された CLAUDE.md。直したい内容は dev-maint の dev-root/CLAUDE.md か、CLAUDE.local.md へ)"
  fi
fi
cp "$HERE/dev-root/CLAUDE.md" "$DEV_ROOT/CLAUDE.md"
mkdir -p "$(dirname "$md_state")"
shasum -a 256 < "$HERE/dev-root/CLAUDE.md" | cut -d' ' -f1 > "$md_state"
echo "installed: $DEV_ROOT/CLAUDE.md"
if [ -e "$DEV_ROOT/CLAUDE.local.md" ]; then
  echo "kept     : $DEV_ROOT/CLAUDE.local.md"
else
  cp "$HERE/dev-root/CLAUDE.local.md.example" "$DEV_ROOT/CLAUDE.local.md"
  echo "created  : $DEV_ROOT/CLAUDE.local.md  <- このマシン固有の規則を書く"
fi

git_settings=(
  "worktree.useRelativePaths true"   # worktree ごと移動しても壊れにくい (Git 2.48+、古い git では無視される)
  "fetch.prune true"
  "rerere.enabled true"              # worktree 間で同じコンフリクト解決を再利用
)
if [ "$apply_git" -eq 1 ]; then
  for s in "${git_settings[@]}"; do
    # shellcheck disable=SC2086
    git config --global $s
    echo "git config --global $s"
  done
  # https + PAT の認証情報を macOS キーチェーンに保存するヘルパー。既に設定があれば触らない
  if [ -n "$(git config --global --get-all credential.helper || true)" ]; then
    echo "kept     : credential.helper (設定済み)"
  elif [ -x "$(git --exec-path)/git-credential-osxkeychain" ]; then
    git config --global credential.helper osxkeychain
    echo "git config --global credential.helper osxkeychain"
  else
    echo "skipped  : git-credential-osxkeychain が見つかりません (xcode-select --install で Command Line Tools を入れる)"
  fi
fi

cat <<EOF

--- 次にやること ---
1. PATH を通す (~/.zshrc):
     export PATH="$DEV_ROOT/tools:\$PATH"
EOF
if [ "$DEV_ROOT" != "$HOME/dev" ]; then
  echo "     export DEV_ROOT=\"$DEV_ROOT\""
fi
if [ "$apply_git" -eq 0 ]; then
  cat <<'EOF'
2. 推奨の git 設定を適用する: ./setup.sh --apply-git-config
     (worktree.useRelativePaths / fetch.prune / rerere.enabled / credential.helper=osxkeychain)
EOF
fi
cat <<EOF
3. https + PAT の場合は、clone の前に一度だけ認証しておく (詳しくは docs/wt.md の「git 認証」):
     git ls-remote <repos.json に書いた https URL>
     Username: GitHub のユーザー名 / Password: PAT
4. $DEV_ROOT/repos.json を編集し、wt init で clone する
EOF
cat <<EOF

--- macOS の注意 ---
- $DEV_ROOT は iCloud Drive / Dropbox の同期対象にしない (~/Documents や ~/Desktop の配下に置かない)
- システム設定 > Spotlight > 検索プライバシー に $DEV_ROOT を追加する
- Time Machine から node_modules などを除外する: tmutil addexclusion <path>
EOF

exit "$skills_rc"
