# git-from

Selectively copy files from a Git repository using declarative
`include` / `exclude` / `perform` directives.

`git-from` clones a repo to a temporary (or user-specified) directory, reads
its `.gitfrom` file, copies the matching files into a target directory, and
then evaluates each `perform` line as Bash with `$SOURCE` and `$TARGET`
exported. It is the missing "cherry-pick a subset of files" verb for Git.

## Install

Place the script on your `PATH`:

```sh
cp bin/git-from /usr/local/bin/git-from
chmod +x /usr/local/bin/git-from
```

Once `git-from` is on `PATH`, Git auto-discovers it as a subcommand, so
`git from <repo>` is equivalent to `git-from <repo>`.

Requirements: `bash` 3.2+, `git`, `rsync`, `mktemp`.

## Usage

```
git from <source> [options]
```

Where `<source>` is anything `git clone` accepts (URL, local path, etc.).

| Option | Description |
| --- | --- |
| `--source <repo>` | Source repo (alternative to the positional argument). |
| `--target <dir>` | Destination directory. Default: current working directory. |
| `--include <pattern>` | File / path / glob to include. Repeatable. |
| `--exclude <pattern>` | File / path / glob to exclude. Repeatable. |
| `--perform <command>` | Bash command to run after copying. Repeatable. |
| `--using <file>` | Load directives from this `.gitfrom` instead of the source repo's. |
| `--force` | Overwrite existing target files; with `$GIT_FROM_CLONE_DIR`, pull latest into an existing clone instead of erroring. |
| `--keep <strategy>` | Conflict-resolution strategy on existing target files. `ours` (alias: `left`) keeps existing files and only copies missing ones. `theirs` (alias: `right`) lets the source overwrite. |
| `--help` | Print usage. |
| `--version` | Print version. |

### Environment

- `GIT_FROM_SOURCE` — default source repo. Used when no positional
  argument, `--source`, or `--using` `source=` directive supplies one.
  Lowest-priority source mechanism.
- `GIT_FROM_TARGET` — default target directory. Used when neither
  `--target` nor a config `target=` directive supplies one. Overrides the
  implicit `$PWD` default.
- `GIT_FROM_CLONE_DIR` — directory to clone into. Defaults to a fresh
  `mktemp -d` that is removed on exit. When set, the directory is left
  intact on exit. Takes priority over `GIT_FROM_CLONE_ROOT`.
- `GIT_FROM_CLONE_ROOT` — root directory for structured clones. When set,
  the clone path is computed as `$GIT_FROM_CLONE_ROOT/<host>/<path>`.
  Only SSH (`git@host:path`) and HTTPS URLs are supported for path
  derivation. Existing clones with a matching `origin` are silently reused
  without `--force`; with `--force`, `git pull --ff-only` refreshes the
  clone first.
- `GIT_FROM_DEPTH` — clone depth passed to `git clone --depth`. Defaults
  to `1` (shallow clone). Set to `0` or empty for a full (unshallow) clone.
- `GIT_FROM_DEBUG` — when set to any non-empty value, `git-from` writes
  verbose debugging information to stderr: the resolved source and target,
  the clone directory, the merged include / exclude / perform arrays, the
  rsync filter args, and each perform command before it runs.
- `GIT_PREFIX` — set automatically by `git` when running a `!`-prefixed
  alias. Git changes the working directory to the top of the worktree
  before invoking the alias and exposes the user's original directory
  (relative to the worktree root) in `GIT_PREFIX`. `git-from` honors it by
  restoring that directory before resolving paths, so a wrapper alias like

  ```
  use = "!f() { git from --using $HOME/.gituse/$1; }; f"
  ```

  behaves the same regardless of which subdirectory of a repo the user
  invoked it from.

## The `.gitfrom` file

A `.gitfrom` file lives at the root of a source repo and contains the same
options you would pass on the command line, one `key=value` per line. Blank
lines and `#` comments are ignored. Repeated keys accumulate.

```ini
# Example: ship our Claude config but not local secrets.
include=.claude
exclude=.claude/settings.local.json
perform=ls $TARGET/.claude/skills
perform=echo Done
```

Recognized keys: `include`, `exclude`, `perform`, `source`, `target`, `keep`.

A `source=` directive inside a `--using` file supplies the source to clone
when no positional argument and no `--source` were given. Precedence:
positional > `--source` > `--using` file's `source=`. The source repo's own
`.gitfrom` cannot supply this — `git-from` would have to clone the repo to
read it.

## Override rules

1. If **any** directive flag (`--include`, `--exclude`, `--perform`,
   `--source`, `--target`) is passed on the command line, the source
   repo's `.gitfrom` is **not** loaded at all.
2. `--using <file>` replaces the source `.gitfrom` entirely.
3. CLI flags always win over values from `--using`.
4. The `.git` directory is excluded by default. Pass `--include .git` (or
   put `include=.git` in a config) to copy it.

**Source precedence (highest to lowest):**
positional argument → `--source` → `--using` file's `source=` → `$GIT_FROM_SOURCE` → error.

**Target precedence (highest to lowest):**
`--target` → config file's `target=` → `$GIT_FROM_TARGET` → `$PWD`.

## Conflict resolution

By default, `git-from` refuses to run if any file it would copy already
exists in the target. You opt into a different policy in one of two ways:

| Invocation | Conflict behavior | `$GIT_FROM_CLONE_DIR` reuse |
| --- | --- | --- |
| (none) | Refuse, exit 1 | Refuse, exit 1 |
| `--force` | Overwrite (right wins) | Reuse + `git pull --ff-only` |
| `--keep ours` (or `left`) | Skip existing files; only copy missing ones | Refuse |
| `--keep theirs` (or `right`) | Overwrite (right wins) | Refuse |
| `--keep <strategy> --force` | As above for the strategy | Reuse + pull |

`--force` and `--keep` are independent: `--force` controls whether
`git-from` is allowed to override safety checks (target overwrite refusal
**and** clone-dir reuse refusal); `--keep` selects the merge strategy
applied to file conflicts. Use them together when you want both — e.g.
`--keep ours --force` to layer missing files into a target while reusing
a long-lived `$GIT_FROM_CLONE_DIR`.

The strategy can also be set in a `.gitfrom` config file via `keep=ours`
(or `keep=theirs` / `keep=left` / `keep=right`). CLI `--keep` always wins
over a config-supplied value.

## Default behavior

With no `.gitfrom` and no flags, `git from <repo>` copies the entire repo
(minus `.git`) into the current working directory.

## `perform` and the trust model

Each `perform` directive is executed verbatim with `bash -c` after all file
copying is complete. `$SOURCE` (the clone directory) and `$TARGET` (the
destination) are exported, and the parent environment is inherited.

**Running `git from` against an untrusted source repo will execute arbitrary
commands from that repo's `.gitfrom`.** This is by design — `perform` is what
makes the tool useful for installing skills and scaffolding — but treat
`git from <untrusted-repo>` the same way you would treat `curl ... | bash`.

## Examples

Use the source `.gitfrom` defaults:

```sh
git from https://example.com/claude-skill-repo.git
```

Override defaults entirely from the CLI:

```sh
git from claude-skill-repo.git --target ~ --include .claude
```

Use a local config file as the directive set:

```sh
git from claude-skill-repo.git --using ~/.gitfrom/claude
```

Reuse a long-lived clone (with `--force` to pull latest):

```sh
GIT_FROM_CLONE_DIR=~/.cache/git-from/claude \
  git from https://example.com/claude-skill-repo.git --force
```

Layer missing files into a target without disturbing customizations
(left-precedence merge):

```sh
git from claude-skill-repo.git --keep ours
```

Update an installed scaffold in place (right-precedence merge, no
clone-dir reuse):

```sh
git from claude-skill-repo.git --keep theirs
```

## Tests

```sh
bats tests/
```

CI runs the same suite on every push (see `.gitlab-ci.yml`).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the project layout, the dev
loop, the coding conventions `bin/git-from` follows, and the recipe for
adding new flags or `.gitfrom` directives. Participation in the project
is governed by the [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## Founder

- [@alnewkirk](https://alnewkirk.com)

## Support

For support, feel free to report an issue using the issue tracker.

## License

[MIT](/LICENSE)
