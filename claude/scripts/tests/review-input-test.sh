#!/usr/bin/env bash
# review-input-test.sh — self-contained test suite for claude/references/review-input.sh
#
# The script writes untrusted diff text and commit messages inside code fences.
# The defect to prevent is content that closes its own fence, so the fence tests
# parse the written file the way a markdown reader does (headings count only
# outside a fence) and compare each section body byte for byte with what git
# prints. They also check the fence length. A diff line starts with +, - or a
# space, so a diff can never equal a bare fence line: for the Diff section a fixed
# three-backtick fence, or a fence scan that misses an invalid byte, is caught by
# the fence-length checks, not by the body comparison. Only a commit message line
# of three backticks makes the body comparison fail.
#
# Each guard was mutation-tested: delete the guard, see the named test fail,
# restore. Guards: fence length (keeps a diff that contains a run of four
# backticks), LC_ALL=C scan (keeps a diff line with an invalid UTF-8 byte),
# --no-ext-diff/--no-textconv (keeps a diff that runs no configured program),
# NUL removal before the scan (keeps a diff line with a NUL byte), inside-repository
# refusal by folder identity and by symlink, label, spec-id and --base validation,
# refusal of an existing folder or symlink at an output name, bd failure, and the
# base resolution in diff-scope.sh (a stale local default branch), and the dash
# guard on diff-scope.sh --base.
# The signal trap (HUP INT TERM exits) has no test: a signal test is timing-dependent.
#
# Usage:  bash claude/scripts/tests/review-input-test.sh
# Exits non-zero on any failure. No CI, no runner — run it by hand.

set -u
exec </dev/null

pass=0
fail=0
ok()      { pass=$((pass + 1)); printf '  ok   - %s\n' "$1"; }
not_ok()  { fail=$((fail + 1)); printf '  FAIL - %s\n' "$1"; }
section() { printf '\n== %s ==\n' "$1"; }

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd -P)"
SCRIPT="${REVIEW_INPUT_UNDER_TEST:-$REPO_ROOT/claude/references/review-input.sh}"

TMPBASE="${TMPDIR:-/tmp}"; TMPBASE="${TMPBASE%/}"
TMP=$(mktemp -d "$TMPBASE/review-input-test.XXXXXX") || { echo "mktemp failed" >&2; exit 1; }
[ -n "$TMP" ] && [ -d "$TMP" ] || { echo "mktemp produced no directory" >&2; exit 1; }
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$TMP/gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" user.email test@example.invalid
git config --file "$GIT_CONFIG_GLOBAL" user.name test
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main
git config --file "$GIT_CONFIG_GLOBAL" commit.gpgsign false

# Stub bd: prints one line per id, fails for the id "missing".
mkdir -p "$TMP/bin"
cat > "$TMP/bin/bd" <<'EOF'
#!/bin/sh
[ "$1" = show ] || exit 64
[ -z "${BD_CALLS:-}" ] || printf '%s\n' "$2" >> "$BD_CALLS"
[ "$2" = missing ] && exit 1
printf 'BEAD %s\n' "$2"
EOF
chmod +x "$TMP/bin/bd"
export PATH="$TMP/bin:$PATH"
export BD_CALLS="$TMP/bd.calls"

N=0
REPO=''
OUTD=''
mkrepo() {
  N=$((N + 1))
  REPO="$TMP/repo$N"; mkdir -p "$REPO"
  OUTD="$TMP/out$N"; mkdir -p "$OUTD"
  ( cd "$REPO" && git init -q . && printf 'one\ntwo\nthree\nfour\nfive\nsix\n' > old.txt &&
    git add -A && git commit -qm base && git switch -qc feature ) || { echo "fixture setup failed" >&2; exit 1; }
}
commitf() { ( cd "$REPO" && git add -A && git commit -qm "$1" ) || { echo "commit failed" >&2; exit 1; }; }
git_in()  { ( cd "$REPO" && git "$@" ); }

# run_ri [args...] — stdout in OUT, stderr in ERR, status in STATUS.
OUT=''; ERR=''; STATUS=0
run_ri() {
  OUT="$(cd "$REPO" && sh "$SCRIPT" "$@" 2>"$TMP/stderr")"
  STATUS=$?
  ERR="$(cat "$TMP/stderr")"
}
input_path() { printf '%s\n' "$OUT" | sed -n 's/^Input: //p'; }

# Section body / fence as a markdown reader sees them: a heading counts only
# outside a fence, and a fence closes only on a line equal to its opener.
parse_section() { # file heading body|fence
  LC_ALL=C awk -v want="$2" -v mode="$3" '
    infence {
      if ($0 == fence) { infence = 0; next }
      if (cur == want && mode == "body") print
      next
    }
    /^`+$/ && length($0) >= 3 {
      infence = 1; fence = $0
      if (cur == want && mode == "fence") print $0
      next
    }
    /^## / { cur = substr($0, 4); next }
  ' "$1"
}
body_equals() { # file heading expected-file
  parse_section "$1" "$2" body > "$TMP/got.body"
  cmp -s "$TMP/got.body" "$3"
}
fence_len() { parse_section "$1" "$2" fence | head -n 1 | awk '{ print length($0) }'; }

diff_file() { git_in diff --no-ext-diff --no-textconv "$1" > "$TMP/want.diff"; }
rev() { git_in rev-parse "$1"; }
TAB="$(printf '\t')"

# mkclone — a clone of a bare remote, on main, with one pushed commit. Sets REMOTE,
# SEED (a second clone that pushes to the remote), REPO and OUTD.
REMOTE=''
SEED=''
mkclone() {
  N=$((N + 1))
  REMOTE="$TMP/remote$N.git"; SEED="$TMP/seed$N"; REPO="$TMP/repo$N"
  OUTD="$TMP/out$N"; mkdir -p "$OUTD"
  git init -q --bare "$REMOTE" && git init -q "$SEED" &&
  ( cd "$SEED" && printf 'one\ntwo\n' > old.txt && git add -A && git commit -qm base &&
    git push -q "$REMOTE" main ) &&
  git clone -q "$REMOTE" "$REPO" || { echo "clone fixture setup failed" >&2; exit 1; }
}

section 'range and head'

mkrepo
echo new > "$REPO/new.txt"; commitf feat
mb="$(git_in merge-base HEAD main)"; head="$(rev HEAD)"
run_ri --out "$OUTD"
f="$(input_path)"
if [ "$STATUS" = 0 ] && grep -qx "Range: $mb..$head" "$f" && grep -qx "Head: $head" "$f" &&
   [ "$(basename "$f")" = "review-input-review-${head%"${head#???????}"}.md" ]; then
  ok 'writes the range and head id that diff-scope.sh --range prints'
else
  not_ok "writes the range and head id that diff-scope.sh --range prints (status=$STATUS): $OUT $ERR"
fi

mkrepo
echo a > "$REPO/a.txt"; commitf one
echo b > "$REPO/b.txt"; commitf two
c1="$(rev HEAD~1)"; head="$(rev HEAD)"
run_ri --out "$OUTD" --task "$c1"
f="$(input_path)"
git_in diff --no-ext-diff --no-textconv "$c1..$head" > "$TMP/want.diff"
if [ "$STATUS" = 0 ] && grep -qx "Range: $c1..$head" "$f" && body_equals "$f" Diff "$TMP/want.diff" &&
   ! grep -q 'a.txt' "$f"; then
  ok '--task <base> narrows the range to that base'
else
  not_ok "--task <base> narrows the range to that base (status=$STATUS): $OUT $ERR"
fi

section 'base resolution'

# Regression: the local default branch is one commit behind origin/main and the
# feature branch was cut from origin/main. A merge-base taken from the local branch
# alone puts the already-merged commit in the range.
mkclone
( cd "$SEED" && echo m > merged.txt && git add -A && git commit -qm merged && git push -q "$REMOTE" main ) || exit 1
git_in fetch -q origin
local_main="$(rev refs/heads/main)"; remote_main="$(rev refs/remotes/origin/main)"
git_in switch -q -c feature --no-track refs/remotes/origin/main
echo f > "$REPO/feat.txt"; commitf feat
head="$(rev HEAD)"
if [ "$local_main" = "$remote_main" ] || ! git_in merge-base --is-ancestor "$local_main" "$remote_main"; then
  not_ok "uses origin/main as the base when the local main is behind (fixture: local main must be a strict ancestor of origin/main)"
else
  run_ri --out "$OUTD"
  f="$(input_path)"
  parse_section "$f" 'Changed files' body > "$TMP/got.files"
  if [ "$STATUS" = 0 ] && grep -qx "Range: $remote_main..$head" "$f" &&
     grep -qxF "A${TAB}feat.txt" "$TMP/got.files" && ! grep -q 'merged.txt' "$TMP/got.files"; then
    ok 'uses origin/main as the base when the local main is behind it'
  else
    not_ok "uses origin/main as the base when the local main is behind it (status=$STATUS): $(grep '^Range:' "$f" 2>/dev/null)"
  fi
fi

# Mirror: local main has an unpushed commit and the feature branch was cut from it.
mkclone
echo l > "$REPO/local.txt"; commitf local-only
local_main="$(rev refs/heads/main)"; remote_main="$(rev refs/remotes/origin/main)"
git_in switch -q -c feature
echo f > "$REPO/feat.txt"; commitf feat
head="$(rev HEAD)"
if [ "$local_main" = "$remote_main" ] || ! git_in merge-base --is-ancestor "$remote_main" "$local_main"; then
  not_ok "uses the local main as the base when it is ahead of origin/main (fixture: origin/main must be a strict ancestor of local main)"
else
  run_ri --out "$OUTD"
  f="$(input_path)"
  parse_section "$f" 'Changed files' body > "$TMP/got.files"
  if [ "$STATUS" = 0 ] && grep -qx "Range: $local_main..$head" "$f" &&
     grep -qxF "A${TAB}feat.txt" "$TMP/got.files" && ! grep -q 'local.txt' "$TMP/got.files"; then
    ok 'uses the local main as the base when it is ahead of origin/main'
  else
    not_ok "uses the local main as the base when it is ahead of origin/main (status=$STATUS): $(grep '^Range:' "$f" 2>/dev/null)"
  fi
fi

# Diverged: the feature branch is cut from a local main with an unpushed commit, then
# merges origin/main, which has its own commit. HEAD's merge-base with each of them is a
# different commit and neither is an ancestor of the other, so the "diverged keeps the
# local one" rule decides.
mkclone
echo l > "$REPO/local.txt"; commitf local-only
git_in switch -q -c feature
( cd "$SEED" && echo r > remote.txt && git add -A && git commit -qm remote-only && git push -q "$REMOTE" main ) || exit 1
git_in fetch -q origin
git_in merge -q --no-edit refs/remotes/origin/main || { echo "merge fixture failed" >&2; exit 1; }
echo f > "$REPO/feat.txt"; commitf feat
head="$(rev HEAD)"
local_base="$(git_in merge-base HEAD refs/heads/main)"; remote_base="$(git_in merge-base HEAD refs/remotes/origin/main)"
if [ "$local_base" = "$remote_base" ] ||
   git_in merge-base --is-ancestor "$local_base" "$remote_base" ||
   git_in merge-base --is-ancestor "$remote_base" "$local_base"; then
  not_ok "uses the local merge-base when the local and origin merge-bases have diverged (fixture: neither merge-base may be an ancestor of the other)"
else
  run_ri --out "$OUTD"
  f="$(input_path)"
  if [ "$STATUS" = 0 ] && grep -qx "Range: $local_base..$head" "$f"; then
    ok 'uses the local merge-base when the local and origin merge-bases have diverged'
  else
    not_ok "uses the local merge-base when the local and origin merge-bases have diverged (status=$STATUS): $(grep '^Range:' "$f" 2>/dev/null)"
  fi
fi

# A tag named like the default branch must not stand in for the branch.
mkclone
git_in tag main
echo l > "$REPO/local.txt"; commitf local-only
git_in switch -q -c feature
echo f > "$REPO/feat.txt"; commitf feat
head="$(rev HEAD)"
tag_commit="$(rev refs/tags/main)"; branch_commit="$(rev refs/heads/main)"
if [ "$tag_commit" = "$branch_commit" ]; then
  not_ok "uses the branch, not a tag with the same name, as the base (fixture: tag main must be on an older commit than branch main)"
else
  run_ri --out "$OUTD"
  f="$(input_path)"
  if [ "$STATUS" = 0 ] && grep -qx "Range: $branch_commit..$head" "$f"; then
    ok 'uses the branch, not a tag with the same name, as the base'
  else
    not_ok "uses the branch, not a tag with the same name, as the base (status=$STATUS): $(grep '^Range:' "$f" 2>/dev/null)"
  fi
fi

# diff-scope.sh options: --task without a value, the no-parent error, --base with a real
# branch name, and --base ignored with --task.
ds_run() { # args... — stdout in DS_OUT, stderr in DS_ERR, status in DS_STATUS
  DS_OUT="$(cd "$REPO" && sh "$(dirname "$SCRIPT")/diff-scope.sh" "$@" 2>"$TMP/stderr")"
  DS_STATUS=$?
  DS_ERR="$(cat "$TMP/stderr")"
}

mkrepo
echo a > "$REPO/a.txt"; commitf one
echo b > "$REPO/b.txt"; commitf two
ds_run --task --range
if [ "$DS_STATUS" = 0 ] && [ "$DS_OUT" = "$(rev HEAD~1)..$(rev HEAD)" ]; then
  ok 'diff-scope.sh --task with no value uses HEAD~1 as the base'
else
  not_ok "diff-scope.sh --task with no value uses HEAD~1 as the base (status=$DS_STATUS): $DS_OUT"
fi

mkrepo
if git_in rev-parse -q --verify HEAD~1 >/dev/null; then
  not_ok "diff-scope.sh --task exits 1 when HEAD has no parent (fixture: the repository must have one commit)"
else
  ds_run --task --range
  case "$DS_ERR" in *'HEAD has no parent'*) parent_msg=1 ;; *) parent_msg=0 ;; esac
  if [ "$DS_STATUS" = 1 ] && [ -z "$DS_OUT" ] && [ "$parent_msg" = 1 ]; then
    ok 'diff-scope.sh --task exits 1 when HEAD has no parent'
  else
    not_ok "diff-scope.sh --task exits 1 when HEAD has no parent (status=$DS_STATUS): $DS_OUT $DS_ERR"
  fi
fi

# trunk sits on the first feature commit, so --base trunk and the default differ.
mkrepo
base_commit="$(rev HEAD)"
echo a > "$REPO/a.txt"; commitf one
c1="$(rev HEAD)"
git_in branch trunk
echo b > "$REPO/b.txt"; commitf two
head="$(rev HEAD)"
ds_run --range
default_range="$DS_OUT"
ds_run --base trunk --range
if [ "$default_range" = "$base_commit..$head" ] && [ "$DS_STATUS" = 0 ] && [ "$DS_OUT" = "$c1..$head" ]; then
  ok 'diff-scope.sh --base <branch> uses that branch instead of the default'
else
  not_ok "diff-scope.sh --base <branch> uses that branch instead of the default (default=$default_range, status=$DS_STATUS): $DS_OUT"
fi

# trunk sits on the first commit, below HEAD~1, so honoring --base would change the range.
mkrepo
echo a > "$REPO/a.txt"; commitf one
git_in branch trunk main
echo b > "$REPO/b.txt"; commitf two
echo c > "$REPO/c.txt"; commitf three
ds_run --task --range
task_range="$DS_OUT"
ds_run --task --base trunk --range
if [ "$task_range" = "$(rev HEAD~1)..$(rev HEAD)" ] && [ "$DS_STATUS" = 0 ] && [ "$DS_OUT" = "$task_range" ]; then
  ok 'diff-scope.sh ignores --base when --task is given'
else
  not_ok "diff-scope.sh ignores --base when --task is given (task=$task_range, status=$DS_STATUS): $DS_OUT"
fi

# A dash-leading --base must not reach git as an option: --octopus makes
# git merge-base print HEAD, which is an empty range that looks like success.
mkrepo
echo a > "$REPO/a.txt"; commitf one
DS_OUT="$(cd "$REPO" && sh "$(dirname "$SCRIPT")/diff-scope.sh" --base --octopus --range 2>"$TMP/stderr")"
DS_STATUS=$?
if [ "$DS_STATUS" = 2 ] && [ -z "$DS_OUT" ] && [ -s "$TMP/stderr" ]; then
  ok 'diff-scope.sh exits 2 and prints no range for a --base that starts with a dash'
else
  not_ok "diff-scope.sh exits 2 and prints no range for a --base that starts with a dash (status=$DS_STATUS): $DS_OUT"
fi

# --base given as a commit id is not a branch name and resolves as given.
mkrepo
echo a > "$REPO/a.txt"; commitf one
c1="$(rev HEAD)"
echo b > "$REPO/b.txt"; commitf two
run_ri --out "$OUTD" --base "$c1"
f="$(input_path)"
if [ "$STATUS" = 0 ] && grep -qx "Range: $c1..$(rev HEAD)" "$f"; then
  ok 'resolves a --base that is a commit id as given'
else
  not_ok "resolves a --base that is a commit id as given (status=$STATUS): $OUT $ERR"
fi

section 'diff-scope.sh payload line'

# The whole line is compared: a broken file-list join or a lost (none) fallback
# changes it.
mkrepo
echo a > "$REPO/a.txt"; echo b > "$REPO/b.txt"; commitf two-files
mb="$(git_in merge-base HEAD main)"; head="$(rev HEAD)"
DS_OUT="$(cd "$REPO" && sh "$(dirname "$SCRIPT")/diff-scope.sh" 2>"$TMP/stderr")"
DS_STATUS=$?
if [ "$DS_STATUS" = 0 ] && [ "$DS_OUT" = "Diff scope: $mb..$head — changed files: a.txt, b.txt" ]; then
  ok 'diff-scope.sh prints the Diff scope line with the changed files joined by comma and space'
else
  not_ok "diff-scope.sh prints the Diff scope line with the changed files joined by comma and space (status=$DS_STATUS): $DS_OUT"
fi

mkrepo
head="$(rev HEAD)"
if [ "$(git_in rev-parse main)" != "$head" ]; then
  not_ok "diff-scope.sh prints (none) for an empty range (fixture: HEAD must equal main)"
else
  DS_OUT="$(cd "$REPO" && sh "$(dirname "$SCRIPT")/diff-scope.sh" 2>"$TMP/stderr")"
  DS_STATUS=$?
  if [ "$DS_STATUS" = 0 ] && [ "$DS_OUT" = "Diff scope: $head..$head — changed files: (none)" ]; then
    ok 'diff-scope.sh prints (none) for an empty range'
  else
    not_ok "diff-scope.sh prints (none) for an empty range (status=$DS_STATUS): $DS_OUT"
  fi
fi

section 'changed files'

mkrepo
echo x > "$REPO/a b, c.txt"; commitf spaces
run_ri --out "$OUTD"
f="$(input_path)"
parse_section "$f" 'Changed files' body > "$TMP/got.files"
if grep -qxF "A${TAB}a b, c.txt" "$TMP/got.files" && [ "$(wc -l < "$TMP/got.files" | tr -d ' ')" = 1 ]; then
  ok 'lists a file name with a space and a comma on one line'
else
  not_ok "lists a file name with a space and a comma on one line: $(cat "$TMP/got.files")"
fi

mkrepo
echo x > "$REPO/café.txt"; git_in mv old.txt moved.txt; commitf names
run_ri --out "$OUTD"
f="$(input_path)"
parse_section "$f" 'Changed files' body > "$TMP/got.files"
if grep -qxF "A${TAB}café.txt" "$TMP/got.files" && grep -qxF "R100${TAB}old.txt${TAB}moved.txt" "$TMP/got.files"; then
  ok 'lists a non-ASCII file name unquoted and a rename with both paths'
else
  not_ok "lists a non-ASCII file name unquoted and a rename with both paths: $(cat "$TMP/got.files")"
fi

# A name with a newline, a backtick and a double quote: git writes it as one C-quoted
# line, so the name cannot add a line or a heading to the file. The sections after
# it must still match what git prints.
mkrepo
odd_name="$(printf 'x\n`y"z.txt')"
echo x > "$REPO/$odd_name"; commitf odd-name
run_ri --out "$OUTD"
f="$(input_path)"
parse_section "$f" 'Changed files' body > "$TMP/got.files"
want_line="A${TAB}"'"x\n`y\"z.txt"'
head="$(rev HEAD)"; mb="$(git_in merge-base HEAD main)"
diff_file "$mb..$head"
git_in log --format='commit %H%n%B' "$mb..$head" > "$TMP/want.log"
if [ "$STATUS" = 0 ] && [ "$(wc -l < "$TMP/got.files" | tr -d ' ')" = 1 ] && [ "$(cat "$TMP/got.files")" = "$want_line" ] &&
   body_equals "$f" 'Commit messages' "$TMP/want.log" && body_equals "$f" Diff "$TMP/want.diff"; then
  ok 'lists a file name with a newline, a backtick and a double quote as one quoted line and keeps the later sections intact'
else
  not_ok "lists a file name with a newline, a backtick and a double quote as one quoted line and keeps the later sections intact (status=$STATUS): $(cat "$TMP/got.files")"
fi

section 'fences'

mkrepo
printf 'before\n````\nafter\n' > "$REPO/fence.txt"; commitf four-ticks
run_ri --out "$OUTD"
f="$(input_path)"
diff_file "$(git_in merge-base HEAD main)..$(rev HEAD)"
if body_equals "$f" Diff "$TMP/want.diff" && [ "$(fence_len "$f" Diff)" -ge 5 ]; then
  ok 'keeps a diff that contains a run of four backticks inside its fence'
else
  not_ok "keeps a diff that contains a run of four backticks inside its fence (fence length: $(fence_len "$f" Diff))"
fi

mkrepo
printf 'keep\n````\nkeep2\nchange-me\nkeep3\n' > "$REPO/ctx.txt"; commitf ctx-base
c1="$(rev HEAD)"
printf 'keep\n````\nkeep2\nchanged\nkeep3\n' > "$REPO/ctx.txt"; commitf ctx-change
run_ri --out "$OUTD" --task "$c1"
f="$(input_path)"
diff_file "$c1..$(rev HEAD)"
if body_equals "$f" Diff "$TMP/want.diff" && grep -qx ' ````' "$TMP/want.diff" && [ "$(fence_len "$f" Diff)" -ge 5 ]; then
  ok 'keeps a diff whose unchanged context line holds a run of four backticks inside its fence'
else
  not_ok "keeps a diff whose unchanged context line holds a run of four backticks inside its fence (fence length: $(fence_len "$f" Diff))"
fi

mkrepo
printf 'bad \377 byte ````\n' > "$REPO/bin.txt"; commitf bad-byte
run_ri --out "$OUTD"
f="$(input_path)"
diff_file "$(git_in merge-base HEAD main)..$(rev HEAD)"
if body_equals "$f" Diff "$TMP/want.diff" && [ "$(fence_len "$f" Diff)" -ge 5 ]; then
  ok 'keeps a diff line with an invalid UTF-8 byte and four backticks inside its fence'
else
  not_ok "keeps a diff line with an invalid UTF-8 byte and four backticks inside its fence (fence length: $(fence_len "$f" Diff))"
fi

mkrepo
{ head -c 8100 /dev/zero | LC_ALL=C tr '\000' 'a'; printf 'x\000\r````\n'; } > "$REPO/nul.txt"; commitf nul-byte
run_ri --out "$OUTD"
f="$(input_path)"
git_in diff --no-ext-diff --no-textconv "$(git_in merge-base HEAD main)..$(rev HEAD)" > "$TMP/raw.diff"
raw_size="$(wc -c < "$TMP/raw.diff" | tr -d ' ')"
raw_nonul="$(LC_ALL=C tr -d '\000' < "$TMP/raw.diff" | wc -c | tr -d ' ')"
out_size="$(wc -c < "$f" | tr -d ' ')"
out_nonul="$(LC_ALL=C tr -d '\000' < "$f" | wc -c | tr -d ' ')"
if [ "$raw_size" = "$raw_nonul" ]; then
  not_ok 'keeps a diff line with a NUL byte after byte 8000 and four backticks inside its fence (fixture: git diff has no NUL)'
elif [ "$out_size" = "$out_nonul" ] && [ "$(fence_len "$f" Diff)" -ge 5 ]; then
  ok 'keeps a diff line with a NUL byte after byte 8000 and four backticks inside its fence'
else
  not_ok "keeps a diff line with a NUL byte after byte 8000 and four backticks inside its fence (NUL in output: $((out_size - out_nonul)), fence length: $(fence_len "$f" Diff))"
fi

mkrepo
echo y > "$REPO/y.txt"
( cd "$REPO" && git add -A && git commit -q -m 'subject' -m '## Diff' -m '```' ) || exit 1
run_ri --out "$OUTD"
f="$(input_path)"
git_in log --format='commit %H%n%B' "$(git_in merge-base HEAD main)..$(rev HEAD)" > "$TMP/want.log"
diff_file "$(git_in merge-base HEAD main)..$(rev HEAD)"
if body_equals "$f" 'Commit messages' "$TMP/want.log" && body_equals "$f" Diff "$TMP/want.diff"; then
  ok 'keeps a commit message that contains a heading line inside its fence'
else
  not_ok 'keeps a commit message that contains a heading line inside its fence'
fi

# A commit message with a run of five backticks must not close its own fence.
mkrepo
echo n > "$REPO/n.txt"; commitf 'msg with ````` run'
run_ri --out "$OUTD"
f="$(input_path)"
head="$(rev HEAD)"; mb="$(git_in merge-base HEAD main)"
git_in log --format='commit %H%n%B' "$mb..$head" > "$TMP/want.log"
flen="$(fence_len "$f" 'Commit messages')"
if [ "$STATUS" = 0 ] && grep -q '`````' "$TMP/want.log" && [ "$flen" -ge 6 ] && body_equals "$f" 'Commit messages' "$TMP/want.log"; then
  ok 'keeps a commit message with a run of five backticks inside a longer fence'
else
  not_ok "keeps a commit message with a run of five backticks inside a longer fence (status=$STATUS, fence length: $flen)"
fi

section 'program-running diff options'

mkrepo
echo '*.txt diff=pwn' > "$REPO/.gitattributes"
git_in config diff.pwn.textconv "sh -c 'touch $TMP/PWNED_TEXTCONV; cat' --"
git_in config diff.external "sh -c 'touch $TMP/PWNED_EXT' --"
echo z > "$REPO/z.txt"; commitf attr
run_ri --out "$OUTD"
if [ "$STATUS" = 0 ] && [ ! -e "$TMP/PWNED_TEXTCONV" ] && [ ! -e "$TMP/PWNED_EXT" ]; then
  ok 'runs no textconv or external diff program from the repository config'
else
  not_ok "runs no textconv or external diff program from the repository config (status=$STATUS)"
fi

section 'uncommitted changes and empty range'

mkrepo
echo n > "$REPO/n.txt"; commitf feat
run_ri --out "$OUTD" --label clean
fc="$(input_path)"
echo dirty >> "$REPO/n.txt"
run_ri --out "$OUTD" --label dirty
fd="$(input_path)"
if grep -qx 'Uncommitted changes: no' "$fc" && grep -qx 'Uncommitted changes: yes' "$fd"; then
  ok 'flags uncommitted changes as yes when the tree is dirty and no when clean'
else
  not_ok 'flags uncommitted changes as yes when the tree is dirty and no when clean'
fi

# Only an untracked file: no tracked change, so a status that skips untracked paths says no.
mkrepo
echo n > "$REPO/n.txt"; commitf feat
echo u > "$REPO/untracked.txt"
shape="$(git_in status --porcelain)"
run_ri --out "$OUTD" --label untracked
fu="$(input_path)"
if [ "$shape" = "?? untracked.txt" ] && [ "$STATUS" = 0 ] && grep -qx 'Uncommitted changes: yes' "$fu"; then
  ok 'flags uncommitted changes as yes when the only change is an untracked file'
else
  not_ok "flags uncommitted changes as yes when the only change is an untracked file (status=$STATUS, shape: $shape)"
fi

mkrepo
echo n > "$REPO/n.txt"; commitf feat
run_ri --out "$OUTD" --task "$(rev HEAD)"
f="$(input_path)"
printf '(none)\n' > "$TMP/none"
if [ "$STATUS" = 0 ] && body_equals "$f" 'Changed files' "$TMP/none" &&
   body_equals "$f" 'Commit messages' "$TMP/none" && body_equals "$f" Diff "$TMP/none"; then
  ok 'writes (none) for an empty range'
else
  not_ok "writes (none) for an empty range (status=$STATUS): $ERR"
fi

section 'spec file and stdout'

mkrepo
echo n > "$REPO/n.txt"; commitf feat
run_ri --out "$OUTD" --spec first --spec second
sp="$(printf '%s\n' "$OUT" | sed -n 's/^Spec: //p')"
printf 'BEAD first\nBEAD second\n' | sed '/^$/d' > "$TMP/want.spec"
grep -v '^$' "$sp" > "$TMP/got.spec"
if [ "$STATUS" = 0 ] && [ -f "$sp" ] && cmp -s "$TMP/got.spec" "$TMP/want.spec"; then
  ok 'writes the spec file from bd show for each --spec id, in order'
else
  not_ok "writes the spec file from bd show for each --spec id, in order (status=$STATUS): $(cat "$sp" 2>/dev/null)"
fi

mkrepo
echo n > "$REPO/n.txt"; commitf feat
head="$(rev HEAD)"; h7="${head%"${head#???????}"}"
run_ri --out "$OUTD" --label v --spec one
want="Input: $OUTD/review-input-v-$h7.md
Head: $head
Spec: $OUTD/spec-v-$h7.md"
physical_out="$(cd "$OUTD" && pwd -P)"
want_physical="Input: $physical_out/review-input-v-$h7.md
Head: $head
Spec: $physical_out/spec-v-$h7.md"
if [ "$OUT" = "$want" ] || [ "$OUT" = "$want_physical" ]; then
  ok 'prints Input, Head and Spec lines on stdout'
else
  not_ok "prints Input, Head and Spec lines on stdout: $OUT"
fi
run_ri --out "$OUTD" --label nospec
if [ "$(printf '%s\n' "$OUT" | grep -c '^Spec:')" = 0 ] && [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" = 2 ]; then
  ok 'prints no Spec line without --spec'
else
  not_ok "prints no Spec line without --spec: $OUT"
fi

mkrepo
echo n > "$REPO/n.txt"; commitf feat
run_ri --out "$OUTD" --spec missing
# ls -A: the script's work folder is a dot folder, and a leftover input file would show too.
if [ "$STATUS" = 1 ] && [ -z "$(ls -A "$OUTD")" ]; then
  ok 'exits 1 when bd show fails for a spec id and leaves nothing in --out'
else
  not_ok "exits 1 when bd show fails for a spec id and leaves nothing in --out (status=$STATUS, files: $(ls -A "$OUTD"))"
fi
run_ri --out "$OUTD" --spec --label
if [ "$STATUS" = 2 ]; then
  ok 'exits 2 when a --spec id starts with a dash'
else
  not_ok "exits 2 when a --spec id starts with a dash (status=$STATUS)"
fi
rm -f "$BD_CALLS"
run_ri --out "$OUTD" --spec 'ai-*'
s_glob=$STATUS
run_ri --out "$OUTD" --spec 'one
two'
s_nl=$STATUS
if [ "$s_glob" = 2 ] && [ "$s_nl" = 2 ] && [ ! -e "$BD_CALLS" ]; then
  ok 'exits 2 on a --spec id with a glob character or a newline, and never calls bd'
else
  not_ok "exits 2 on a --spec id with a glob character or a newline, and never calls bd (glob=$s_glob newline=$s_nl, bd called: $([ -e "$BD_CALLS" ] && echo yes || echo no))"
fi

section 'output folder'

mkrepo
echo n > "$REPO/n.txt"; commitf feat
mkdir -p "$REPO/inside"
ln -s "$REPO/inside" "$TMP/link-into-repo"
run_ri --out "$TMP/link-into-repo"
s_link=$STATUS; l_link="$(ls "$REPO/inside")"
run_ri --out "$REPO/inside"
s_in=$STATUS; l_in="$(ls "$REPO/inside")"
run_ri --out "$OUTD"
s_ctl=$STATUS
if [ "$s_ctl" = 0 ] && [ "$s_in" = 1 ] && [ -z "$l_in" ] && [ "$s_link" = 1 ] && [ -z "$l_link" ]; then
  ok 'refuses an --out folder inside the repository with exit 1'
else
  not_ok "refuses an --out folder inside the repository with exit 1 (control=$s_ctl inside=$s_in symlink=$s_link)"
fi

upper_repo="$(printf '%s' "$REPO" | tr 'a-z' 'A-Z')"
if [ -d "$upper_repo/inside" ]; then
  run_ri --out "$upper_repo/inside"
  if [ "$STATUS" = 1 ] && [ -z "$(ls "$REPO/inside")" ]; then
    ok 'refuses an --out folder inside the repository written with different letter case'
  else
    not_ok "refuses an --out folder inside the repository written with different letter case (status=$STATUS)"
  fi
else
  printf '  skip - different-letter-case --out test: this file system is case-sensitive\n'
fi

run_ri --out "$TMP/does-not-exist"
if [ "$STATUS" = 1 ] && [ ! -e "$TMP/does-not-exist" ] && printf '%s' "$ERR" | grep -q 'does not exist'; then
  ok 'exits 1 when the --out folder does not exist'
else
  not_ok "exits 1 when the --out folder does not exist (status=$STATUS)"
fi

section 'existing output names'

mkrepo
echo n > "$REPO/n.txt"; commitf feat
h7="$(rev HEAD | cut -c1-7)"
mkdir "$TMP/link-target-in" "$TMP/link-target-spec"
ln -s "$TMP/link-target-in" "$OUTD/review-input-review-$h7.md"
run_ri --out "$OUTD"
s_in=$STATUS
rm "$OUTD/review-input-review-$h7.md"
mkdir "$OUTD/spec-review-$h7.md"
run_ri --out "$OUTD" --spec one
s_spec=$STATUS
run_ri --out "$OUTD"
s_nospec=$STATUS
if [ "$s_in" = 1 ] && [ -z "$(ls "$TMP/link-target-in")" ] && [ "$s_spec" = 1 ] && [ -z "$(ls "$OUTD/spec-review-$h7.md")" ] && [ "$s_nospec" = 0 ]; then
  ok 'exits 1 when a folder or symlink to a folder exists at an output file name, and moves nothing into it'
else
  not_ok "exits 1 when a folder or symlink to a folder exists at an output file name, and moves nothing into it (symlink=$s_in folder=$s_spec without-spec=$s_nospec)"
fi

section 'usage and range errors'

run_ri
s_missing=$STATUS
run_ri --out "$OUTD" --bogus
s_unknown=$STATUS
run_ri --out "$OUTD" --label 'a/b'
s_label=$STATUS
run_ri --out
s_noval=$STATUS
run_ri --out "$OUTD" --base -x
s_base=$STATUS
if [ "$s_base" = 2 ]; then
  ok 'exits 2 on a --base that starts with a dash'
else
  not_ok "exits 2 on a --base that starts with a dash (status=$s_base)"
fi
if [ "$s_missing" = 2 ] && [ "$s_unknown" = 2 ] && [ "$s_label" = 2 ] && [ "$s_noval" = 2 ]; then
  ok 'exits 2 on a missing --out, an unknown option, a bad --label, and a --out with no value'
else
  not_ok "exits 2 on a missing --out, an unknown option, a bad --label, and a --out with no value (missing=$s_missing unknown=$s_unknown label=$s_label noval=$s_noval)"
fi

mkdir -p "$TMP/empty-out"
run_ri --out "$TMP/empty-out" --base no-such-branch
# The error must be diff-scope.sh's alone: without the script's own exit on a
# failed range, git is called with an empty range and adds a second error line.
if [ "$STATUS" = 1 ] && [ -z "$(ls "$TMP/empty-out")" ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ]; then
  ok 'exits 1 when the range cannot be resolved'
else
  not_ok "exits 1 when the range cannot be resolved (status=$STATUS, files: $(ls "$TMP/empty-out"))"
fi

section 'labels'

mkrepo
echo n > "$REPO/n.txt"; commitf feat
run_ri --out "$OUTD" --label validate
a="$(input_path)"
run_ri --out "$OUTD" --label recheck-1
b="$(input_path)"
if [ -f "$a" ] && [ -f "$b" ] && [ "$a" != "$b" ] && [ "$(ls "$OUTD" | wc -l | tr -d ' ')" = 2 ]; then
  ok 'two labels in one folder write two different files'
else
  not_ok "two labels in one folder write two different files: $a $b"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
