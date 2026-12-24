#!/usr/bin/env bash
# Report or merge the template's changes to .vscode/launch.json and tasks.json.
#
# `copier update` leaves these two files of the project alone and only updates
# launch.json.example and tasks.json.example. Because the project commits them
# all, git still has the examples from before the update: the base of a
# three-way merge that keeps the project's own changes.
#
#   scripts/vscode-json.sh                 report template changes that the
#                                          project's files don't have yet
#   scripts/vscode-json.sh --merge         merge them into the project's files
#   scripts/vscode-json.sh [--merge] <ref> compare with the examples at a commit
#                                          or tag, e.g. after skipping updates
#
# Without <ref> the base is the committed example, or, when the update is
# already committed, the example before its last change.
set -euo pipefail

cd "$(dirname "$0")/.."

MERGE=0
BASE_REF=""
for arg in "$@"; do
  case "$arg" in
    --merge) MERGE=1 ;;
    -h|--help)
      awk 'NR > 1 && !/^#/ {exit} NR > 1 {sub(/^# ?/, ""); print}' scripts/vscode-json.sh
      exit 0 ;;
    -*) echo "[vscode-json] Unknown option: $arg" >&2; exit 2 ;;
    *) BASE_REF="$arg" ;;
  esac
done

tmp="$(mktemp -d "${TMPDIR:-/tmp}/vscode-json.XXXXXX")"
touch "$tmp/base" "$tmp/merged"
trap 'rm "$tmp/base" "$tmp/merged"; rmdir "$tmp"' EXIT

# Report or merge one file. Returns 1 when it needs attention: an error, or a
# merge that left conflicts.
process() {
  local name="$1" file=".vscode/$1" example=".vscode/$1.example"
  local ref="$BASE_REF" conflicts=0 path

  for path in "$file" "$example"; do
    if [ ! -f "$path" ]; then
      echo "[$name] $path not found: run copier update --skip-answered first." >&2
      return 1
    fi
  done

  if cmp -s "$file" "$example"; then
    echo "[$name] Up to date: the same as the template's."
    return 0
  fi

  # --- Base: the example from before the update ---
  if [ -n "$ref" ]; then
    if ! git show "$ref:./$example" > "$tmp/base" 2>/dev/null; then
      echo "[$name] No $example at '$ref'." >&2
      return 1
    fi
  elif ! git show "HEAD:./$example" > "$tmp/base" 2>/dev/null; then
    echo "[$name] $example isn't committed yet, so there is no earlier version to merge from."
    echo "Differences between yours (-) and the template's (+):"
    diff -u "$file" "$example" || true
    echo
    echo "[$name] Copy what you want by hand, then commit both files: the next update can be merged."
    return 0
  else
    ref=HEAD
    if cmp -s "$tmp/base" "$example"; then
      ref="$(git log -2 --format=%h -- "$example" | sed -n 2p)"
      if [ -z "$ref" ]; then
        echo "[$name] The template's version hasn't changed since it was added to this project."
        echo "Compare yours with it: diff $file $example"
        return 0
      fi
      git show "$ref:./$example" > "$tmp/base" || return 1
    fi
  fi

  # --- Three-way merge, into a temporary file ---
  git merge-file -p -L "$name (yours)" -L "template before" -L "template now" \
    "$file" "$tmp/base" "$example" > "$tmp/merged" || conflicts=$?
  if [ "$conflicts" -gt 127 ]; then
    echo "[$name] git merge-file failed." >&2
    return 1
  fi

  if cmp -s "$tmp/merged" "$file"; then
    echo "[$name] Up to date: yours has every template change since $ref."
    return 0
  fi

  if [ "$MERGE" -eq 0 ]; then
    echo "[$name] The template changed it since $ref, and yours doesn't have all of it:"
    diff -u -L "template before" -L "template now" "$tmp/base" "$example" || true
    echo
    if [ "$conflicts" -gt 0 ]; then
      echo "[$name] Conflicts with your own changes: $conflicts. The rest merges by itself."
    fi
    echo "[$name] Merge into $file: devbox run vscode-merge"
    return 0
  fi

  # Only over a committed file, so git can always bring yours back.
  if ! git ls-files --error-unmatch "$file" >/dev/null 2>&1 || ! git diff --quiet HEAD -- "$file"; then
    echo "[$name] Not merged: $file has uncommitted changes. Commit it first, then merge." >&2
    return 1
  fi
  cat "$tmp/merged" > "$file" || return 1
  if [ "$conflicts" -gt 0 ]; then
    echo "[$name] Merged with $conflicts conflict(s): resolve the <<<<<<< markers in $file, then commit." >&2
    return 1
  fi
  echo "[$name] Merged. Review with: git diff $file"
}

status=0
for name in launch.json tasks.json; do
  process "$name" || status=1
done
exit "$status"
