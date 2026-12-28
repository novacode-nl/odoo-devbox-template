# odoo-devbox-template

[![Built with Devbox](https://www.jetify.com/img/devbox/shield_galaxy.svg)](https://www.jetify.com/devbox/docs/contributor-quickstart/)

## Introduction

This is a [**Devbox**](https://www.jetify.com/devbox) project for [**Odoo 19.0**](https://www.odoo.com) development.

**Scaffolded with the [odoo-devbox-template](https://github.com/novacode-nl/odoo-devbox-template) ([Copier](https://copier.readthedocs.io/)):**

- Run `copier update --skip-answered` to pull in template improvements: it keeps your answers in `.copier-answers.yml` and asks only questions a new template version added. Plain `copier update` asks every question again, with your answer as the default.

**What this provides:**

- **Reproducible toolchain** — pins Python, PostgreSQL, `wkhtmltopdf`, `rtlcss` and build/native libs in [devbox.json](devbox.json), with exact versions and hashes auto-tracked in [devbox.lock](devbox.lock), so every deployment (e.g. developer, CI) gets the same environment.
- **VS Code integration** — ships workspace tasks and launch configs so `F5` "just works".
- **One-command setup** — on first run, devbox downloads all declared Nix packages and drops you into an isolated shell with everything on PATH. `devbox run setup` then creates the Python venv, installs Odoo + pip deps, and initializes PostgreSQL.

> **Apple Silicon (aarch64-darwin):** `wkhtmltopdf` is **excluded** from the devbox profile because nixpkgs has no working build for it on ARM macOS. Odoo PDF reports won't render until you install it manually — e.g. `brew install --cask wkhtmltopdf`, or any other source — and ensure `wkhtmltopdf` is on your PATH (system PATH is fine; devbox shell inherits it).

## First-time setup

Required once per checkout, before either the VS Code or CLI workflow below.

> **Workspace** (and **`<workspace>`** in path examples) — the root of this checkout, where `devbox.json` lives.

### 1. Install [Devbox](https://www.jetify.com/docs/devbox/installing-devbox/index)

### 2. Add the Odoo config:

The root `odoo.conf` is in [.gitignore](.gitignore) — it's never committed, whether it's a regular file you created (e.g. `cp odoo.conf.example odoo.conf`) or a symlink to `devbox.d/odoo.conf` that `devbox run setup` created for you.\
Use the `devbox.d/odoo.conf` option below if you want the config tracked in git (shared per-project).

The devbox scripts (`start-odoo`, `test-odoo`, `odools`, `collect-deps`) read from `<workspace>/odoo.conf`; VS Code's Run and Debug uses [one config per project ↓](#one-config-per-project-vs-code).\
The active `odoo.conf` file is resolved by `devbox run setup` in this order:

1. **`<workspace>/devbox.d/odoo.conf`** (the per-project config) — intended to be Git committed so the whole team shares the same `addons_path`, `http_port`, etc.\
When **no real root `odoo.conf` exists**, `devbox run setup` creates a symlink `<workspace>/odoo.conf → devbox.d/odoo.conf` so every tool sees the same file at the standard path.
2. **`<workspace>/odoo.conf`** (real root file) — a regular file at the workspace root (e.g. `cp odoo.conf.example odoo.conf`).\
Lets developers spin up a local devbox environment quickly with their own tweaks without committing anything.

**If a real root file exists, it wins** over `devbox.d/odoo.conf` — `devbox run setup` leaves it alone and prints a warning that the `devbox.d` override is being ignored. Delete the root file to activate the override.

Notes:
- A stale symlink (target gone) is cleaned up automatically by `devbox run setup`.

Edit `addons_path`, `http_port`, etc. as needed (see [odoo.conf ↓](#odooconf) for property docs).

#### One config per project (VS Code)

The launch configs in [.vscode/launch.json](.vscode/launch.json) ask which project to run, and use `<workspace>/odoo.conf_<project>`. [odoo.conf_demo](odoo.conf_demo) is included and tracked in git, so keep passwords out of it. If this checkout's directory isn't named `odoo-devbox-template`, update its [`db_host` ↓](#db_host).

`launch.json` is yours to change and commit, see [Your launch.json and tasks.json ↓](#your-launchjson-and-tasksjson).

To add a project, e.g. `client1`:

1. Create its config (git-ignored): `cp odoo.conf_demo odoo.conf_client1`. To use an existing `odoo.conf` instead: `ln -s odoo.conf odoo.conf_client1`.
2. Add `"client1"` to the `options` of `odooProject` in `.vscode/launch.json`.

The devbox scripts don't follow the project you pick in VS Code: they always read `odoo.conf`.

### 3. Provide the Odoo source (and optionally Enterprise):

Odoo 19.0 must be available at `<workspace>/odoo`. Enterprise modules are optional — if you have access, make the repo available at `<workspace>/enterprise`.

**Pick one of:**

- **Clone directly into the workspace:**
  ```bash
  git clone --branch 19.0 https://github.com/odoo/odoo.git odoo
  git clone --branch 19.0 git@github.com:odoo/enterprise.git enterprise   # optional, private repo
  ```
- **Symlink an existing checkout:**
  ```bash
  ln -s /path/to/your/odoo-19 odoo
  ln -s /path/to/your/enterprise-19 enterprise   # optional
  ```
- **Auto-symlink via `devbox run setup`:** if you keep clones at `../repos/odoo-19` and `../repos/enterprise-19` (relative to the workspace), [devbox-setup.sh](devbox-setup.sh) creates the symlinks for you on the first run.

### 4. Add any additional addons repos (optional):

Addons live in two sibling directories, depending on whether you want them versioned with *this* project:

1. **`<workspace>/addons/<repo>`** — **tracked** by git. Use for this project's own addons, committed here (as a git submodule or a vendored directory). Third-party repos are easier to register in [addons.json](addons.json) and let `devbox run update-addon-repos` do this — see [Git subtrees and submodules ↓](#git-subtrees-and-submodules).
   ```bash
   git submodule add -b 19.0 https://github.com/<org>/<repo>.git addons/<repo>
   ```
2. **`<workspace>/external-addons/<repo>`** — **not tracked** (the `external-addons/` tree is in [.gitignore](.gitignore)). Use for third-party clones you don't want to commit here.
   ```bash
   git clone --branch 19.0 https://github.com/<org>/<repo>.git external-addons/<repo>
   ```

Either way, add the module path(s) to `addons_path` in `odoo.conf`. Their Python deps (any `requirements.txt` at the repo root) are picked up automatically by `devbox run update-deps` — see [Addons deps install ↓](#addons-deps-install).

#### Git subtrees and submodules

Addons under `addons/` can be administered as **git subtrees** or as **git submodules**. Both are registered in the top-level [addons.json](addons.json), each entry with a `prefix`, a `url` and a `branch`, and for a submodule also `pinned`:

```json
{
  "subtrees": [
    { "prefix": "addons/queue", "url": "git@github.com:OCA/queue.git", "branch": "19.0" }
  ],
  "submodules": [
    { "prefix": "addons/server-tools", "url": "git@github.com:OCA/server-tools.git", "branch": "19.0", "pinned": false }
  ]
}
```

**To sync them all, run:**

```sh
devbox run update-addon-repos
```

Or one kind at a time: `devbox run update-subtrees`, `devbox run update-submodules`, `devbox run update-clones`. They all run [scripts/update-addon-repos.sh](scripts/update-addon-repos.sh), which you can also call directly. The first three also have a VS Code task (**Update Addon Repos (subtrees + submodules)**, which updates the clones too, **Update Subtrees** and **Update Submodules**).

The same command onboards a newly registered repo and updates the ones already there, so **to add an addon repo, just add an entry to `addons.json`** and re-run; no script edits needed. A `prefix` belongs in one list only — if it is in more than one, the script refuses to run.

**Which to pick:**

| | Subtree | Submodule |
| --- | --- | --- |
| In this repo | the addon's files, in your own history | a pointer (commit) plus an entry in `.gitmodules` |
| After cloning | nothing to do | `devbox run update-submodules` (or `git submodule update --init`) to fill the directories |
| Upstream changes | `git subtree pull --squash` | the pointer moves to the branch tip (`"pinned": false`) |
| Commits | made for you (the tree must be clean first) | **staged, not committed**: the script prints what to commit |
| Local edits | commit them here like any other file | commit them in the addon's own repo, then move the pointer |

Subtrees keep everything in one clone, at the price of carrying the files; submodules keep the repos apart, at the price of an extra step after cloning. `devbox run setup` runs `git submodule update --init --recursive` for you, so a fresh clone is filled in on first setup. Changing the `branch` in `addons.json` is enough for both: for a submodule the script records it (`git submodule set-branch`) and follows it from then on.

**Pinned commit or branch tip:** every submodule that is checked out must set `pinned`; if it is missing or not `true`/`false`, the script stops before updating anything.

- `"pinned": true` checks out the commit recorded in the parent repo (you don't put a hash in `addons.json`). `branch` is then only needed to add a new submodule.
- `"pinned": false` moves to the tip of `branch`.

**Submodules of an external repo:** a submodule's `prefix` may also point into another repo's clone, such as a client repo in `external-addons/`:

```json
{
  "prefix": "external-addons/<client>/<repo>",
  "url": "git@github.com:<org>/<repo>.git",
  "branch": "19.0",
  "pinned": true
}
```

It is then updated in that repo, which must be cloned already and list the submodule in its own `.gitmodules`; otherwise the entry is skipped. With `"pinned": false`, a moved pointer shows up as a change in that repo, to commit (or not) there. The script never edits that repo's `.gitmodules`: a different `branch` in `addons.json` applies to the checkout only.

**Clones:** a repo in `external-addons/` can be registered in a third list, `clones`. This repo ignores it, so updating it never shows up as a change here:

```json
"clones": [
  { "prefix": "external-addons/<repo>", "url": "git@github.com:<org>/<repo>.git", "branch": "19.0" }
]
```

`devbox run update-clones` clones it when it is missing. After that it fast-forwards the clone when it is on `branch`; on any other branch it only fetches, so a feature branch you are working on is left alone.

**Submodules you don't want checked out:** set `"checkout": false` on a submodule (the default is `true`), e.g. for the submodules of a client repo when you use one shared clone instead. `devbox run update-submodules` and `devbox run update-addon-repos` then empty its folder and remove its download from `.git/modules`; the repo around it stays clean. A submodule with modified or untracked files, unpushed commits, stashes, or another commit than the pinned one checked out is not cleared. Git-ignored files in it are removed. Setting it back to `true` downloads it again.

**Stopping updates of a subtree or clone:** remove its entry; the files stay where they are.

**Notes:** JSON has no comments. Add a `"$comment"` to an entry instead: the script ignores it.

> `addons.json` comes from the template, so `copier update` may offer changes to its `$comment` — your entries are kept. `.gitmodules` is your project's own file and the template never touches it.

## Addons deps install

A curated, pinned **workspace-root `requirements.txt` is the single source of truth** for addon Python deps. Keeping all deps in one committed file prevents version collisions and regressions when an addon updates its own `requirements.txt`.

**Install** — [scripts/install-addons-deps.sh](scripts/install-addons-deps.sh) installs that `requirements.txt`. It runs at the end of `devbox run setup` (and on the `Devbox Setup` tasks), and `devbox run update-deps` calls it too. Only the active (uncommented) lines are installed; if there's no `requirements.txt`, it's skipped.

**Collect** — `devbox run collect-deps` ([scripts/collect-addons-deps.sh](scripts/collect-addons-deps.sh)) discovers each addon's `requirements.txt` (resolved from `addons_path`, walking up — handles both `addons/` and `external-addons/`, excluding `odoo/`) and writes them as a **commented** `# >>> addons-deps >>>` block at the end of `requirements.txt`, purely as an overview. Commented lines are **not** installed; review the block and copy/pin the packages you want into the active list above it. Re-running regenerates the block and preserves your active pins.

Typical flow: `devbox run collect-deps` → review the overview → uncomment/pin what you need → commit `requirements.txt` → `devbox run update-deps`.

`odoo/requirements.txt` is handled separately by `devbox-setup.sh` (with the `psycopg2-binary` substitution).

## Usage — VS Code

Recommended workflow when developing from VS Code.

### 1. Open the workspace in VS Code:
```bash
code .
```

Or directly open the workspace file for automatic extension recommendations and settings:

```bash
code main.code-workspace
```

Recommended extensions (surfaced as workspace recommendations on open):

- **[Jetify Devbox](https://marketplace.visualstudio.com/items?itemName=jetpack-io.devbox)** — *always recommended*

    Devbox integration commands and terminal shell activation.

- **[mkhl.direnv](https://marketplace.visualstudio.com/items?itemName=mkhl.direnv)** — *only if you launch VS Code outside the devbox shell/PATH*

    Loads [.envrc](.envrc) on folder open so VS Code (and its Python extension) inherits the devbox env (`python3.x.x` on PATH, `PYTHON_BIN`, etc.). Without it, VS Code scans `.venv` outside devbox and may pin to the OS system Python version instead of the version declared in [devbox.json](devbox.json).
    - **Need `mkhl.direnv`:** opening VS Code via `code .` from a plain terminal, or from your OS's app launcher when the `devbox shell` isn't loaded.
    - **Skip `mkhl.direnv`:** if you always run `devbox shell` first and launch VS Code from inside it.

	After installing `mkhl.direnv`, approve the workspace's `.envrc` once so the extension is allowed to source it:
	```bash
	direnv allow .
	```

### 2. Automatic tasks run in sequence on folder open (defined in [.vscode/tasks.json](.vscode/tasks.json)):
- `Devbox Setup: once` — runs `devbox run setup` if `.devbox/.setup-done` is missing (creates the venv, installs Odoo + pip deps, initializes PostgreSQL), then writes the marker so it doesn't re-run on subsequent opens.
- `Start Services` — runs `devbox services up` (PostgreSQL and any other services via process-compose). Depends on the setup task above.

### 3. Start Odoo via Run and Debug (`F5`):
Use the `Start Odoo` launch config in [.vscode/launch.json](.vscode/launch.json) — it asks for the project, runs `odoo/odoo-bin` with `odoo.conf_<project>` (see [One config per project ↑](#one-config-per-project-vs-code)) using `.venv/bin/python` as the interpreter, and supports breakpoints. A second config, `Unittests Odoo`, also asks for the module(s) to test, installs or updates them in the separate database `<project>_test`, and runs their tests with `--test-enable --stop-after-init`.

### Your launch.json and tasks.json

`.vscode/launch.json` and `.vscode/tasks.json` are yours to change and commit: Copier creates them once, and `copier update` leaves them alone.\
Updates go to `launch.json.example` and `tasks.json.example` next to them. Don't edit those, but do commit them: their history is what makes merging possible.

After an update:

- `devbox run vscode-diff` reports the template changes your files don't have yet.
- `devbox run vscode-merge` merges them, keeping your own changes. Where both changed the same lines, it leaves conflict markers to resolve. It only merges into committed files, so you can always go back.

If you skipped merging for several updates, give the commit or tag of your last merge: `bash scripts/vscode-json.sh --merge <ref>`.

### VS Code tasks reference

Available via **Terminal → Run Task…** ([.vscode/tasks.json](.vscode/tasks.json)):

| Task | What it does |
| --- | --- |
| `Devbox Setup: once` | <ul><li>Runs `devbox run setup` only if `.devbox/.setup-done` is absent.</li><li>Then [**installs addons deps** ↑](#addons-deps-install).</li><li>Auto-runs on folder open.</li></ul> |
| `Devbox Setup: force re-run` | <ul><li>Removes the marker `.devbox/.setup-done` and re-runs setup `devbox run setup`.</li><li>Then [**installs addons deps** ↑](#addons-deps-install).</li><li>Use after pulling Odoo changes or editing `devbox.json`, `devbox-setup.sh`, or `odoo.conf`.</li></ul> |
| `Odoo LS: regenerate odools.toml` | <ul><li>Runs `devbox run odools`: regenerates [**`odools.toml`** ↓](#odoo-language-server-odoolstoml) from `odoo.conf`'s `addons_path`.</li><li>Use after editing `addons_path`.</li></ul> |
| `Start Services` | <ul><li>Runs `devbox services up` (process-compose).</li><li>Auto-runs on folder open after setup.</li></ul> |
| `Stop Services` | Runs `devbox services stop`. |
| `Semgrep: addons repositories` | Runs `devbox run semgrep`: scans every addons repository that ships its own Semgrep rules, see [**Semgrep** ↓](#semgrep-security-scan). |
| `Semgrep: current file` | Scans only the file open in the editor, with the rules of its repository. |
| `pre-commit: install hooks` | Runs `devbox run pre-commit-hooks`: installs or repairs the git hooks of the addons repositories, see [**pre-commit** ↓](#pre-commit-hooks). |
| `Package modules` | Runs `devbox run package`, which asks for the repository (from a list), its modules and a label, then makes one zip in `dist/`, see [**Package modules** ↓](#package-modules). |
| `Package module: current file` | Asks for a label, then packages the module of the file open in the editor. |

Both `Devbox Setup` tasks are also reachable from the CLI as `devbox run setup-once` and `devbox run setup-force`.

### Odoo Language Server (`odools.toml`)

The official **[Odoo](https://marketplace.visualstudio.com/items?itemName=Odoo.odoo)** extension resolves Odoo models: go to definition and find references work through `_inherit`, `env['model']`, `mapped('field')` and field names in strings, which Pylance can't follow.

It reads its config from `odools.toml` in the workspace root. [scripts/write-odools-toml.sh](scripts/write-odools-toml.sh) generates that file from `odoo.conf`'s `addons_path` (Odoo's own addons are found via `odoo_path`) and uses `.venv/bin/python`. It runs as a step of `devbox run setup` and on every `devbox shell`, so it follows `addons_path`; whether the Odoo extension is installed or not, it only writes this small file. To regenerate it at once after editing `addons_path`, without a new shell, use the `Odoo LS: regenerate odools.toml` task or `devbox run odools`.

- The file contains absolute, machine-specific paths and is git-ignored.
- A hand-written `odools.toml` (one without the generated header) is left alone. Delete it to switch back to the generated one.
- After (re)generating, reload the window. `main.code-workspace` selects the profile (named after the project) by itself; if the Odoo status bar item still asks, pick that one.
- When the extension asks to set the Python language server to `None` for this workspace, accept, so that Pylance and the Odoo LS don't both answer.

### Semgrep (security scan)

[scripts/semgrep.sh](scripts/semgrep.sh) scans addons repositories for security issues with [Semgrep](https://semgrep.dev), the same way their CI does. The devbox has no rules of its own: a repository opts in by shipping `.semgrep/run.sh` (the scan: rule sets, ignores, what fails) and `.semgrep/VERSION` (the Semgrep version). Repositories without them are skipped.

| Command | Scans |
| --- | --- |
| `devbox run semgrep` | Every repository in `addons/` and `external-addons/` that opts in. |
| `devbox run bash scripts/semgrep.sh <path> ...` | Only these paths (a module, a file), with the rules of their repository. |

- Semgrep gets a virtualenv of its own, `.venv-semgrep` (git-ignored), at the repository's `.semgrep/VERSION`: created on first use, updated when that version changes. It stays out of `.venv`, where its pinned libraries could change Odoo's.
- What fails the scan, and how to mark a reviewed exception, is up to the repository's `run.sh` and rules.

### pre-commit (hooks)

[scripts/pre-commit-hooks.sh](scripts/pre-commit-hooks.sh) installs the [pre-commit](https://pre-commit.com) git hook of every repository in `addons/` and `external-addons/` that ships a `.pre-commit-config.yaml` (a clone or a submodule; a subtree's config belongs to the repository around it). The devbox has no hooks of its own: the repository's config says what runs on a commit.

It runs as a step of `devbox run setup` and on every `devbox shell`, so a new clone gets its hook without a step of yours. By hand: the `pre-commit: install hooks` task or `devbox run pre-commit-hooks`.

- A hook is installed when it is missing, and reinstalled when the interpreter it was written for is gone (a removed virtualenv, a renamed or moved workspace). On a working hook it does nothing.
- A hook that pre-commit didn't write, or a repository with `core.hooksPath` set, is left alone.
- pre-commit gets a virtualenv of its own, `.venv-pre-commit` (git-ignored), created when a hook is first installed. Its version is pinned in the script; changing the pin reinstalls it.
- The hooks' own environments are installed by pre-commit at the first commit (network needed then).

### Package modules

[scripts/package-modules.sh](scripts/package-modules.sh) zips Odoo modules to deliver, in one file, with `git archive`: only what is committed goes in. Ignored files (`__pycache__`, `.DS_Store`, `.claude/`, ...) and untracked or uncommitted work can't, so the working copy needs no cleaning first, and every package is a commit you can find again.

| Command | Packages |
| --- | --- |
| `devbox run package` | Asks: the repository (a numbered list of those in `addons/` and `external-addons/`), its modules (a numbered list with their versions: numbers, ranges such as `3-5` or names, separated by spaces; Tab completes a name, twice lists the choices; empty for all) and a label for the file name, e.g. a client or project (optional). |
| `devbox run bash scripts/package-modules.sh <path> ...` | Each path: a module, a file in one, or a repository (all its modules). |
| `... <repository> --modules <module>,<module>` | Only these modules of the repository. |
| `... --label "<label>"` | A label in front of the file name, e.g. a client or project. |
| `... --ref <ref>` | From a tag, branch or commit instead of the last commit (`HEAD`). |

- One zip with every module as a folder at the top, as Odoo installs it: `dist/[<label>-]<module>-<version>-<yyyymmdd-hhmm>.zip` (git-ignored), e.g. `acme-ltd-formio-19.0.6.0-20261217-1458.zip` for formio and formio_ai with the label "Acme Ltd". The output lists every module in it with its version.
  - The name follows the first module (the first in `--modules`): its manifest version at that commit, with the workspace's Odoo series in front when it lacks one (`6.0` becomes `19.0.6.0`), as Odoo shows it.
  - The date and time are the commit's, not the moment of packaging: the same commit always gives the same name, and two packages of one version (a fix without a version bump) are told apart.
  - The label loses its accents and is lowercased, with hyphens between its words.
- A file that is committed but must not be delivered (an internal note, a design source) can be left out: mark it `export-ignore` in a `.gitattributes` file in the module's folder, e.g. the line `doc/internal.md export-ignore`. It stays committed and in git as before; only the package leaves it out.
- A module with uncommitted changes is still packaged, from the commit, with a warning: commit first if those changes belong in the package.
- A repository's modules marked `'installable': False` are skipped; name such a module (its path, or in `--modules`) to package it anyway.
- A path or module name that can't be found (a typo) stops it: nothing is packaged, so a package never goes out with a module missing.
- Only modules in a git repository can be packaged: a clone, a submodule or a subtree in `addons/`.

## Usage — CLI (devbox shell)

Use this path when you prefer the terminal over VS Code, or for CI / remote sessions.

### 1. Start the shell (from the project root):

With [direnv](https://direnv.net/) installed, the [.envrc](.envrc) auto-activates the devbox shell on `cd`:

```bash
cd <workspace>
```

Without direnv, activate it manually:

```bash
cd <workspace>
devbox shell
```

### 2. Run the setup (first time only, inside the devbox shell):

```bash
devbox run setup
```

This creates the Python venv, installs Odoo + pip deps, and initializes PostgreSQL with the odoo user.

### 3. Start services

Every time you open a new terminal for this project, run `devbox shell` first (or use direnv to auto-activate it).

**Recommended — process-compose for unified logs and monitoring:**
This launches all services (PostgreSQL, etc.) together using process-compose, with unified logs and monitoring. Press <Ctrl+C> to stop all.

```bash
devbox services up
```

Or start services individually:

```bash
devbox services start   # starts PostgreSQL in background
devbox run start-odoo   # starts Odoo (port 8069 by default, see http_port in odoo.conf)
```

Or just use F5 in VS Code (the `Start Odoo` launch config runs `odoo/odoo-bin` with `.venv/bin/python`).

### 4. Update Odoo dependencies after Git pulling changes

```bash
cd odoo
git pull
devbox run update-deps
```

### 5. After editing `odoo.conf` (e.g. adding a repo to `addons_path`)

Run the same command — it installs the new addons' Python deps (see [Addons deps install ↑](#addons-deps-install)):

```bash
devbox run update-deps
```

For VS Code, also regenerate the Odoo Language Server config (see [Odoo Language Server ↑](#odoo-language-server-odoolstoml)):

```bash
devbox run odools
```

## odoo.conf

See [step 2 ↑](#2-add-the-odoo-config) for the file location and cascade.

### addons_path

Must include the Odoo core addons paths first. `enterprise` is a symlink to a sibling checkout; `addons/<repo>` holds this project's tracked addons, and `external-addons/<repo>` holds untracked third-party clones.

Example (matches [odoo.conf.example](odoo.conf.example)):

`addons_path = odoo/addons,enterprise`

### http_port

Example:\
`8069`

### db_host

PostgreSQL runs on a Unix socket only (no TCP). `db_host` must be an absolute path to the socket directory, so we expose a stable short alias under `/tmp` whose name matches the devbox project root basename.

For a checkout in a directory named `<project-dir-basename>`:

`db_host = /tmp/<project-dir-basename>`

The alias is (re)created automatically by `devbox run setup` and on every `devbox services up` (see [scripts/write-process-compose-pg.sh](scripts/write-process-compose-pg.sh)). If you rename or clone the project directory under a different name, update `db_host` in `odoo.conf` to match the new basename.

## PostgreSQL

PostgreSQL listens on a Unix socket only. Connect using the socket directory as the host:

`psql -h /tmp/<project-dir-basename> -U odoo postgres`

> **Don't set `PGDATABASE` in `devbox.json`'s `env`.** Odoo's `-d/--database` option falls back to it (`env_name='PGDATABASE'` in `odoo/tools/config.py`), so it silently becomes `db_name` and Odoo tries to initialize *that* database — e.g. `permission denied for schema public` when it targets the `postgres` maintenance database. The same applies to `PGUSER` (`db_user`) and `PGHOST` (`db_host`).

Socket-only is not devbox's default: its builtin `postgresql` plugin ships a `process-compose.yaml` that also listens on TCP (port 5432), and rewrites that file whenever it recomputes the environment. [scripts/write-process-compose-pg.sh](scripts/write-process-compose-pg.sh) replaces it with the socket-only version, and runs from `init_hook` in [devbox.json](devbox.json) so it is re-applied on every devbox shell entry. A config written by the plugin takes effect at the next `devbox services restart postgresql` (or `devbox services stop` + `up`).

## Technologies and tools

**Devbox**

- GitHub: https://github.com/jetify-com/devbox
- Docs: https://www.jetify.com/docs/devbox
- Official website: https://www.jetify.com/devbox

## Monitoring services with process-compose

To list the process-compose processes:
```bash
devbox services ls
```

To attach the process-compose processes:
```bash
devbox services attach
```

## Troubleshooting - VS Code (terminal errors) using launch.json

### Starting VS Code shows a popup alert:

> **Error refreshing packages**
> Source: *Python Environments (Extension)*

Raised by the `ms-python.vscode-python-envs` extension on workspace load. It tries to enumerate the Python environment outside the devbox shell and fails. See [Solution ↓](#solution): the workspace settings keep that extension idle, and disabling it for this workspace clears the popup for good.

### F5 (Start Odoo) results in shell error(s):

Fixed in the template since `v0.1.12`. `Start Odoo` runs in a terminal: debugpy types its launch command into a new one. On the first run the Python extensions typed `source .venv/bin/activate` there at the same time, so the two got mixed. `main.code-workspace` now sets `"python.terminal.activateEnvironment": false`; in `.vscode/settings.json` alone it had no effect, because in this multi-root workspace the Python Environments extension reads it from the workspace file only. Update with `copier update`, or add it to `main.code-workspace` yourself. If it still happens, check that your user settings don't set `python-envs.terminal.autoActivationType` (that one overrides it), or disable the extension as below.

```bash
❯  /usr/b source <workspace>/.venv/bin/activate
zsh: no such file or directory: /usr/b
```

Or ...

```bash
❯  /usr/bin source <workspace>/.venv/bin/activate
zsh: permission denied: /usr/bin
```

Or ...

```bash
❯  /usr/bin/env  source <workspace>/.venv/bin/activate
env: source: No such file or directory
```

Or ...

```bash
❯ devbox  /usr/bin/env <workspace>/.venv/bin/python
Error: unknown command "/usr/bin/env" for "devbox"
```

### Solution:

See also: install the `mkhl.direnv` extension (see [Usage — VS Code ↑](#usage--vs-code)) so VS Code inherits the devbox env on folder open — this resolves most of the underlying interpreter-mismatch causes.

[`main.code-workspace`](main.code-workspace) already settles this with two settings, so there is usually nothing to do:

- `python.terminal.activateEnvironment: false` — no `source .venv/bin/activate` typed into new terminals, which is what raced the debugger's launch command and produced the errors above. `launch.json` sets the interpreter itself.
- `python.useEnvironmentsExtension: false` — keeps `ms-python.vscode-python-envs` idle. It rescans the whole workspace with `rg` on every `.py` file created or deleted, without debounce, so a branch switch could spawn hundreds of `rg` processes.

Both belong in the workspace file: in this multi-root workspace the Python Environments extension reads them without a folder, so `.vscode/settings.json` is ignored for these. Check that your *user* settings don't set `python-envs.terminal.autoActivationType`, which overrides the first one.

If the errors persist, disable the extension for this workspace as well (that state can't be set in settings JSON — VS Code stores it per-user). The workspace ships an `extensions.unwantedRecommendations` entry for it, so VS Code should offer this in a notification when you open the workspace. If you missed it, do it by hand:

1. Open the Extensions sidebar (Cmd+Shift+X)
2. Search for `Python Environments` (publisher: Microsoft, id: `ms-python.vscode-python-envs`)
3. Click the gear icon → "Disable (Workspace)"
4. Reload the window when prompted

## Troubleshooting - whole folders are red in the explorer

The Odoo Language Server reports false alarms in Odoo and OCA code — "Template not found" and similar — and VS Code colours every parent folder of such a file red, so the explorer looks alarming for problems that aren't yours.

[`main.code-workspace`](main.code-workspace) ships the opt-out commented out. Uncomment it to drop the colouring:

```jsonc
"problems.decorations.enabled": false,
```

The Problems panel and the underlining inside files stay, so nothing is hidden — only the explorer decorations go. Like the Python settings above, it must live in the workspace file rather than `.vscode/settings.json`, because only that level counts in this multi-root workspace.

## Troubleshooting - PostgreSQL data directory errors

### If you see startup errors, try:

1. Stopping all devbox services:
    ```bash
    devbox services stop
    ```
2. Removing any leftover .devbox/virtenv/postgresql/data/postmaster.pid file if it exists

3. Starting services again:
    ```bash
    devbox services up
    ```

### If you see errors like:

	 postgres: could not access the server configuration file .../postgresql.conf
	 postgres: could not access directory .../data: No such file or directory

This means the PostgreSQL data directory is missing or empty. To fix:

1. Stop all services:
	```bash
	devbox services stop
	```
2. Remove the broken data directory:
	```bash
	rm -rf .devbox/virtenv/postgresql/data
	```
3. Re-run setup or start services:
	```bash
	devbox run setup
	# or
	devbox services up
	```
This will re-initialize the database and fix the error.
