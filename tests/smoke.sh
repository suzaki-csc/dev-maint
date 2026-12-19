#!/usr/bin/env bash
# wt の動作確認。一時ディレクトリ内で完結し、~/dev や ~/.config には触れない。
#   /bin/bash tests/smoke.sh   (macOS 標準の bash 3.2 でも確認できる)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/wt-smoke.XXXXXX")"
export DEV_ROOT="$T/dev" WT_CONFIG="$T/none" BRANCH_PREFIX="u/"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

pass() { echo "ok   - $1"; }
fail() { echo "FAIL - $1" >&2; exit 1; }
expect() { # <説明> <コマンド...>
  local msg="$1"; shift
  if "$@" >/dev/null 2>&1; then pass "$msg"; else fail "$msg"; fi
}
expect_not() {
  local msg="$1"; shift
  if "$@" >/dev/null 2>&1; then fail "$msg"; else pass "$msg"; fi
}

# 各 repo の origin 役 (bare) を用意
for r in frontend backend tool; do
  git init -q --bare -b main "$T/origin/$r.git"
  git clone -q "$T/origin/$r.git" "$T/seed-$r" 2>/dev/null
  git -C "$T/seed-$r" checkout -q -b main
  echo "# $r" > "$T/seed-$r/README.md"
  echo ".env.local" > "$T/seed-$r/.gitignore"
  git -C "$T/seed-$r" add -A
  git -C "$T/seed-$r" commit -q -m init
  git -C "$T/seed-$r" push -q origin main
done

"$HERE/setup.sh" >/dev/null
expect "setup.sh installs repos.json from the example" test -f "$DEV_ROOT/repos.json"
# frontend: setup/copy を配列で、backend: 文字列 1 つで、tool: 途中で失敗する setup
cat > "$DEV_ROOT/repos.json" <<EOF
{
  "repos": {
    "frontend": {
      "url": "$T/origin/frontend.git",
      "base": "main",
      "setup": ["echo port=\$WT_PORT_BASE >> .env.local", "echo second >> .env.local"],
      "copy": [".env.local", "missing.env"]
    },
    "backend": {
      "url": "$T/origin/backend.git",
      "setup": "echo str-form >> .env.local"
    },
    "tool": {
      "url": "$T/origin/tool.git",
      "setup": ["false", "touch should-not-exist"]
    }
  }
}
EOF
WT="$DEV_ROOT/tools/wt"

"$WT" init </dev/null >/dev/null 2>&1
expect "init clones all repos" test -d "$DEV_ROOT/repos/tool/.git"
expect "init clones repo without base" test -d "$DEV_ROOT/repos/backend/.git"
echo "SECRET=1" > "$DEV_ROOT/repos/frontend/.env.local"

# wt repos: repos.json の repo と clone 状況の一覧
match() { # <説明> <出力> <正規表現>
  if printf '%s\n' "$2" | grep -Eq "$3"; then pass "$1"; else fail "$1"; fi
}
match "help lists the repos command" "$("$WT" help)" '^ +wt repos'
match "repos: header" "$("$WT" repos 2>/dev/null)" '^REPO +STATE +BRANCH +STATUS +URL'
match "repos: cloned repo on its base branch has no flags" "$("$WT" repos 2>/dev/null)" '^frontend +cloned +main +- '
expect "repos -H: no header" bash -c "! '$WT' repos -H | grep -q '^REPO'"
expect "repos -H: every row has 5 fields (awk-friendly)" bash -c "'$WT' repos -H | awk 'NF != 5 { bad = 1 } END { exit bad }'"
expect_not "repos: unknown option refused" "$WT" repos --nope

git -C "$DEV_ROOT/repos/tool" checkout -q -b scratch
match "repos: off-base when the base clone sits on another branch" "$("$WT" repos 2>/dev/null)" '^tool +cloned +scratch +off-base '
git -C "$DEV_ROOT/repos/tool" checkout -q main
echo dirty >> "$DEV_ROOT/repos/tool/README.md"
match "repos: dirty base clone is flagged" "$("$WT" repos 2>/dev/null)" '^tool +cloned +main +dirty '
git -C "$DEV_ROOT/repos/tool" checkout -q -- README.md

# behind / -f: origin に新しい commit があるとき (pull が必要かどうか)
git -C "$T/seed-tool" commit -q --allow-empty -m next
git -C "$T/seed-tool" push -q origin main
match "repos: no behind before fetch (it uses the last fetched state)" "$("$WT" repos 2>/dev/null)" '^tool +cloned +main +- '
expect "repos: no hint lines when everything is cloned (behind or not)" bash -c "[ -z \"\$('$WT' repos 2>&1 >/dev/null)\" ]"
match "repos -f: fetches first and shows behind:1" "$("$WT" repos -f 2>/dev/null)" '^tool +cloned +main +behind:1 '
match "repos: behind stays visible without -f once fetched" "$("$WT" repos 2>/dev/null)" '^tool +cloned +main +behind:1 '
match "repos pull <repo>: updates a repo that is behind" "$("$WT" repos pull tool 2>&1)" '^tool +updated +1 commits'
match "repos: behind is cleared after pull" "$("$WT" repos 2>/dev/null)" '^tool +cloned +main +- '
match "repos pull <repo>: up-to-date when nothing is new" "$("$WT" repos pull tool 2>&1)" '^tool +up-to-date'
expect_not "repos pull: an unknown repo is refused" "$WT" repos pull nosuch
git -C "$DEV_ROOT/repos/backend" remote set-url origin "$T/nonexistent.git"
match "repos -f: a failed fetch is flagged, not hidden" "$("$WT" repos -f 2>/dev/null)" '^backend +cloned +main +fetch-failed '
git -C "$DEV_ROOT/repos/backend" remote set-url origin "$T/origin/backend.git"

# wt repos pull: 引数なしなら全 repo。base 以外にいる clone は飛ばし、失敗は終了コードに出す
git -C "$T/seed-tool" commit -q --allow-empty -m next2
git -C "$T/seed-tool" push -q origin main
git -C "$DEV_ROOT/repos/frontend" checkout -q -b scratch2
pull_all="$("$WT" repos pull 2>&1)"
match "repos pull: updates the repo that is behind" "$pull_all" '^tool +updated +1 commits'
match "repos pull: leaves a clone on another branch alone" "$pull_all" '^frontend +skipped .*scratch2'
match "repos pull: a repo that is current is up-to-date" "$pull_all" '^backend +up-to-date'
expect "repos pull: ...and the skipped clone stays on its branch" test "$(git -C "$DEV_ROOT/repos/frontend" rev-parse --abbrev-ref HEAD)" = scratch2
git -C "$DEV_ROOT/repos/frontend" checkout -q main
git -C "$DEV_ROOT/repos/backend" remote set-url origin "$T/nonexistent.git"
fail_out="$("$WT" repos pull backend tool 2>&1 || true)"
match "repos pull: a failed pull is reported" "$fail_out" '^backend +failed '
match "repos pull: ...and the other repos still run" "$fail_out" '^tool +up-to-date'
expect_not "repos pull: ...and the exit status is non-zero" "$WT" repos pull backend
git -C "$DEV_ROOT/repos/backend" remote set-url origin "$T/origin/backend.git"
match "repos pull all: every repo is the target" "$("$WT" repos pull all 2>&1)" '^backend +up-to-date'
match "repos pull all: ...including the others" "$("$WT" repos pull all 2>&1)" '^tool +up-to-date'
expect_not "repos pull all: cannot be mixed with repo names" "$WT" repos pull all tool
expect "repo is an alias of repos" bash -c "'$WT' repo pull tool >/dev/null 2>&1"

# not-cloned / broken / orphan は別の DEV_ROOT で再現する
D2="$T/dev2"
mkdir -p "$D2/repos/stray" "$D2/repos/broken"
git -C "$D2/repos/stray" init -q
cat > "$D2/repos.json" <<EOF
{ "repos": { "nc": { "url": "https://example.com/nc.git" }, "broken": { "url": "x" } } }
EOF
repos2="$(DEV_ROOT="$D2" GIT_CEILING_DIRECTORIES="$T" "$WT" repos 2>/dev/null)"
match "repos: not-cloned" "$repos2" '^nc +not-cloned +- +- +https://example.com/nc.git'
match "repos: a directory that is not a git repo is broken" "$repos2" '^broken +broken +- +- '
match "repos: a directory missing from repos.json is orphan" "$repos2" '^stray +orphan +- +- +-'
expect "repos: hints start after a blank line, apart from the table (stderr)" bash -c "DEV_ROOT='$D2' GIT_CEILING_DIRECTORIES='$T' '$WT' repos 2>&1 >/dev/null | head -n 1 | grep -q '^\$'"
expect "repos: no blank line when there is nothing to hint (-H, all cloned)" bash -c "[ -z \"\$('$WT' repos -H 2>&1 >/dev/null)\" ]"
expect "repos: hints at wt init (stderr) when something is not cloned" bash -c "DEV_ROOT='$D2' GIT_CEILING_DIRECTORIES='$T' '$WT' repos 2>&1 >/dev/null | grep -q 'wt init'"

# wt repos prune: repos.json に載っていない clone だけを消す
P2() { DEV_ROOT="$D2" GIT_CEILING_DIRECTORIES="$T" "$WT" repos prune "$@"; }
match "repos prune -n: lists the orphan" "$(P2 -n 2>&1)" '^stray +would-remove'
expect "repos prune -n: removes nothing" test -d "$D2/repos/stray"
expect_not "repos prune: a repo in repos.json is refused" P2 broken
expect_not "repos prune: a name that is not in repos/ is refused" P2 nosuch
expect "repos prune: ...and nothing was removed by the refusals" test -d "$D2/repos/broken" -a -d "$D2/repos/stray"
match "repos prune: removes the orphan" "$(P2 2>&1)" '^stray +removed'
expect "repos prune: the orphan is gone" test ! -e "$D2/repos/stray"
expect "repos prune: a repo in repos.json is kept (even if broken)" test -d "$D2/repos/broken"
match "repos prune: reports when there is no orphan" "$(P2 2>&1)" 'orphan はありません'
mkdir -p "$D2/repos/stray2" "$D2/repos/stray3"
P2 stray2 >/dev/null 2>&1
expect "repos prune <repo>: removes only the named orphan" test ! -e "$D2/repos/stray2" -a -d "$D2/repos/stray3"
rm -rf "$D2/repos/stray3"

"$WT" new T1 frontend backend >/dev/null 2>&1
expect "new: frontend worktree"  test -e "$DEV_ROOT/work/T1/frontend/.git"
expect "new: backend worktree"   test -e "$DEV_ROOT/work/T1/backend/.git"
expect "new: .env.local copied"  test -f "$DEV_ROOT/work/T1/frontend/.env.local"
expect "new: setup cmd ran with WT_PORT_BASE" grep -q 'port=4000' "$DEV_ROOT/work/T1/frontend/.env.local"
expect "new: setup array runs in order" test "$(tail -n 2 "$DEV_ROOT/work/T1/frontend/.env.local" | tr '\n' ,)" = "port=4000,second,"
expect "new: setup as a plain string works" grep -q 'str-form' "$DEV_ROOT/work/T1/backend/.env.local"
expect "new: missing copy file is skipped, not fatal" test -e "$DEV_ROOT/work/T1/frontend/.git"
expect "new: branch has prefix"  test "$(git -C "$DEV_ROOT/work/T1/backend" rev-parse --abbrev-ref HEAD)" = "u/T1"
expect "new: workspace lists both folders" grep -q '"path": "backend"' "$DEV_ROOT/work/T1/T1.code-workspace"
expect "new: workspace placeholders replaced" bash -c "! grep -q '__' '$DEV_ROOT/work/T1/T1.code-workspace'"

if command -v python3 >/dev/null 2>&1; then
  expect "new: workspace parses as JSON (comments stripped) with both folders" python3 -I -c '
import json, sys
text = "\n".join(l for l in open(sys.argv[1]).read().split("\n") if not l.strip().startswith("//"))
names = [f["name"] for f in json.loads(text)["folders"]]
sys.exit(0 if sorted(names) == ["backend", "frontend"] else 1)' "$DEV_ROOT/work/T1/T1.code-workspace"
fi

"$WT" new T2 backend >/dev/null 2>&1
expect "second task gets next port band" grep -qx 'WT_PORT_BASE=4010' "$DEV_ROOT/work/T2/.wt.env"
expect_not "new: duplicate task refused" "$WT" new T2 backend
expect_not "new: bad task name refused"  "$WT" new 'a/b' backend
expect_not "new: unknown repo refused"   "$WT" new T3 nope

"$WT" add T2 frontend >/dev/null 2>&1
expect "add: frontend joins T2 workspace" grep -q '"path": "frontend"' "$DEV_ROOT/work/T2/T2.code-workspace"

echo "change" >> "$DEV_ROOT/work/T1/backend/README.md"
expect "ls reports dirty" bash -c "'$WT' ls | grep -q dirty"
expect_not "rm refuses dirty worktree" "$WT" rm T1
expect "rm refusal leaves worktrees intact" test -e "$DEV_ROOT/work/T1/frontend/.git"

git -C "$DEV_ROOT/work/T1/backend" commit -q -am wip
expect "ls reports unpushed" bash -c "'$WT' ls | grep -q unpushed"
expect_not "rm refuses unpushed commits" "$WT" rm T1

"$WT" rm -f T1 >/dev/null 2>&1
expect "rm -f removes task dir" test ! -e "$DEV_ROOT/work/T1"
expect "rm keeps unmerged branch" git -C "$DEV_ROOT/repos/backend" show-ref --verify --quiet refs/heads/u/T1
expect "rm cleans worktree registry" bash -c "! git -C '$DEV_ROOT/repos/frontend' worktree list | grep -q T1"

"$WT" rm T2 >/dev/null 2>&1
expect "rm: clean task removed"        test ! -e "$DEV_ROOT/work/T2"
expect "rm: merged-equivalent branch deleted" bash -c "! git -C '$DEV_ROOT/repos/frontend' show-ref --verify --quiet refs/heads/u/T2"

"$WT" new T3 tool >/dev/null 2>&1
expect "failing setup keeps the worktree" test -e "$DEV_ROOT/work/T3/tool/.git"
expect "failing setup skips the remaining commands" test ! -e "$DEV_ROOT/work/T3/tool/should-not-exist"
"$WT" rm -f T3 >/dev/null 2>&1

# repos.json が壊れている / 旧形式しかない場合に、分かるエラーで止まること
cp "$DEV_ROOT/repos.json" "$T/repos.json.bak"
echo '{ "repos": { broken' > "$DEV_ROOT/repos.json"
expect_not "invalid JSON is refused" "$WT" new T4 frontend
expect "invalid JSON is reported by jq (with position)" bash -c "'$WT' new T4 frontend 2>&1 | grep -qi 'parse error'"
expect "invalid JSON leaves no task dir behind" test ! -e "$DEV_ROOT/work/T4"
echo '{ "repos": { "bad name": { "url": "x" } } }' > "$DEV_ROOT/repos.json"
expect "repo name with a space is rejected" bash -c "'$WT' new T4 frontend 2>&1 | grep -q '使えない文字'"
rm "$DEV_ROOT/repos.json"; echo "frontend|x|||" > "$DEV_ROOT/repos.conf"
expect "legacy repos.conf only: migration message" bash -c "'$WT' new T4 frontend 2>&1 | grep -q '廃止'"
rm "$DEV_ROOT/repos.conf"; cp "$T/repos.json.bak" "$DEV_ROOT/repos.json"

# projects: 同じ project の repo を、wt new / wt add で一緒に作る (既存の流れに影響しないよう別の DEV_ROOT で確認)
D3="$T/dev3"
DEV_ROOT="$D3" "$HERE/setup.sh" >/dev/null
cat > "$D3/repos.json" <<EOF
{
  "projects": { "web": ["frontend", "backend"] },
  "repos": {
    "frontend": { "url": "$T/origin/frontend.git", "base": "main" },
    "backend":  { "url": "$T/origin/backend.git",  "base": "main" },
    "tool":     { "url": "$T/origin/tool.git",     "base": "main" }
  }
}
EOF
W3() { DEV_ROOT="$D3" "$WT" "$@"; }
W3 init </dev/null >/dev/null 2>&1

out3="$(W3 new P1 frontend 2>&1)"
expect "projects: new <repo> creates that repo" test -e "$D3/work/P1/frontend/.git"
expect "projects: new <repo> also creates the other repos of its project" test -e "$D3/work/P1/backend/.git"
match "projects: says which repo was added, why, and how to opt out" "$out3" 'backend も追加します.*--only'
expect "projects: the generated workspace lists both repos" grep -q '"path": "backend"' "$D3/work/P1/P1.code-workspace"

W3 new --only P2 frontend >/dev/null 2>&1
expect "projects: --only creates just the named repo" test -e "$D3/work/P2/frontend/.git"
expect "projects: --only does not add the rest of the project" test ! -e "$D3/work/P2/backend"

W3 new P3 web >/dev/null 2>&1
expect "projects: a project name expands to every member" test -e "$D3/work/P3/frontend/.git" -a -e "$D3/work/P3/backend/.git"

W3 new P4 tool >/dev/null 2>&1
expect "projects: a repo outside any project is created alone" test -e "$D3/work/P4/tool/.git"
expect "projects: ...and nothing else is added" test "$(ls -d "$D3"/work/P4/*/ | wc -l | tr -d ' ')" = 1

expect "projects: naming both repos explicitly does not duplicate or fail" W3 new P5 backend frontend

expect "projects: add <project> adds only what the task lacks (exit 0)" W3 add P2 web
expect "projects: add <project>: the missing repo was added" test -e "$D3/work/P2/backend/.git"
expect_not "projects: add with nothing left to add is an error" W3 add P2 web
expect_not "projects: unknown name is refused" W3 new P6 ghost

# projects の設定ミスは、repos.json の検証で分かるエラーになる
cp "$D3/repos.json" "$T/repos3.bak"
set_projects() { jq --argjson p "$1" '.projects = $p' "$T/repos3.bak" > "$D3/repos.json"; }
set_projects '{"web":["frontend","ghost"]}'
match "projects: a member that is not in repos is reported" "$(W3 repos 2>&1 || true)" 'repos に無い repo ghost'
set_projects '{"web":["frontend","backend"],"api":["backend","tool"]}'
expect "projects: a repo may belong to several projects" W3 repos
out7="$(W3 new M1 backend 2>&1)"
expect "projects: a repo in several projects is created alone" test -e "$D3/work/M1/backend/.git" -a ! -e "$D3/work/M1/frontend" -a ! -e "$D3/work/M1/tool"
match "projects: ...and the message names the projects" "$out7" 'backend は複数の project \(web, api\)'
W3 new M2 api >/dev/null 2>&1
expect "projects: a project name still expands to every member (shared repo too)" test -e "$D3/work/M2/backend/.git" -a -e "$D3/work/M2/tool/.git"
expect "projects: ...and does not pull in the other project" test ! -e "$D3/work/M2/frontend"
W3 new M3 tool >/dev/null 2>&1
expect "projects: a repo in one project still adds its mates" test -e "$D3/work/M3/tool/.git" -a -e "$D3/work/M3/backend/.git"
W3 rm M1 >/dev/null 2>&1; W3 rm M2 >/dev/null 2>&1; W3 rm M3 >/dev/null 2>&1
set_projects '{"tool":["frontend","backend"]}'
match "projects: a project named like a repo is reported" "$(W3 repos 2>&1 || true)" 'repo 名と同じです: tool'
set_projects '"nope"'
match "projects: a non-object value is reported" "$(W3 repos 2>&1 || true)" '"projects" は'
cp "$T/repos3.bak" "$D3/repos.json"
expect "projects: a valid config works again" W3 repos

# wt claude: 本物の claude は起動せず、起動場所・引数・環境変数を記録するスタブで確認する
mkdir -p "$T/stubclaude"
cat > "$T/stubclaude/claude" <<'EOF'
#!/bin/sh
{
  echo "cwd=$(pwd)"
  echo "WT_TASK=$WT_TASK"
  echo "WT_PORT_BASE=$WT_PORT_BASE"
  echo "ADDMD=$CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD"
  for a in "$@"; do echo "arg=$a"; done
} > "$STUB_CLAUDE_LOG"
EOF
chmod +x "$T/stubclaude/claude"
CLOG="$T/claude.log"
WC() { PATH="$T/stubclaude:$PATH" STUB_CLAUDE_LOG="$CLOG" W3 claude "$@"; }

WC P1 frontend >/dev/null 2>&1
match "claude: starts in the chosen repo's worktree" "$(cat "$CLOG")" 'cwd=.*/work/P1/frontend$'
match "claude: adds the other worktrees of the task with --add-dir" "$(cat "$CLOG")" 'arg=--add-dir'
match "claude: --add-dir is last, so nothing after it is swallowed" "$(tail -n 1 "$CLOG")" 'arg=.*/work/P1/backend$'
match "claude: exports the task name and the port base" "$(cat "$CLOG")" 'WT_TASK=P1'
match "claude: the port base is a number" "$(cat "$CLOG")" 'WT_PORT_BASE=[0-9]+'
match "claude: loads CLAUDE.md of the added folders by default" "$(cat "$CLOG")" 'ADDMD=1'

CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=0 WC P1 frontend >/dev/null 2>&1
match "claude: the CLAUDE.md setting can be turned off from the environment" "$(cat "$CLOG")" 'ADDMD=0'

WC --only P1 frontend >/dev/null 2>&1
expect "claude: --only adds no folders" test -z "$(grep -- '--add-dir' "$CLOG" || true)"

WC P1 backend -- --continue --model sonnet >/dev/null 2>&1
match "claude: the repo given decides the start folder (backend)" "$(cat "$CLOG")" 'cwd=.*/work/P1/backend$'
match "claude: arguments after -- are passed through" "$(cat "$CLOG")" 'arg=--continue'
match "claude: passed-through arguments come before --add-dir" "$(grep -n 'arg=' "$CLOG" | tr '\n' ' ')" 'arg=--continue.*arg=--add-dir'

WC P4 >/dev/null 2>&1
match "claude: a task with one worktree needs no repo name" "$(cat "$CLOG")" 'cwd=.*/work/P4/tool$'
expect "claude: ...and has nothing to add" test -z "$(grep -- '--add-dir' "$CLOG" || true)"

match "claude: several worktrees and no repo name lists the choices" "$(WC P1 2>&1 || true)" 'ある repo: .*frontend'
expect_not "claude: several worktrees and no repo name is refused" WC P1
expect_not "claude: a repo name that is not in repos.json is refused" WC P1 ghost
expect_not "claude: an unknown task with no repo name is refused" WC NOSUCH
expect_not "claude: an unknown option is refused" WC --nope P1 frontend

rm -f "$CLOG"
dry="$(WC -n P1 frontend 2>&1)"
match "claude -n: shows the working folder" "$dry" 'cd .*/work/P1/frontend'
match "claude -n: shows the command with --add-dir" "$dry" 'claude --add-dir .*/work/P1/backend'
expect "claude -n: does not start claude" test ! -e "$CLOG"

# タスクや worktree が無ければ、起動の前に作る (wt new / wt add と同じ)
WC P7 frontend >/dev/null 2>&1
expect "claude: a missing task is created first (the repo given)" test -e "$D3/work/P7/frontend/.git"
expect "claude: ...together with the other repos of its project" test -e "$D3/work/P7/backend/.git"
match "claude: ...then it starts in the repo given" "$(cat "$CLOG")" 'cwd=.*/work/P7/frontend$'
match "claude: ...and adds the ones it just created" "$(tail -n 1 "$CLOG")" 'arg=.*/work/P7/backend$'

WC --only P8 frontend >/dev/null 2>&1
expect "claude --only: creates just the repo given" test -e "$D3/work/P8/frontend/.git" -a ! -e "$D3/work/P8/backend"
expect "claude --only: adds no folders" test -z "$(grep -- '--add-dir' "$CLOG" || true)"

WC P8 backend >/dev/null 2>&1
expect "claude: a repo missing from an existing task is added first" test -e "$D3/work/P8/backend/.git"
match "claude: ...and the start folder is that repo" "$(cat "$CLOG")" 'cwd=.*/work/P8/backend$'

rm -f "$CLOG"
dry2="$(WC -n P9 frontend 2>&1)"
match "claude -n: a missing task is reported, not created" "$dry2" 'wt new P9 frontend'
expect "claude -n: ...nothing is created and claude is not started" test ! -e "$D3/work/P9" -a ! -e "$CLOG"
dry3="$(WC -n --only P9 frontend 2>&1)"
match "claude -n --only: the report says --only" "$dry3" 'wt new --only P9 frontend'
match "claude: a missing task with no repo name is explained" "$(WC NOSUCH 2>&1 || true)" '作るなら wt claude NOSUCH'

# --desktop: ターミナルの claude ではなく、Desktop で repo の worktree を開く。
# (`claude --desktop` は他のフラグを取らないので、他の worktree は .claude/settings.local.json で足す)
WC --desktop P1 frontend >/dev/null 2>&1
match "claude --desktop: opens the chosen repo's worktree" "$(cat "$CLOG")" 'cwd=.*/work/P1/frontend$'
match "claude --desktop: the only argument is --desktop (no --add-dir, which it does not accept)" "$(grep '^arg=' "$CLOG" | tr '\n' ' ')" '^arg=--desktop $'
SL="$D3/work/P1/frontend/.claude/settings.local.json"
expect "claude --desktop: writes .claude/settings.local.json" test -f "$SL"
match "claude --desktop: the other worktree is an additional directory" "$(jq -r '.permissions.additionalDirectories[]' "$SL")" '/work/P1/backend$'
expect "claude --desktop: the opened worktree itself is not added" test "$(jq '.permissions.additionalDirectories | length' "$SL")" = 1
match "claude --desktop: passes the task name by env" "$(jq -r '.env.WT_TASK' "$SL")" '^P1$'
expect "claude --desktop: passes the port base by env" test -n "$(jq -r '.env.WT_PORT_BASE // empty' "$SL")"
match "claude --desktop: CLAUDE.md of the added directories is loaded" "$(jq -r '.env.CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD' "$SL")" '^1$'
expect "claude --desktop: settings.local.json is kept out of git" git -C "$D3/work/P1/frontend" check-ignore -q .claude/settings.local.json
match "claude --desktop: lists the added directories" "$(WC --desktop P1 frontend 2>&1)" '追加: .*/work/P1/backend'
# 既存の設定は残す。再実行しても、追加フォルダは重複しない
jq '.permissions.allow = ["Bash(ls)"] | .permissions.additionalDirectories += ["/somewhere/else"]' "$SL" > "$SL.t" && mv "$SL.t" "$SL"
WC --desktop P1 frontend >/dev/null 2>&1
match "claude --desktop: an existing setting is kept" "$(jq -r '.permissions.allow[0]' "$SL")" '^Bash\(ls\)$'
match "claude --desktop: an existing additional directory is kept" "$(jq -r '.permissions.additionalDirectories[]' "$SL")" '^/somewhere/else$'
expect "claude --desktop: re-running does not duplicate directories" test "$(jq '.permissions.additionalDirectories | length' "$SL")" = 2
printf 'not json' > "$SL"
expect_not "claude --desktop: a broken settings.local.json is refused, not overwritten" WC --desktop P1 frontend
expect "claude --desktop: ...and the file is left as it was" test "$(cat "$SL")" = 'not json'
rm -f "$SL"
WC --desktop --only P1 frontend >/dev/null 2>&1
expect "claude --desktop --only: no additional directories" test "$(jq '.permissions.additionalDirectories | length' "$SL")" = 0
rm -f "$SL"
expect_not "claude --desktop: ...it is refused without the repo name" WC --desktop P1
dry4="$(WC -n --desktop P1 frontend 2>&1)"
match "claude --desktop -n: shows the command for the repo worktree" "$dry4" 'work/P1/frontend && claude --desktop$'
match "claude --desktop -n: shows what would be written" "$dry4" 'settings.local.json'
expect "claude --desktop -n: writes nothing" test ! -e "$SL"
WC --desktop P1 frontend -- --continue >/dev/null 2>&1
match "claude --desktop: --continue after -- is passed through" "$(grep '^arg=' "$CLOG" | tr '\n' ' ')" '^arg=--desktop arg=--continue $'
WC --desktop P10 frontend >/dev/null 2>&1
expect "claude --desktop: a missing task is created first" test -e "$D3/work/P10/frontend/.git"
match "claude --desktop: ...and the repo worktree is opened" "$(cat "$CLOG")" 'cwd=.*/work/P10/frontend$'
expect_not "claude --desktop: a missing task needs a repo name, to be created" WC --desktop NOSUCH2

match "claude: a missing claude command is reported" "$(PATH="$T/emptybin:/usr/bin:/bin" W3 claude P4 2>&1 || true)" 'claude コマンドがありません'

# brew-maint: 本物の brew / ~/.Brewfile / ~/.local/state には触れず、スタブの brew で確認する
expect_out() { # <説明> <含まれるべき文字列> <出力>
  case "$3" in *"$2"*) pass "$1" ;; *) fail "$1" ;; esac
}
expect "setup.sh installs brew-maint as an executable" test -x "$DEV_ROOT/tools/brew-maint"
mkdir -p "$T/stubbin"
cat > "$T/stubbin/brew" <<'EOF'
#!/bin/sh
# 呼ばれた引数を記録し、dump と outdated だけ模倣する
echo "$*" >> "$STUB_LOG"
case "$1 $2" in
  "bundle dump")
    for a in "$@"; do case "$a" in --file=*) f="${a#--file=}" ;; esac; done
    printf '%s\n' 'brew "jq"' 'cask "slack"' > "$f" ;;
  "outdated --quiet") printf '%s\n' jq docker-desktop slack ;;
esac
EOF
chmod +x "$T/stubbin/brew"
export STUB_LOG="$T/brew.log"
bm() { PATH="$T/stubbin:$PATH" BREWFILE="$T/Brewfile" IGNORE_FILE="$T/ignore" XDG_STATE_HOME="$T/state" BREW_MAINT_CONFIG="$T/none" "$DEV_ROOT/tools/brew-maint" "$@"; }

# 引数まわり: 何をするか分からない呼び方は受け付けない
: > "$STUB_LOG"
out="$(bm 2>&1)"
expect_out "no arguments prints the usage" "brew-maint dump" "$out"
expect "no arguments does not call brew" test ! -s "$STUB_LOG"
expect_not "old-style bare --dry-run is not a command" bm --dry-run
expect_not "dump rejects an unknown option" bm dump --bogus
expect_not "install-agent needs a target" bm install-agent
expect_not "install-agent rejects an unknown target" bm install-agent bogus

# install-agent -n: plist を表示するだけ (本物の ~/Library/LaunchAgents や launchctl には触れない)
plist_out="$(bm install-agent dump -n 2>/dev/null)"
expect_out "install-agent dump: default is 13:00" "<key>Hour</key><integer>13</integer><key>Minute</key><integer>0</integer>" "$plist_out"
case "$plist_out" in *Weekday*) fail "install-agent dump: default is daily (no Weekday)" ;; *) pass "install-agent dump: default is daily (no Weekday)" ;; esac
expect_out "install-agent dump: runs 'brew-maint dump'" "<string>dump</string></array>" "$plist_out"
expect_out "install-agent update: default is Monday 13:30" "<key>Weekday</key><integer>1</integer><key>Hour</key><integer>13</integer><key>Minute</key><integer>30</integer>" "$(bm install-agent update -n 2>/dev/null)"
expect_out "DUMP_SCHEDULE sets weekday and time (08:09 is not read as octal)" "<key>Weekday</key><integer>6</integer><key>Hour</key><integer>8</integer><key>Minute</key><integer>9</integer>" "$(DUMP_SCHEDULE="Sat 08:09" bm install-agent dump -n 2>/dev/null)"
for bad in "25:00" "13:60" "noon" "Xyz 13:00"; do
  if DUMP_SCHEDULE="$bad" bm install-agent dump -n >/dev/null 2>&1; then fail "invalid schedule \"$bad\" is refused"; else pass "invalid schedule \"$bad\" is refused"; fi
done
expect "install-agent -n creates no plist or state" test ! -e "$T/state"
if command -v plutil >/dev/null 2>&1; then
  printf '%s\n' "$plist_out" > "$T/agent.plist"
  expect "install-agent: the generated plist is valid" plutil -lint "$T/agent.plist"
fi

# dump: Mac の状態 → Brewfile
echo 'brew "old"' > "$T/Brewfile"
bm dump --dry-run >/dev/null 2>&1
expect "dump --dry-run leaves the Brewfile alone" grep -q '"old"' "$T/Brewfile"
expect "dump --dry-run writes no backup" test ! -e "$T/state"
bm dump >/dev/null 2>&1
expect "dump rewrites the Brewfile from brew bundle dump" grep -q 'cask "slack"' "$T/Brewfile"
expect "dump leaves npm global packages out of the Brewfile" grep -q '^bundle dump .*--no-npm' "$STUB_LOG"
: > "$STUB_LOG"; DUMP_OPTIONS="" bm dump --dry-run >/dev/null 2>&1
expect "DUMP_OPTIONS can be emptied so that npm packages are dumped" bash -c "grep -q '^bundle dump' '$STUB_LOG' && ! grep -q -- '--no-npm' '$STUB_LOG'"
: > "$STUB_LOG"; DUMP_OPTIONS="--no-npm --no-vscode" bm dump --dry-run >/dev/null 2>&1
expect "DUMP_OPTIONS can pass several dump options" grep -q -- '--no-npm --no-vscode' "$STUB_LOG"
expect "dump keeps the previous Brewfile as a backup" bash -c "grep -q '\"old\"' '$T'/state/brew-maint/backups/Brewfile.*"
out="$(bm dump 2>&1)"
expect_out "dump reports no change on the second run" "変更なし" "$out"
expect "no extra backup when nothing changed" test "$(ls "$T/state/brew-maint/backups" | wc -l | tr -d ' ')" = 1

# update: Brewfile → Mac。除外リストにあるものだけ上げない
printf '%s\n' '# 勝手に上げない' 'docker-desktop   # 手動で' '' > "$T/ignore"
: > "$STUB_LOG"
bm update --dry-run >/dev/null 2>&1
expect "update --dry-run runs neither brew update nor brew upgrade" bash -c "! grep -qE '^(update|upgrade)' '$STUB_LOG'"
: > "$STUB_LOG"
out="$(bm update 2>&1)"
expect "update runs brew update" grep -qx 'update' "$STUB_LOG"
expect "update installs missing packages without upgrading them" grep -q '^bundle install --no-upgrade --file=' "$STUB_LOG"
expect "update upgrades only the outdated packages that are not ignored" grep -qx 'upgrade jq slack' "$STUB_LOG"
expect_out "update reports the ignored package" "除外 (ignore): docker-desktop" "$out"
rm "$T/Brewfile"
expect_not "update without a Brewfile fails" bm update

# setup.sh: スキルの配布 (コピー + 差分保護) と、CLAUDE.md の管理
M="$T/maint"; mkdir -p "$M"
cp -R "$HERE/setup.sh" "$HERE/tools" "$HERE/templates" "$HERE/dev-root" "$HERE/repos.json.example" "$M/"
mkdir -p "$M/skills/demo/roles"
printf 'v1\n' > "$M/skills/demo/SKILL.md"; printf 'r1\n' > "$M/skills/demo/roles/a.md"
D5="$T/dev5"
S5() { DEV_ROOT="$D5" "$M/setup.sh" "$@"; }
SK="$D5/.claude/skills/demo"
st() { S5 --skills-status | awk '$1 == "demo" {print $2}'; }

S5 >/dev/null 2>&1
expect "skills: a new skill is installed" test -f "$SK/roles/a.md"
expect "skills: the copy is identical to the source" diff -r "$M/skills/demo" "$SK"
expect "skills: it is a copy, not a link" test ! -L "$SK"
expect "skills: status is same" test "$(st)" = same
S5 >/dev/null 2>&1
expect "skills: running again keeps it (exit 0)" S5

printf 'v2\n' > "$M/skills/demo/SKILL.md"; rm "$M/skills/demo/roles/a.md"; printf 'n1\n' > "$M/skills/demo/roles/b.md"
expect "skills: a change on the dev-maint side is seen as src-changed" test "$(st)" = src-changed
S5 >/dev/null 2>&1
expect "skills: ...and is deployed" grep -qx v2 "$SK/SKILL.md"
expect "skills: ...a deleted file is deleted, a new file is added" test ! -e "$SK/roles/a.md" -a -f "$SK/roles/b.md"

printf 'edited\n' > "$SK/SKILL.md"
expect "skills: an edit on the ~/dev side is seen as dst-changed" test "$(st)" = dst-changed
printf 'v3\n' > "$M/skills/demo/roles/b.md"
expect "skills: edits on both sides are a conflict" test "$(st)" = conflict
conf_out="$(S5 2>&1 || true)"
expect_not "skills: a conflict stops with a non-zero exit" S5
expect "skills: ...and the ~/dev side is not overwritten" grep -qx edited "$SK/SKILL.md"
match "skills: the message shows the diff command and --pull-skills / --force-skills" "$conf_out" 'pull-skills.*force-skills'
expect_not "skills: pull refuses a conflict" S5 --pull-skills
expect "skills: ...and does not touch the source" grep -qx v3 "$M/skills/demo/roles/b.md"

S5 --force-skills >/dev/null 2>&1
expect "skills: --force-skills overwrites with the dev-maint content" diff -r "$M/skills/demo" "$SK"
expect "skills: ...after backing up the ~/dev side" bash -c "grep -rqx edited '$D5'/.claude/skills-backup/demo-*/SKILL.md"
expect "skills: the backup is outside skills/ (it must not load as a second skill)" test ! -e "$D5/.claude/skills/skills-backup"

printf 'edited2\n' > "$SK/SKILL.md"; printf 'new\n' > "$SK/roles/c.md"
expect "skills: an edit after a deploy is dst-changed again" test "$(st)" = dst-changed
S5 --pull-skills >/dev/null 2>&1
expect "skills: --pull-skills brings the ~/dev edits into dev-maint" grep -qx edited2 "$M/skills/demo/SKILL.md"
expect "skills: ...including a new file" test -f "$M/skills/demo/roles/c.md"
expect "skills: ...and the status is same afterwards" test "$(st)" = same
expect "skills: a normal run does not touch the pulled copy (exit 0)" S5

# 控え (最後に配った内容) が無いとき: 同じなら控えを作り、違えば上書きしない
rm -rf "$D5/.claude/.dev-maint-skills"
expect "skills: without a record, an identical copy is accepted" test "$(st)" = same
printf 'x\n' >> "$SK/SKILL.md"
expect "skills: without a record, a different copy is unknown (not overwritten)" test "$(st)" = unknown
expect_not "skills: ...and setup.sh stops on it" S5
expect "skills: ...and the edit is still there" grep -qx x "$SK/SKILL.md"
S5 --force-skills >/dev/null 2>&1

# CLAUDE.md: 雛形から毎回作り直す。CLAUDE.local.md は、無ければ作るだけ
expect "CLAUDE.md: installed from the template" grep -qF 'dev-maint の setup.sh が配るファイル' "$D5/CLAUDE.md"
expect "CLAUDE.md: imports CLAUDE.local.md at the end" test "$(tail -n 1 "$D5/CLAUDE.md")" = '@CLAUDE.local.md'
expect "CLAUDE.local.md: created when missing" test -f "$D5/CLAUDE.local.md"
echo "my local rule" >> "$D5/CLAUDE.local.md"
S5 >/dev/null 2>&1
expect "CLAUDE.local.md: never overwritten" grep -qx 'my local rule' "$D5/CLAUDE.local.md"
expect "CLAUDE.md: an unmodified managed file leaves no backup" bash -c "! ls '$D5'/CLAUDE.md.bak-* >/dev/null 2>&1"
echo "dev-maint side change" >> "$M/dev-root/CLAUDE.md"
S5 >/dev/null 2>&1
expect "CLAUDE.md: a change on the dev-maint side is deployed" grep -qx 'dev-maint side change' "$D5/CLAUDE.md"
expect "CLAUDE.md: ...without a backup (it was not edited on the ~/dev side)" bash -c "! ls '$D5'/CLAUDE.md.bak-* >/dev/null 2>&1"
echo "stray edit" >> "$D5/CLAUDE.md"
S5 >/dev/null 2>&1
expect "CLAUDE.md: an edit on the ~/dev side is re-created from the template" bash -c "! grep -q 'stray edit' '$D5/CLAUDE.md'"
expect "CLAUDE.md: ...after a backup that keeps the edit" bash -c "grep -q 'stray edit' '$D5'/CLAUDE.md.bak-*"
rm -f "$D5"/CLAUDE.md.bak-*
printf 'legacy rules\n' > "$D5/CLAUDE.md"; rm -rf "$D5/.claude/.dev-maint-managed"
S5 >/dev/null 2>&1
expect "CLAUDE.md: a file with no record is backed up before the overwrite" bash -c "grep -qx 'legacy rules' '$D5'/CLAUDE.md.bak-*"
expect "CLAUDE.md: ...and the new one is in place" grep -qx 'dev-maint side change' "$D5/CLAUDE.md"
expect_not "setup.sh: an unknown option is refused" S5 --nope
expect "skills: the real skills of dev-maint install into an empty DEV_ROOT" bash -c "DEV_ROOT='$T/dev6' '$HERE/setup.sh' >/dev/null 2>&1 && test -f '$T/dev6/.claude/skills/wt-task/SKILL.md'"

rm -rf "$T"
echo "all passed"
