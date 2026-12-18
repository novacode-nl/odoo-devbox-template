#!/usr/bin/env bash
# Package Odoo modules in one zip file to deliver, with
# `git archive`: only what is committed goes in. Ignored files (__pycache__,
# .DS_Store, .claude/, ...) and untracked or uncommitted work can't, so the
# working copy needs no cleaning first, and every package is a commit you can
# find again.
#
#   scripts/package-modules.sh               asks: the repository (from a
#                                            list), its modules and a label
#   scripts/package-modules.sh path ...      each path: a module, a file in
#                                            one, or a repository (all its
#                                            modules)
#   --modules formio,formio_ai               only these modules of the
#                                            repository given as path
#   --label "Acme Ltd"                       a label in front of the file
#                                            name, e.g. a client or project
#                                            (optional)
#   --ref <ref>                              a tag, branch or commit instead
#                                            of HEAD
#
# Writes dist/[<label>-]<module>-<version>-<yyyymmdd-hhmm>.zip, named after
# the first module: the manifest's version at the ref (with the workspace's
# Odoo series in front when it lacks one, as Odoo shows it) and the date and
# time of that commit, so the same commit always gives the same name. Each
# module is a folder at the top of the zip, as Odoo installs it; the output
# lists every module with its version.
#
# A file that is committed but must not be delivered (an internal note, a
# design source) is left out by marking it `export-ignore` in a .gitattributes
# file in the module's folder, e.g. a line `doc/internal.md export-ignore`.
# It stays committed: only the package leaves it out.
#
# A module with uncommitted changes is still packaged, from the ref, with a
# warning: commit first if those changes belong in it. A repository's modules
# marked 'installable': False are skipped, unless named in --modules. A path
# or module name that can't be found stops it: nothing is packaged.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE="$(cd "${HERE}/.." && pwd)"
DIST="${WORKSPACE}/dist"
cd "${WORKSPACE}"

# The prompts complete names with Tab (read -e), which needs a bash with
# readline. Inside devbox the first bash on the PATH is Nix's plain bash,
# built without it: restart once with the first bash that has it (e.g.
# /bin/bash), when the prompts will be shown.
if [ $# -eq 0 ] && [ -t 0 ] && [ -z "${PACKAGE_MODULES_REEXEC:-}" ] \
    && ! set -o | grep -q '^emacs'; then
  # The candidates come in on fd 3: stdin must stay the terminal.
  while IFS= read -r candidate <&3; do
    if "${candidate}" -c 'set -o' 2>/dev/null | grep -q '^emacs'; then
      PACKAGE_MODULES_REEXEC=1 exec "${candidate}" "$0" 3<&-
    fi
  done 3< <(type -ap bash; echo /bin/bash)
fi

usage() {
  sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
}

REF=HEAD
MODULES=""
LABEL=""
PATHS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --ref) REF="${2:?--ref needs a tag, branch or commit}"; shift 2 ;;
    --modules) MODULES="${2-}"; shift 2 ;;
    --label) LABEL="${2-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) PATHS+=("$1"); shift ;;
  esac
done
MODULES="${MODULES// /}"

# The Odoo series of this workspace (e.g. 20.0), from odoo/odoo/release.py:
# a manifest version without it ("6.0") gets it in front, as Odoo does.
SERIES="$(sed -nE 's/^version_info = \(([0-9]+), *([0-9]+).*/\1.\2/p' odoo/odoo/release.py 2>/dev/null || true)"
full_version() {  # version
  if [ -n "${SERIES}" ] && [[ "$1" != "${SERIES}."* ]]; then
    echo "${SERIES}.$1"
  else
    echo "$1"
  fi
}

# A key of the manifest at the ref ("" when absent), read with Python's ast:
# a manifest is a Python literal.
manifest_value() {  # top relpath key
  git -C "$1" show "${REF}:$2/__manifest__.py" | python3 -c '
import ast, sys
print(ast.literal_eval(sys.stdin.read()).get(sys.argv[1], ""))' "$3"
}

# The modules directly in a folder of a repository, at the ref: relpaths.
modules_in() {  # top base ("" or "folder/")
  git -C "$1" ls-tree -r --full-tree --name-only "${REF}" \
    | sed -nE "s#^($2[^/]+)/__manifest__\.py\$#\1#p"
}

# ---------------------------------------------------------------- prompts
if [ ${#PATHS[@]} -eq 0 ]; then
  if [ ! -t 0 ]; then
    usage
    exit 2
  fi
  repos=()
  for dir in addons/*/ external-addons/*/; do
    [ -d "${dir}" ] || continue
    dir="${dir%/}"
    abs="$(cd "${dir}" && pwd -P)"
    top="$(git -C "${abs}" rev-parse --show-toplevel 2>/dev/null || true)"
    [ -n "${top}" ] || continue
    top="$(cd "${top}" && pwd -P)"
    if [ "${top}" = "${abs}" ] || [ -n "$(modules_in "${top}" "${abs#"${top}"/}/" 2>/dev/null)" ]; then
      repos+=("${dir}")
    fi
  done
  if [ ${#repos[@]} -eq 0 ]; then
    echo "No repository with modules in addons/ or external-addons/." >&2
    exit 2
  fi
  echo "Repositories:"
  for i in "${!repos[@]}"; do
    branch="$(git -C "${repos[$i]}" branch --show-current 2>/dev/null || true)"
    printf '  %2d) %s%s\n' "$((i + 1))" "${repos[$i]}" "${branch:+  (${branch})}"
  done
  read -erp "Repository (number or path): " answer
  if [[ "${answer}" =~ ^[0-9]+$ ]] && [ "${answer}" -ge 1 ] && [ "${answer}" -le ${#repos[@]} ]; then
    repo="${repos[$((answer - 1))]}"
  else
    repo="${answer}"
  fi
  [ -d "${repo}" ] || { echo "Not a folder: ${repo}" >&2; exit 2; }

  abs="$(cd "${repo}" && pwd -P)"
  top="$(cd "$(git -C "${abs}" rev-parse --show-toplevel)" && pwd -P)"
  base=""
  [ "${abs}" != "${top}" ] && base="${abs#"${top}"/}/"
  echo "Modules at ${REF}:"
  names=()
  while IFS= read -r rel; do
    names+=("$(basename "${rel}")")
    note=""
    [ "$(manifest_value "${top}" "${rel}" installable)" = "False" ] && note="  (not installable)"
    printf '  %2d) %-34s %s%s\n' "${#names[@]}" "${names[${#names[@]}-1]}" \
      "$(full_version "$(manifest_value "${top}" "${rel}" version)")" "${note}"
  done < <(modules_in "${top}" "${base}")
  # Numbers, ranges (3-5) or names, with Tab completing a name: read -e
  # completes file names, and in the repository's folder those are the
  # modules. Separated by spaces only: readline starts a word after a space,
  # not after a comma.
  pushd "${abs}" >/dev/null
  echo "Type the modules, separated by spaces:"
  echo "  numbers  1 2 4"
  echo "  ranges   3-5        (mixed: 1 3-5 7)"
  echo "  names    formio formio_ai   (Tab completes a name; twice lists the choices)"
  echo "Empty: all modules."
  read -erp "Modules: " answer
  popd >/dev/null
  if [[ "${answer}" == *,* ]]; then
    echo "Separate them with spaces, not commas." >&2
    exit 2
  fi
  MODULES=""
  read -ra items <<< "${answer}"
  for item in ${items[@]+"${items[@]}"}; do
    item="${item%/}"
    if [[ "${item}" =~ ^([0-9]+)(-([0-9]+))?$ ]]; then
      from="${BASH_REMATCH[1]}"
      to="${BASH_REMATCH[3]:-${from}}"
      for ((n = from; n <= to; n++)); do
        if [ "${n}" -ge 1 ] && [ "${n}" -le ${#names[@]} ]; then
          MODULES+="${names[$((n - 1))]},"
        else
          echo "No module number ${n}." >&2
          exit 2
        fi
      done
    else
      MODULES+="${item},"
    fi
  done
  MODULES="${MODULES%,}"
  [ -n "${answer// /}" ] && echo "Chosen: ${MODULES//,/, }"
  read -rp "Label in front of the file name, e.g. a client or project (optional): " LABEL
  PATHS=("${repo}")
fi

# ------------------------------------------------- the modules to package
TOPS=()   # per module: its repository
RELS=()   # per module: its path in the repository
add() {  # top rel
  local i
  for i in "${!RELS[@]}"; do
    [ "${TOPS[$i]}" = "$1" ] && [ "${RELS[$i]}" = "$2" ] && return
  done
  TOPS+=("$1")
  RELS+=("$2")
}

status=0
for path in "${PATHS[@]}"; do
  if [ ! -e "${path}" ]; then
    echo "-- ${path}: not found, skipped" >&2
    status=1
    continue
  fi
  dir="$(cd "$([ -d "${path}" ] && echo "${path}" || dirname "${path}")" && pwd -P)"
  top="$(git -C "${dir}" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -z "${top}" ]; then
    echo "-- ${path}: not in a git repository, skipped (only committed files are packaged)" >&2
    status=1
    continue
  fi
  top="$(cd "${top}" && pwd -P)"
  if ! git -C "${top}" rev-parse --verify -q "${REF}^{commit}" >/dev/null; then
    echo "-- ${path}: no ${REF} in its repository, skipped" >&2
    status=1
    continue
  fi

  # A module: the nearest folder up with a __manifest__.py.
  module="${dir}"
  while [ ! -f "${module}/__manifest__.py" ] && [ "${module}" != "${top}" ]; do
    module="$(dirname "${module}")"
  done
  if [ -f "${module}/__manifest__.py" ]; then
    rel="${module#"${top}"/}"
    if git -C "${top}" cat-file -e "${REF}:${rel}/__manifest__.py" 2>/dev/null; then
      add "${top}" "${rel}"
    else
      echo "-- ${rel}: not committed at ${REF}, skipped" >&2
      status=1
    fi
    continue
  fi

  # A repository (or a folder in one): the modules named, or all of them.
  base=""
  [ "${dir}" != "${top}" ] && base="${dir#"${top}"/}/"
  if [ -n "${MODULES}" ]; then
    IFS=',' read -ra names <<< "${MODULES}"
    for name in "${names[@]}"; do
      [ -n "${name}" ] || continue
      if git -C "${top}" cat-file -e "${REF}:${base}${name}/__manifest__.py" 2>/dev/null; then
        add "${top}" "${base}${name}"
      else
        echo "-- ${name}: no such module in ${path} at ${REF}" >&2
        status=1
      fi
    done
    continue
  fi
  found=0
  while IFS= read -r rel; do
    found=1
    if [ "$(manifest_value "${top}" "${rel}" installable)" = "False" ]; then
      echo "-- $(basename "${rel}"): not installable, skipped"
      continue
    fi
    add "${top}" "${rel}"
  done < <(modules_in "${top}" "${base}")
  if [ "${found}" -eq 0 ]; then
    echo "-- ${path}: no module at ${REF}, skipped" >&2
    status=1
  fi
done

# A package gets delivered: a path or module name that went wrong (a typo)
# stops it, rather than leave a module out.
if [ "${status}" -ne 0 ] || [ ${#RELS[@]} -eq 0 ]; then
  echo "Nothing packaged." >&2
  exit 1
fi

# ------------------------------------------------------------ the package
mkdir -p "${DIST}"
work="$(mktemp -d "${DIST}/.package.XXXXXX")"
trap 'rm -rf "${work}"' EXIT

parts=()
for i in "${!RELS[@]}"; do
  top="${TOPS[$i]}"
  rel="${RELS[$i]}"
  name="$(basename "${rel}")"
  version="$(manifest_value "${top}" "${rel}" version)"
  if [ -z "${version}" ]; then
    echo "-- ${name}: no version in its manifest at ${REF}; nothing packaged" >&2
    exit 1
  fi
  version="$(full_version "${version}")"
  if [ -n "$(git -C "${top}" status --porcelain -- "${rel}")" ]; then
    echo "!! ${name}: has uncommitted changes, which are NOT in the package (it is ${REF})" >&2
  fi
  # Each module a folder at the top. A module at the top of its repository
  # is archived from the commit (its date on the files, the root
  # .gitattributes read); one deeper down, e.g. in a subtree, from the
  # folder above it.
  parent="$(dirname "${rel}")"
  [ "${parent}" = "." ] && tree="${REF}" || tree="${REF}:${parent}"
  part="${work}/${#parts[@]}.zip"
  git -C "${top}" archive --format=zip -o "${part}" "${tree}" "${name}"
  parts+=("${part}")
  printf '   %-34s %s  (%s)\n' "${name}" "${version}" "$(git -C "${top}" rev-parse --short "${REF}")"
  if [ ${#parts[@]} -eq 1 ]; then
    first="${name}-${version}"
    stamp="$(git -C "${top}" log -1 --date=format-local:%Y%m%d-%H%M --format=%cd "${REF}")"
  fi
done

# The label as a file name part: without accents, lowercase, words
# joined by hyphens ("Café Böhm & Zn" becomes cafe-bohm-zn).
label="$(python3 -c '
import re, sys, unicodedata
name = unicodedata.normalize("NFKD", sys.argv[1]).encode("ascii", "ignore").decode()
print(re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-"))' "${LABEL}")"
zip="${DIST}/${label:+${label}-}${first}-${stamp}.zip"

# One zip of the modules' zips, entries as git wrote them (dates, modes).
python3 - "${zip}" "${parts[@]}" <<'EOF'
import sys
import zipfile

out, *parts = sys.argv[1:]
seen = set()
with zipfile.ZipFile(out, 'w') as package:
    for part in parts:
        with zipfile.ZipFile(part) as source:
            for info in source.infolist():
                if info.filename not in seen:
                    seen.add(info.filename)
                    package.writestr(info, source.read(info.filename))
EOF
echo "== ${zip#"${WORKSPACE}"/}  (${#parts[@]} module(s))"
