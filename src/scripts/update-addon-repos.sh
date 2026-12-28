#!/usr/bin/env bash
# Add/update the third-party addon repos registered in the top-level addons.json:
# "subtrees" (vendored into this repo's own history), "submodules" (pointers to
# their own repos) and "clones" (plain clones this repo ignores). To onboard a repo, add an entry; no need to touch this
# script. The same command both adds a new entry and updates the existing ones.
#
#   bash scripts/update-addon-repos.sh               all        (devbox run update-addon-repos)
#   bash scripts/update-addon-repos.sh subtrees      subtrees   (devbox run update-subtrees)
#   bash scripts/update-addon-repos.sh submodules    submodules (devbox run update-submodules)
#   bash scripts/update-addon-repos.sh clones        clones     (devbox run update-clones)
#
# Subtrees run first: git subtree add/pull create commits and need a clean
# working tree. Submodules run after, because `git submodule add` and the
# pointer updates leave .gitmodules and the submodule path staged. This script
# never commits those — it prints what is left to commit.
#
# A submodule entry may also point into another repo's clone, e.g.
# external-addons/<client>/<repo>: it is then updated in that repo, which must
# already list it in its own .gitmodules (nothing is added or edited there).
#
# Every submodule entry must set "pinned": true checks out the commit the parent
# repo records, false moves to the tip of the branch.
#
# Clones are git-ignored here, so they never show up as a change in this repo. A
# clone is fast-forwarded when it is on its "branch"; on any other branch it is
# only fetched, so work in progress is left alone.
#
# "checkout": false on a submodule (default true) keeps it from being checked
# out: its folder is emptied and its download removed on every run that covers
# submodules, unless there is unsaved work in it.
set -euo pipefail

MODE="${1:-all}"
case "${MODE}" in
  all | subtrees | submodules | clones) ;;
  *)
    echo "[addon-repos] usage: $(basename "$0") [all|subtrees|submodules|clones]" >&2
    exit 2
    ;;
esac

cd "$(git rev-parse --show-toplevel)"

REGISTRY="addons.json"

if [ ! -f "${REGISTRY}" ]; then
  echo "[addon-repos] ${REGISTRY} not found at repo root." >&2
  exit 1
fi
if ! command -v jq >/dev/null 2>&1; then
  echo "[addon-repos] jq is required (declared in devbox.json); run inside 'devbox shell'." >&2
  exit 1
fi

# "checkout" is optional and for submodules only. Don't guess at anything else:
# not at a value that isn't a boolean (e.g. "false"), nor at what it would mean
# for a subtree or clone.
bad_checkout="$(jq -r '
  ((.submodules // [])[]
    | select(has("checkout") and (.checkout | type) != "boolean")
    | "\(.prefix): \"checkout\" is \(.checkout | tojson), must be true or false"),
  (((.subtrees // []) + (.clones // []))[]
    | select(has("checkout"))
    | "\(.prefix): \"checkout\" is for submodules only; remove the entry to stop updating it")
' "${REGISTRY}")"
if [ -n "${bad_checkout}" ]; then
  echo "[addon-repos] Wrong use of \"checkout\" in ${REGISTRY}:" >&2
  echo "${bad_checkout}" | sed 's/^/  - /' >&2
  echo "[addon-repos] Nothing was updated." >&2
  exit 1
fi

if [ "${MODE}" = "all" ] || [ "${MODE}" = "submodules" ]; then
  jq -r '
    (.submodules // [])[]
    | select(.checkout == false)
    | "[addon-repos] submodule: \(.prefix) has \"checkout\": false — skipped."
  ' "${REGISTRY}"
fi

# From here on, .submodules holds only the ones to check out.
entries="$(jq '
  .subtrees = (.subtrees // [])
  | .clones = (.clones // [])
  | .unwanted_submodules = [(.submodules // [])[] | select(.checkout == false)]
  | .submodules = [(.submodules // [])[] | select(.checkout != false)]
' "${REGISTRY}")"

# A prefix can be vendored, linked or cloned, only one of them: whichever ran
# last would fight the others on every run.
both="$(jq -r '
  [.subtrees, .submodules + .unwanted_submodules, .clones | map(.prefix) | unique | .[]]
  | group_by(.) | map(select(length > 1) | .[0]) | .[]
' <<<"${entries}")"
if [ -n "${both}" ]; then
  echo "[addon-repos] These prefixes are in more than one of subtrees, submodules and clones:" >&2
  echo "${both}" | sed 's/^/  - /' >&2
  echo "[addon-repos] Keep each prefix in one list only." >&2
  exit 1
fi

# Checked before anything runs. No default, and no guessing: a commit hash in
# "pinned" must not end up following the branch.
if [ "${MODE}" = "all" ] || [ "${MODE}" = "submodules" ]; then
  bad_pinned="$(jq -r '
    (.submodules // [])[]
    | select((.pinned | type) != "boolean")
    | "\(.prefix): " + (if has("pinned") then "\"pinned\" is \(.pinned | tojson)" else "\"pinned\" is missing" end)
  ' <<<"${entries}")"
  if [ -n "${bad_pinned}" ]; then
    echo "[addon-repos] Every submodule in ${REGISTRY} must set \"pinned\" to true or false:" >&2
    echo "${bad_pinned}" | sed 's/^/  - /' >&2
    echo "[addon-repos]   true   check out the commit recorded in the parent repo (not a hash in ${REGISTRY})" >&2
    echo "[addon-repos]   false  move to the tip of 'branch'" >&2
    echo "[addon-repos] Nothing was updated." >&2
    exit 1
  fi
fi

# Name of the submodule at path $2 in repo $1 (empty when not registered there).
submodule_name() {
  local key path
  [ -f "$1/.gitmodules" ] || return 0
  while read -r key path; do
    if [ "${path}" = "$2" ]; then
      key="${key#submodule.}"
      echo "${key%.path}"
      return 0
    fi
  done < <(git config -f "$1/.gitmodules" --get-regexp '^submodule\..*\.path$' || true)
}

# Checked-out commit of $1. Without its own .git (not checked out yet), git
# would answer with the HEAD of the repo around it.
submodule_head() {
  if [ -e "$1/.git" ]; then
    git -C "$1" rev-parse --short HEAD 2>/dev/null || true
  fi
}

# The repo around prefix $1 (this one, or a clone inside it). Sets parent, path
# (of the prefix, in that repo) and name (empty when not a submodule there).
locate_submodule() {
  local dir
  dir="$(dirname "$1")"
  path="$(basename "$1")"
  while [ ! -d "${dir}" ]; do
    path="$(basename "${dir}")/${path}"
    dir="$(dirname "${dir}")"
  done
  parent="$(git -C "${dir}" rev-parse --show-toplevel)"
  path="$(git -C "${dir}" rev-parse --show-prefix)${path}"
  name="$(submodule_name "${parent}" "${path}")"
}

# --- submodules with "checkout": false ---------------------------------------
if [ "${MODE}" = "all" ] || [ "${MODE}" = "submodules" ]; then
  while IFS= read -r prefix; do
    [ -d "${prefix}" ] || continue
    locate_submodule "${prefix}"
    if [ -z "${name}" ]; then
      echo "[addon-repos] clear: ${prefix} is not a submodule — skipped." >&2
      continue
    fi
    download="$(git -C "${parent}" rev-parse --absolute-git-dir)/modules/${name}"
    # Cleared on an earlier run.
    if [ ! -e "${prefix}/.git" ] && [ ! -d "${download}" ]; then
      continue
    fi

    # The download holds all local branches and stashes: only remove it when the
    # remote has everything. If git can't tell, keep it.
    if [ -d "${download}" ]; then
      if [ -d "${download}/modules" ] || [ -d "${download}/worktrees" ]; then
        echo "[addon-repos] clear: ${prefix} has submodules or worktrees of its own — skipped." >&2
        continue
      fi
      if ! unpushed="$(git --git-dir="${download}" log --oneline HEAD --branches --tags --not --remotes)" ||
        ! stashes="$(git --git-dir="${download}" stash list)"; then
        echo "[addon-repos] clear: can't check ${prefix} for unpushed work — skipped." >&2
        continue
      fi
      if [ -n "${unpushed}${stashes}" ]; then
        echo "[addon-repos] clear: ${prefix} has unpushed commits or stashes — skipped:" >&2
        printf '%s\n%s\n' "${unpushed}" "${stashes}" | sed '/^$/d; s/^/  /' >&2
        continue
      fi
    fi

    # Without --force, git refuses when there are modified or untracked files, or
    # another commit than the pinned one is checked out.
    if [ -e "${prefix}/.git" ] && ! git -C "${parent}" submodule --quiet deinit -- "${path}" 2>/dev/null; then
      echo "[addon-repos] clear: ${prefix} has local changes or isn't at its pinned commit — not cleared." >&2
      continue
    fi
    if [ -d "${download}" ]; then
      size="$(du -sh "${download}" | cut -f1 | tr -d ' ')"
      # Git's object files are read-only; without a terminal on stdin rm doesn't
      # ask about each of them.
      rm -r -- "${download}" </dev/null
      echo "[addon-repos] clear: ${prefix} cleared, download removed (${size})"
    else
      echo "[addon-repos] clear: ${prefix} cleared"
    fi
  done < <(jq -r '.unwanted_submodules[].prefix' <<<"${entries}")
fi

n_subtrees="$(jq '(.subtrees // []) | length' <<<"${entries}")"
n_submodules="$(jq '(.submodules // []) | length' <<<"${entries}")"

# --- subtrees ----------------------------------------------------------------
if { [ "${MODE}" = "all" ] || [ "${MODE}" = "subtrees" ]; } && [ "${n_subtrees}" -gt 0 ]; then
  # git subtree add/pull create commits, so the working tree must be clean.
  # Refresh the index first so stale stat info (e.g. mtimes bumped by the devbox
  # shell init hook) doesn't produce a false "dirty" result.
  git update-index -q --refresh || true
  if [ -n "$(git status --porcelain)" ]; then
    echo "[addon-repos] Working tree has uncommitted changes — commit or stash first" >&2
    echo "[addon-repos] (git subtree add/pull commit, so they need a clean tree)." >&2
    exit 1
  fi

  while IFS=$'\t' read -r prefix url branch; do
    if [ -d "${prefix}" ] && [ -n "$(ls -A "${prefix}" 2>/dev/null)" ]; then
      echo "[addon-repos] subtree: pulling ${prefix} from ${url} (${branch})"
      git subtree pull --prefix="${prefix}" "${url}" "${branch}" --squash
    else
      echo "[addon-repos] subtree: adding ${prefix} from ${url} (${branch})"
      git subtree add --prefix="${prefix}" "${url}" "${branch}" --squash
    fi
  done < <(jq -r '(.subtrees // [])[] | [.prefix, .url, .branch] | @tsv' <<<"${entries}")
fi

# --- submodules --------------------------------------------------------------
if { [ "${MODE}" = "all" ] || [ "${MODE}" = "submodules" ]; } && [ "${n_submodules}" -gt 0 ]; then
  # Check out whatever is already recorded (a fresh clone has empty directories).
  # No --remote here: this only materializes the committed pointers.
  if [ -f .gitmodules ]; then
    checkout=(.)
    while IFS= read -r prefix; do
      checkout+=(":(exclude)${prefix}")
    done < <(jq -r '.unwanted_submodules[].prefix' <<<"${entries}")
    git submodule update --progress --init --recursive -- "${checkout[@]}"
  fi

  root="$(git rev-parse --show-toplevel)"
  own_entries=0

  # pinned comes before branch: read merges consecutive tabs, so only the last
  # field may be empty.
  while IFS=$'\t' read -r prefix url pinned branch; do
    if [ "${pinned}" != "true" ] && [ -z "${branch}" ]; then
      echo "[addon-repos] submodule: ${prefix} needs a 'branch' when \"pinned\" is false — skipped." >&2
      continue
    fi

    locate_submodule "${prefix}"

    if [ "${parent}" = "${root}" ]; then
      own_entries=1
    elif [ -z "${name}" ]; then
      echo "[addon-repos] submodule: ${path} is not a submodule of ${parent} — skipped." >&2
      echo "[addon-repos]            Add it in that repo first." >&2
      continue
    fi

    if [ -z "${name}" ]; then
      if [ -d "${prefix}" ] && [ -n "$(ls -A "${prefix}" 2>/dev/null)" ]; then
        echo "[addon-repos] submodule: ${prefix} exists but is not a submodule — skipped." >&2
        echo "[addon-repos]            Move it aside (or list it under 'subtrees') and re-run." >&2
        continue
      fi
      if git check-ignore -q "${prefix}"; then
        echo "[addon-repos] submodule: ${prefix} is git-ignored here — skipped." >&2
        echo "[addon-repos]            If it belongs to another repo, clone that repo first." >&2
        continue
      fi
      if [ -z "${branch}" ]; then
        echo "[addon-repos] submodule: ${prefix} needs a 'branch' to be added — skipped." >&2
        continue
      fi
      echo "[addon-repos] submodule: adding ${prefix} from ${url} (${branch})"
      git submodule add --progress -b "${branch}" "${url}" "${prefix}"
      continue
    fi

    before="$(submodule_head "${prefix}")"
    if [ "${pinned}" = "true" ]; then
      echo "[addon-repos] submodule: checking out ${prefix} at its pinned commit"
      git -C "${parent}" submodule update --progress --init --recursive -- "${path}"
    else
      # Follow the branch from addons.json, so changing it there is enough. In
      # another repo it applies to this run only: its .gitmodules is not ours.
      recorded="$(git config -f "${parent}/.gitmodules" --get "submodule.${name}.branch" 2>/dev/null || true)"
      if [ "${parent}" = "${root}" ] && [ "${recorded}" != "${branch}" ]; then
        echo "[addon-repos] submodule: ${prefix} branch ${recorded:-<unset>} -> ${branch}"
        git submodule set-branch --branch "${branch}" -- "${path}"
      fi
      echo "[addon-repos] submodule: updating ${prefix} to the ${branch} tip"
      git -C "${parent}" -c "submodule.${name}.branch=${branch}" \
        submodule update --progress --init --remote --merge -- "${path}"
    fi
    after="$(submodule_head "${prefix}")"
    if [ "${before}" = "${after}" ]; then
      echo "[addon-repos]            already at ${after}"
    else
      echo "[addon-repos]            ${before:-<none>} -> ${after}"
    fi
    if [ "${parent}" != "${root}" ] && [ -n "$(git -C "${parent}" status --porcelain -- "${path}")" ]; then
      echo "[addon-repos]            differs from the commit pinned in ${parent}; commit it there to keep it"
    fi
  done < <(jq -r '(.submodules // [])[] | [.prefix, .url, .pinned, .branch] | @tsv' <<<"${entries}")

  # Submodule work is staged, never committed here: the pointer bump belongs in
  # a commit of your own, next to whatever made you update.
  git update-index -q --refresh || true
  if [ "${own_entries}" = 1 ] && [ -n "$(git status --porcelain)" ]; then
    echo ""
    echo "[addon-repos] Submodule changes left for you to commit:"
    git status --short | sed 's/^/  /'
    # A newly added submodule is staged, a moved pointer is not: -a covers both.
    echo "[addon-repos] e.g. git commit -a -m 'Update addon submodules'"
  fi
fi

# --- clones ------------------------------------------------------------------
if [ "${MODE}" = "all" ] || [ "${MODE}" = "clones" ]; then
  while IFS=$'\t' read -r prefix url branch; do
    if [ -z "${branch}" ]; then
      echo "[addon-repos] clone: ${prefix} needs a 'branch' — skipped." >&2
      continue
    fi
    if ! git check-ignore -q "${prefix}"; then
      echo "[addon-repos] clone: ${prefix} is not git-ignored here — skipped." >&2
      echo "[addon-repos]        Put clones under external-addons/." >&2
      continue
    fi

    if [ ! -e "${prefix}/.git" ]; then
      if [ -d "${prefix}" ] && [ -n "$(ls -A "${prefix}" 2>/dev/null)" ]; then
        echo "[addon-repos] clone: ${prefix} exists but is not a git clone — skipped." >&2
        continue
      fi
      echo "[addon-repos] clone: cloning ${prefix} from ${url} (${branch})"
      git clone --progress --branch "${branch}" "${url}" "${prefix}"
      continue
    fi

    origin="$(git -C "${prefix}" config --get remote.origin.url || true)"
    if [ "${origin}" != "${url}" ]; then
      echo "[addon-repos] clone: ${prefix} has another origin (${origin:-none}) — skipped." >&2
      continue
    fi
    echo "[addon-repos] clone: fetching ${prefix}"
    git -C "${prefix}" fetch origin
    current="$(git -C "${prefix}" symbolic-ref --quiet --short HEAD || true)"
    if [ "${current}" != "${branch}" ]; then
      echo "[addon-repos]        on ${current:-a detached HEAD}, not ${branch}: files left as they are"
      continue
    fi
    before="$(git -C "${prefix}" rev-parse --short HEAD)"
    if ! git -C "${prefix}" -c advice.diverging=false merge --ff-only --quiet "refs/remotes/origin/${branch}"; then
      echo "[addon-repos]        can't fast-forward ${branch} (local commits or changes) — left as it is." >&2
      continue
    fi
    after="$(git -C "${prefix}" rev-parse --short HEAD)"
    if [ "${before}" = "${after}" ]; then
      echo "[addon-repos]        already at ${after}"
    else
      echo "[addon-repos]        ${before} -> ${after}"
    fi
  done < <(jq -r '.clones[] | [.prefix, .url, .branch] | @tsv' <<<"${entries}")
fi

echo "[addon-repos] Done."
