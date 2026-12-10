#!/usr/bin/env bash
# Remove the files git ignores (__pycache__, .DS_Store, build output, ...) from
# the addons repositories, with `git clean -dX`: only what a .gitignore
# ignores, never untracked work that isn't ignored. A preview unless --force.
#
#   scripts/clean-ignored.sh                   preview, every repository in
#                                              addons/ and external-addons/
#   scripts/clean-ignored.sh --force           delete what the preview lists
#   scripts/clean-ignored.sh [--force] dir ... only these folders
#
# A folder is cleaned only when that is safe to scope:
# - its own git repository (a clone or a submodule): the whole repository;
# - a subtree in addons/, part of this workspace's repository: that folder.
# Anything else is skipped, e.g. a plain copy in external-addons/: the
# workspace ignores external-addons/, so `git clean -X` would delete it whole.
# The workspace itself (.venv, odoo.conf, odoo-data, ...) is never cleaned.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE="$(cd "${HERE}/.." && pwd)"
cd "${WORKSPACE}"

MODE=-n
if [ "${1:-}" = "--force" ]; then
  MODE=-f
  shift
fi

if [ $# -eq 0 ]; then
  set --
  for dir in addons/*/ external-addons/*/; do
    [ -d "${dir}" ] && set -- "$@" "${dir%/}"
  done
fi
if [ $# -eq 0 ]; then
  echo "No folders in addons/ or external-addons/."
  exit 0
fi

cleaned=0
for dir in "$@"; do
  if [ ! -d "${dir}" ]; then
    echo "-- ${dir}: not a folder, skipped" >&2
    continue
  fi
  abs="$(cd "${dir}" && pwd -P)"
  top="$(git -C "${abs}" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -z "${top}" ]; then
    echo "-- ${dir}: not in a git repository, skipped"
    continue
  fi
  top="$(cd "${top}" && pwd -P)"
  if [ "${top}" = "${abs}" ]; then
    : # its own repository: a clone or a submodule
  elif [ "${top}" = "$(pwd -P)" ] \
      && [[ "${abs}" == "$(pwd -P)/addons/"* ]] \
      && ! git check-ignore -q "${abs}"; then
    : # a subtree, tracked by the workspace's repository
  else
    echo "-- ${dir}: not its own repository nor a tracked subtree, skipped"
    continue
  fi

  output="$(git -C "${abs}" clean -d -X "${MODE}" -- . )"
  if [ -n "${output}" ]; then
    echo "== ${dir}"
    echo "${output}" | sed 's/^/   /'
    cleaned=1
  fi
done

if [ "${cleaned}" -eq 0 ]; then
  echo "Nothing ignored to clean."
elif [ "${MODE}" = "-n" ]; then
  echo
  echo "Preview only. Delete these with: devbox run bash scripts/clean-ignored.sh --force"
fi
