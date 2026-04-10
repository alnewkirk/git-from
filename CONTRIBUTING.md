# Contributing to git-from

Thanks for your interest in improving `git-from`. This document covers the
project layout, the dev loop, the coding conventions the script follows,
and the recipe for adding new flags or `.gitfrom` directives.

## Quick start

```sh
git clone <this-repo>
cd git-from

# Install bats (the test runner) — macOS:
brew install bats-core
# Or Debian/Ubuntu:
sudo apt-get install bats

# Run the full test suite (~57 tests, ~30s).
bats tests/

# Smoke-check the script itself.
bash -n bin/git-from
bin/git-from --help
```

`git-from` has only three runtime dependencies: `bash` 3.2+, `git`, and
`rsync` (`mktemp` is part of coreutils on every supported platform). No
build step, no package manager, no transpiler. Edit the script, run the
tests, ship.

## Project layout

```
bin/git-from              # the entire CLI — one self-contained Bash script
tests/git-from.bats       # the bats test suite (one test per behavior)
tests/test_helper.bash    # shared bats helpers (fixture repos, temp dirs, cleanup)
.gitfrom                  # the project's own .gitfrom (dogfood example)
README.md                 # user-facing docs
CONTRIBUTING.md           # this file
CODE_OF_CONDUCT.md        # community guidelines
.gitlab-ci.yml            # CI: syntax check + bats run on Ubuntu
```

There is intentionally no `src/`, no library directory, no build system.
The script is the artifact; everything else exists to verify or document
it.

## Coding conventions

`bin/git-from` follows the **bash-cli** skill style. The conventions are
load-bearing — please match them when adding code.

### File structure

The script is laid out in this exact order, and new code should slot into
the right section rather than being appended at random:

1. Shebang + `set -euo pipefail`
2. Program variables (`GITFROM_VARS_PROG`, `GITFROM_VARS_SVER`, …)
3. Path / configuration variables, all overridable via environment
4. Runtime state (CLI-collected arrays, file-collected arrays, resolved arrays)
5. Utility functions (`gitfrom_set_error_message`, `gitfrom_set_debug`, validators)
6. Argument parsing & config loading
7. Source / target / clone resolution
8. Copy & perform
9. Command functions (`gitfrom_cmd_*`)
10. Dispatch block at the very bottom

### Naming

| Kind | Convention | Example |
| --- | --- | --- |
| Program-scoped runtime state | `GITFROM_VARS_*` | `GITFROM_VARS_CLI_INCLUDES` |
| Path / config defaults | `GITFROM_PATH_*` | `GITFROM_PATH_CLONE_DIR` |
| Mutator / action function | `gitfrom_set_*` | `gitfrom_set_clone_source` |
| Pure getter / validator function | `gitfrom_get_*` | `gitfrom_get_input_for_keep` |
| Top-level command function | `gitfrom_cmd_*` | `gitfrom_cmd_run` |

All function names are lowercase with underscores. All globals use the
uppercase prefix above so they cannot collide with environment variables
the script reads (`GIT_FROM_*`, `GIT_PREFIX`).

### Validators

Every CLI-flag value passes through a validator. Validators:

- Take the value as their argument.
- Echo the validated (and normalized) value to stdout on success.
- Print an error to stderr and `return 1` on failure.

The caller uses short-circuit error handling so the script never proceeds
on a bad value:

```sh
GITFROM_VARS_CLI_KEEP=$(gitfrom_get_input_for_keep "$2") \
  || gitfrom_set_error_message "--keep value invalid"
```

This pattern relies on the assignment being a top-level statement (not
`local x=$(...)`, which masks the substitution exit code). When you need
a local variable, declare and assign on separate lines:

```sh
local _v
_v=$(gitfrom_get_input_for_value "--include" "$2") \
  || gitfrom_set_error_message "--include value cannot be empty"
```

### Errors

There is exactly one error path: `gitfrom_set_error_message`. Use it for
every fatal condition. It writes a single line to stderr in a consistent
format (`git-from: error: <message>`) and exits with the given code
(default `1`; pass `2` to mean "missing input, show usage").

### Debug output

`GIT_FROM_DEBUG=1` enables verbose tracing on stderr. When you add new
control flow worth tracing (a new resolution step, a new precedence path,
a new rsync flag injected), add a `gitfrom_set_debug` call describing
*what was decided and why*. Match the existing format:

```
git-from: debug: <subject> resolved from <mechanism>: <value>
```

For arrays, use `gitfrom_set_debug_array` so each element is indexed.

### `set -u` and empty arrays

`set -u` is on, and bash 3.2 (the macOS default) has known foot-guns
around empty array expansion. Use the safe idiom whenever an array might
be empty:

```sh
gitfrom_set_debug_array "include" "${GITFROM_VARS_INCLUDES[@]+"${GITFROM_VARS_INCLUDES[@]}"}"
```

`"${arr[@]+"${arr[@]}"}"` expands to nothing when the array is empty,
instead of erroring under `set -u`. Plain `"${arr[@]}"` is fine when you
have already gated the use behind a length check
(`[ "${#arr[@]}" -gt 0 ]`).

## Adding a new CLI flag

`--keep` is a clean reference for the full pipeline (CLI flag + config
directive + precedence + rsync wiring + tests). The recipe:

1. **Add runtime state.** Declare a `GITFROM_VARS_CLI_<NAME>` in the runtime
   state block at the top of the script. If the flag should also be
   readable from `.gitfrom`, add a matching `GITFROM_VARS_FILE_<NAME>` and
   a final resolved `GITFROM_VARS_<NAME>`.
2. **Write a validator.** Add `gitfrom_get_input_for_<name>` next to the
   other validators. Normalize aliases (e.g. `left` → `ours`) inside the
   validator so the rest of the script only sees canonical values.
3. **Parse the flag.** Add both `--name` and `--name=value` cases to
   `gitfrom_set_parse_args`. If the flag should suppress loading of the
   source `.gitfrom`, set `GITFROM_VARS_CLI_HAS_DIRECTIVE=1` (only do
   this for filter directives like `--include`, not for behavior modifiers
   like `--force`/`--keep`).
4. **Parse the config key** (if applicable) by adding a branch to the
   `case "$key" in ... esac` inside `gitfrom_set_parse_config`.
5. **Resolve precedence.** Add a CLI > config (> env > default) cascade
   to `gitfrom_set_resolve_directives`. Emit a `gitfrom_set_debug` line
   announcing which mechanism supplied the value.
6. **Use the value.** Wire it into `gitfrom_set_rsync_args`,
   `gitfrom_set_preflight_check`, `gitfrom_set_run_performs`, or
   wherever the flag's behavior actually fires.
7. **Document.** Update the help text in `gitfrom_cmd_get_help` and the
   matching section of `README.md`.
8. **Test.** Add bats coverage for at least the happy path, every value
   alias, an invalid value, and the precedence rule (CLI wins over
   config, etc.).

## Adding a new environment variable

The same recipe applies, with two adjustments:

- Read the env var once at the top of the script into a `GITFROM_PATH_*`
  or `GITFROM_VARS_*` variable using the `${VAR:-}` form so `set -u`
  doesn't trip on an unset value.
- `unset` it in `tests/test_helper.bash`'s `common_teardown` so tests
  don't leak state between runs.

Then thread it into the precedence cascade in
`gitfrom_set_resolve_directives` (or wherever it logically belongs).

## Tests

The test suite uses [bats-core](https://github.com/bats-core/bats-core).
Conventions:

- **One behavior per test.** If a test description needs the word
  "and", split it.
- **Use the helpers.** `make_fixture_repo` builds a known git repo,
  `make_target` mints a clean target dir, `write_gitfrom` adds a config
  file to a fixture. They're defined in `tests/test_helper.bash`.
- **Each test is hermetic.** Helpers use per-test temp dirs that
  `common_teardown` cleans up. Never write outside `$BATS_TMPDIR_TEST`.
- **Cover the matrix, not the line count.** When you add a flag with N
  value forms and M precedence layers, the test count grows by roughly
  N + M. That's the right shape; don't try to consolidate.
- **Watch for fixture-content collisions.** When asserting "file was
  copied" or "file was skipped", make sure source and target file
  contents have *different sizes*. rsync's quick-check skips files
  whose size and mtime match, which can mask real bugs (the preflight
  dry-run uses `-I` to defeat this, but the real copy still relies on
  rsync's quick-check).

Run the suite locally before pushing:

```sh
bats tests/
```

CI runs the same command on every push (see `.gitlab-ci.yml`).

## Submitting changes

- Keep diffs focused. One feature or one bug fix per merge request.
- Update `README.md` and the `--help` text in lock-step with any
  user-visible change.
- Add bats coverage for every new behavior. A change without a test is
  almost always wrong.
- The commit message should explain *why*, not just *what*. The diff
  already shows what.

## Code of Conduct

Participation in this project is governed by
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
