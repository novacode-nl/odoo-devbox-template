#!/usr/bin/env bash
# Report or merge the template's changes to .vscode/launch.json.
#
# `copier update` leaves the project's launch.json alone and only updates
# launch.json.example. Because the project commits both, git still has the
# example from before the update: the base of a three-way merge that keeps the
# project's own changes.
#
#   scripts/launch-json.sh                 report template changes that
#                                          launch.json doesn't have yet
#   scripts/launch-json.sh --merge         merge them into launch.json
#   scripts/launch-json.sh [--merge] <ref> compare with the example at a commit
#                                          or tag, e.g. after skipping updates
#
# Without <ref> the base is the committed example, or, when the update is
# already committed, the example before its last change.
set -euo pipefail

cd "$(dirname "$0")/.."
LAUNCH=.vscode/launch.json
EXAMPLE=.vscode/launch.json.example

MERGE=0
REF=""
for arg in "$@"; do
  case "$arg" in
    --merge) MERGE=1 ;;
    -h|--help)
      awk 'NR > 1 && !/^#/ {exit} NR > 1 {sub(/^# ?/, ""); print}' scripts/launch-json.sh
      exit 0 ;;
    -*) echo "[launch-json] Unknown option: $arg" >&2; exit 2 ;;
    *) REF="$arg" ;;
  esac
done

for file in "$LAUNCH" "$EXAMPLE"; do
  if [ ! -f "$file" ]; then
    echo "[launch-json] $file not found: run copier update --skip-answered first." >&2
    exit 1
  fi
done

if cmp -s "$LAUNCH" "$EXAMPLE"; then
  echo "[launch-json] Up to date: launch.json is the same as the template's."
  exit 0
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/launch-json.XXXXXX")"
touch "$tmp/base" "$tmp/merged"
trap 'rm "$tmp/base" "$tmp/merged"; rmdir "$tmp"' EXIT

# --- Base: the example from before the update ---
if [ -n "$REF" ]; then
  if ! git show "$REF:./$EXAMPLE" > "$tmp/base" 2>/dev/null; then
    echo "[launch-json] No $EXAMPLE at '$REF'." >&2
    exit 1
  fi
elif ! git show "HEAD:./$EXAMPLE" > "$tmp/base" 2>/dev/null; then
  echo "[launch-json] $EXAMPLE isn't committed yet, so there is no earlier version to merge from."
  echo "Differences between your launch.json (-) and the template's (+):"
  diff -u "$LAUNCH" "$EXAMPLE" || true
  echo
  echo "[launch-json] Copy what you want by hand, then commit both files: the next update can be merged."
  exit 0
else
  REF=HEAD
  if cmp -s "$tmp/base" "$EXAMPLE"; then
    REF="$(git log -2 --format=%h -- "$EXAMPLE" | sed -n 2p)"
    if [ -z "$REF" ]; then
      echo "[launch-json] The template's launch.json hasn't changed since it was added to this project."
      echo "Compare yours with it: diff $LAUNCH $EXAMPLE"
      exit 0
    fi
    git show "$REF:./$EXAMPLE" > "$tmp/base"
  fi
fi

# --- Three-way merge, into a temporary file ---
conflicts=0
git merge-file -p -L "launch.json (yours)" -L "template before" -L "template now" \
  "$LAUNCH" "$tmp/base" "$EXAMPLE" > "$tmp/merged" || conflicts=$?
if [ "$conflicts" -gt 127 ]; then
  echo "[launch-json] git merge-file failed." >&2
  exit 1
fi

if cmp -s "$tmp/merged" "$LAUNCH"; then
  echo "[launch-json] Up to date: launch.json has every template change since $REF."
  exit 0
fi

if [ "$MERGE" -eq 0 ]; then
  echo "[launch-json] The template changed launch.json since $REF, and yours doesn't have all of it:"
  diff -u -L "template before" -L "template now" "$tmp/base" "$EXAMPLE" || true
  echo
  if [ "$conflicts" -gt 0 ]; then
    echo "[launch-json] Conflicts with your own changes: $conflicts. The rest merges by itself."
  fi
  echo "[launch-json] Merge into launch.json: devbox run launch-merge"
  exit 0
fi

# Only over a committed launch.json, so git can always bring yours back.
if ! git ls-files --error-unmatch "$LAUNCH" >/dev/null 2>&1 || ! git diff --quiet HEAD -- "$LAUNCH"; then
  echo "[launch-json] launch.json has uncommitted changes: commit it first, then merge." >&2
  exit 1
fi
cat "$tmp/merged" > "$LAUNCH"
if [ "$conflicts" -gt 0 ]; then
  echo "[launch-json] Merged with $conflicts conflict(s): resolve the <<<<<<< markers in $LAUNCH, then commit." >&2
  exit 1
fi
echo "[launch-json] Merged. Review with: git diff $LAUNCH"
