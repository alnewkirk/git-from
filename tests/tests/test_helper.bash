#!/usr/bin/env bash
# Shared bats helpers for git-from tests.

GIT_FROM_BIN="${BATS_TEST_DIRNAME}/../bin/git-from"

# Per-test scratch dir, cleaned up automatically.
common_setup() {
    BATS_TMPDIR_TEST="$(mktemp -d)"
    export BATS_TMPDIR_TEST
}

common_teardown() {
    if [ -n "${BATS_TMPDIR_TEST:-}" ] && [ -d "$BATS_TMPDIR_TEST" ]; then
        rm -rf "$BATS_TMPDIR_TEST"
    fi
    unset GIT_FROM_CLONE_DIR GIT_FROM_CLONE_ROOT GIT_FROM_DEBUG GIT_FROM_DEPTH GIT_FROM_SOURCE GIT_FROM_TARGET GIT_PREFIX
}

# make_fixture_repo <name> — create a git repo under $BATS_TMPDIR_TEST/<name>
# with a known file layout. Echoes the repo path.
make_fixture_repo() {
    local name="$1"
    local repo="$BATS_TMPDIR_TEST/$name"
    mkdir -p "$repo"
    (
        cd "$repo"
        git init -q
        mkdir -p .claude/skills sub
        echo a > .claude/skills/a.txt
        echo b > .claude/skills/b.txt
        echo secret > .claude/settings.local.json
        echo c > sub/c.txt
        echo readme > README.md
        git add -A
        git -c user.email=t@t -c user.name=t commit -q -m init
    )
    printf '%s' "$repo"
}

# write_gitfrom <repo> <body>
write_gitfrom() {
    local repo="$1"
    local body="$2"
    printf '%s\n' "$body" > "$repo/.gitfrom"
    (
        cd "$repo"
        git add .gitfrom
        git -c user.email=t@t -c user.name=t commit -q -m gitfrom
    )
}

make_target() {
    local t="$BATS_TMPDIR_TEST/target_$$_$RANDOM"
    mkdir -p "$t"
    printf '%s' "$t"
}
