#!/usr/bin/env bash
# Scan addons repositories for security issues with Semgrep, as their CI
# does: runs each repository's own .semgrep/run.sh (its rules, ignores and
# Semgrep version). Generic: a repository opts in by shipping .semgrep/run.sh
# and .semgrep/VERSION; the devbox itself has no rules.
#
#   scripts/semgrep.sh             every such repository in addons/ and
#                                  external-addons/
#   scripts/semgrep.sh path ...    only these paths, of one repository (e.g.
#                                  one module, or the current file from the
#                                  VS Code task)
#
# A repository is the nearest folder up from a path that has .semgrep/run.sh:
# a clone, a submodule or a subtree alike.
#
# Semgrep gets a virtualenv of its own, .venv-semgrep, at the version in the
# repository's .semgrep/VERSION (created or updated on first use): not in
# .venv, where its pinned libraries could change Odoo's.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE="$(cd "${HERE}/.." && pwd)"
cd "${WORKSPACE}"

# No paths: every repository that opts in, one by one.
if [ $# -eq 0 ]; then
  status=0
  found=0
  for run in addons/*/.semgrep/run.sh external-addons/*/.semgrep/run.sh; do
    [ -x "${run}" ] || continue
    found=1
    repo="$(dirname "$(dirname "${run}")")"
    echo "######## ${repo}"
    bash "${HERE}/semgrep.sh" "${repo}" || status=$?
  done
  if [ "${found}" -eq 0 ]; then
    echo "No repository in addons/ or external-addons/ ships .semgrep/run.sh." >&2
    exit 2
  fi
  exit "${status}"
fi

# Absolute path, for a file or a folder.
absolute() {
  if [ -d "$1" ]; then
    (cd "$1" && pwd)
  else
    echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
  fi
}

# The repository of the first path: the nearest folder up with .semgrep/run.sh.
first="$(absolute "$1")"
REPO="${first}"
[ -d "${REPO}" ] || REPO="$(dirname "${REPO}")"
while [ ! -x "${REPO}/.semgrep/run.sh" ]; do
  if [ "${REPO}" = "/" ] || [ "${REPO}" = "${WORKSPACE}" ]; then
    echo "No .semgrep/run.sh for $1: its repository doesn't opt in to Semgrep." >&2
    exit 2
  fi
  REPO="$(dirname "${REPO}")"
done

# Semgrep at the repository's version.
VERSION="$(cat "${REPO}/.semgrep/VERSION")"
VENV="${WORKSPACE}/.venv-semgrep"
SEMGREP="${VENV}/bin/semgrep"
if [ ! -x "${SEMGREP}" ] || [ "$("${SEMGREP}" --version 2>/dev/null)" != "${VERSION}" ]; then
  echo "Installing Semgrep ${VERSION} in .venv-semgrep..."
  PYTHON_BIN="$(bash "${HERE}/python-bin.sh")"
  [ -d "${VENV}" ] || "${PYTHON_BIN}" -m venv "${VENV}"
  "${VENV}/bin/pip" install --quiet --upgrade pip
  "${VENV}/bin/pip" install --quiet "semgrep==${VERSION}"
fi

# The whole repository, or the given paths in it (absolute: run.sh works from
# the repository's root).
paths=()
for path in "$@"; do
  abs="$(absolute "${path}")"
  if [ "${abs}" != "${REPO}" ]; then
    paths+=("${abs}")
  fi
done

SEMGREP="${SEMGREP}" "${REPO}/.semgrep/run.sh" ${paths[@]+"${paths[@]}"}
