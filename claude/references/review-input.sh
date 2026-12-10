#!/bin/sh
# review-input.sh — write the review input file (and optional spec file) for a review spawn.
#
# See "Writing the review input file (caller side)" in claude/references/diff-scope.md. The range comes from diff-scope.sh
# (same folder); this script holds no range logic. Run it from inside the repository.
#
# Usage:  review-input.sh --out <dir> [--label <name>] [--task [<base-sha>]]
#                         [--base <branch>] [--spec <bead-id>]...
#         (--base applies to branch mode only; with --task it is ignored)
# Writes: <dir>/review-input-<label>-<head7>.md
#         <dir>/spec-<label>-<head7>.md          (only with --spec)
# Stdout: Input: <path>, Head: <full sha>, Spec: <path> (only with --spec)
# Exit:   0 ok; 1 cannot resolve the range or cannot write; 2 usage.

set -u

here="$(cd "$(dirname "$0")" && pwd)" || exit 1

usage() { printf 'error: %s\n' "$1" >&2; exit 2; }

out=""
label="review"
mode=branch
task_base=""
base_override=""
specs=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out)   [ $# -ge 2 ] || usage "--out needs a folder"; out="$2"; shift 2 ;;
    --label) [ $# -ge 2 ] || usage "--label needs a name"; label="$2"; shift 2 ;;
    --base)  [ $# -ge 2 ] || usage "--base needs a branch"; base_override="$2"; shift 2 ;;
    --spec)  [ $# -ge 2 ] || usage "--spec needs a bead id"
             case "$2" in
               '' | -* | *[!A-Za-z0-9._-]*) usage "--spec id may use only letters, digits, dot, underscore and dash, and must not start with a dash" ;;
             esac
             specs="$specs
$2"
             shift 2 ;;
    --task)
      mode=task
      if [ $# -ge 2 ] && [ "${2#-}" = "$2" ]; then task_base="$2"; shift 2; else shift; fi
      ;;
    *) usage "unknown argument: $1" ;;
  esac
done

[ -n "$out" ] || usage "--out is required"
case "$base_override" in -*) usage "--base must not start with a dash" ;; esac
# The label is part of a file name.
case "$label" in
  '' | *[!A-Za-z0-9._-]*) usage "--label may use only letters, digits, dot, underscore and dash" ;;
esac

top="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "error: not a git repository" >&2; exit 1; }
top="$(cd "$top" && pwd -P)" || exit 1
outdir="$(cd "$out" 2>/dev/null && pwd -P)" || { echo "error: --out folder does not exist: $out" >&2; exit 1; }

# Compares folder identity, not path text: on a case-insensitive file system the
# same folder can be spelled with different letter case.
d="$outdir"
while :; do
  [ ! "$d" -ef "$top" ] || { echo "error: --out folder is inside the repository: $outdir" >&2; exit 1; }
  parent="$(dirname "$d")"
  [ "$parent" != "$d" ] || break
  d="$parent"
done

if [ "$mode" = task ]; then
  if [ -n "$task_base" ]; then set -- --task "$task_base"; else set -- --task; fi
else
  set --
fi
[ -z "$base_override" ] || set -- "$@" --base "$base_override"

range="$(sh "$here/diff-scope.sh" "$@" --range)" || exit 1
head="${range#*..}"
h7="$(printf '%s' "$head" | cut -c1-7)"

input_file="$outdir/review-input-$label-$h7.md"
spec_file=""
[ -z "$specs" ] || spec_file="$outdir/spec-$label-$h7.md"
# BSD mv moves a file into a folder that already has the target name; -d also
# follows a symlink to a folder.
refuse_folder_at() {
  [ ! -d "$1" ] || { echo "error: a folder exists at $1" >&2; exit 1; }
}
refuse_folder_at "$input_file"
[ -z "$spec_file" ] || refuse_folder_at "$spec_file"

work="$(mktemp -d "$outdir/.review-input.XXXXXX")" || { echo "error: cannot write to $outdir" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

git -c core.quotePath=false diff --name-status "$range" > "$work/files" || exit 1
git log --format='commit %H%n%B' "$range" > "$work/log" || exit 1
git diff --no-ext-diff --no-textconv --no-color "$range" > "$work/diff" || exit 1
dirty="$(git status --porcelain)" || exit 1
if [ -n "$dirty" ]; then uncommitted=yes; else uncommitted=no; fi

# Prints a backtick run longer than the longest run in $1, at least three.
# LC_ALL=C: a UTF-8 scan misses a backtick run on a line with an invalid byte.
fence_for() {
  longest="$(LC_ALL=C awk '{
    s = $0
    while (match(s, /`+/)) {
      if (RLENGTH > m) m = RLENGTH
      s = substr(s, RSTART + RLENGTH)
    }
  } END { print m + 0 }' "$1")" || return 1
  case "$longest" in '' | *[!0-9]*) return 1 ;; esac
  len=$((longest + 1))
  [ "$len" -ge 3 ] || len=3
  printf '%*s' "$len" '' | tr ' ' '`'
}

# Appends heading, fence, content ("(none)" when empty), fence to the input file.
# NUL bytes become "?" first: awk stops each line at a NUL, so a backtick run
# after one would not be counted and the content could close its own fence.
emit_section() {
  [ -s "$1" ] || printf '(none)\n' > "$1"
  LC_ALL=C tr '\000' '?' < "$1" > "$1.clean" && mv "$1.clean" "$1" || { echo "error: cannot clean $2" >&2; exit 1; }
  fence="$(fence_for "$1")" || { echo "error: cannot size the fence for $2" >&2; exit 1; }
  {
    printf '\n## %s\n%s\n' "$2" "$fence"
    cat "$1"
    [ -z "$(tail -c 1 "$1")" ] || printf '\n'
    printf '%s\n' "$fence"
  } >> "$work/input"
}

printf '# Review input\n\nRange: %s\nHead: %s\nUncommitted changes: %s\n' "$range" "$head" "$uncommitted" > "$work/input"
emit_section "$work/files" "Changed files"
emit_section "$work/log" "Commit messages"
emit_section "$work/diff" "Diff"

if [ -n "$specs" ]; then
  : > "$work/spec"
  old_ifs="$IFS"
  IFS='
'
  for id in $specs; do
    [ -n "$id" ] || continue
    bd show "$id" >> "$work/spec" || { echo "error: bd show $id failed" >&2; exit 1; }
    printf '\n' >> "$work/spec"
  done
  IFS="$old_ifs"
fi

mv "$work/input" "$input_file" || { echo "error: cannot write $input_file" >&2; exit 1; }

[ -z "$spec_file" ] || mv "$work/spec" "$spec_file" || { echo "error: cannot write $spec_file" >&2; exit 1; }
printf 'Input: %s\nHead: %s\n' "$input_file" "$head"
[ -z "$spec_file" ] || printf 'Spec: %s\n' "$spec_file"
