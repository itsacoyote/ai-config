#!/usr/bin/env bash
# review-input-test.sh — self-contained test suite for claude/references/review-input.sh
#
# The script writes untrusted diff text and commit messages inside code fences.
# The defect to prevent is content that closes its own fence, so the fence tests
# parse the written file the way a markdown reader does (headings count only
# outside a fence) and compare each section body byte for byte with what git
# prints. A fixed three-backtick fence, or a fence scan that misses an invalid
# byte, makes that comparison fail.
#
# Each guard was mutation-tested: delete the guard, see the named test fail,
# restore. Guards: fence length (keeps a diff that contains a run of four
# backticks), LC_ALL=C scan (keeps a diff line with an invalid UTF-8 byte),
# --no-ext-diff/--no-textconv (keeps a diff that runs no configured program),
# inside-repository refusal, label and spec-id validation, bd failure.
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
[ "$2" = missing ] && exit 1
printf 'BEAD %s\n' "$2"
EOF
chmod +x "$TMP/bin/bd"
export PATH="$TMP/bin:$PATH"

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
if [ "$STATUS" = 1 ]; then
  ok 'exits 1 when bd show fails for a spec id'
else
  not_ok "exits 1 when bd show fails for a spec id (status=$STATUS)"
fi
run_ri --out "$OUTD" --spec --label
if [ "$STATUS" = 2 ]; then
  ok 'exits 2 when a --spec id starts with a dash'
else
  not_ok "exits 2 when a --spec id starts with a dash (status=$STATUS)"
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

run_ri --out "$TMP/does-not-exist"
if [ "$STATUS" = 1 ] && [ ! -e "$TMP/does-not-exist" ] && printf '%s' "$ERR" | grep -q 'does not exist'; then
  ok 'exits 1 when the --out folder does not exist'
else
  not_ok "exits 1 when the --out folder does not exist (status=$STATUS)"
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
if [ "$s_missing" = 2 ] && [ "$s_unknown" = 2 ] && [ "$s_label" = 2 ] && [ "$s_noval" = 2 ]; then
  ok 'exits 2 on a missing --out and on an unknown option'
else
  not_ok "exits 2 on a missing --out and on an unknown option (missing=$s_missing unknown=$s_unknown label=$s_label noval=$s_noval)"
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
