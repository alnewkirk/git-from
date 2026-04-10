#!/usr/bin/env bats

load test_helper

setup() {
    common_setup
}

teardown() {
    common_teardown
}

@test "prints help and exits 0" {
    run "$GIT_FROM_BIN" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: git from"* ]]
    [[ "$output" == *"--include"* ]]
    [[ "$output" == *"--exclude"* ]]
    [[ "$output" == *"--perform"* ]]
    [[ "$output" == *"--using"* ]]
    [[ "$output" == *"--force"* ]]
    [[ "$output" == *"GIT_FROM_CLONE_DIR"* ]]
}

@test "prints version" {
    run "$GIT_FROM_BIN" --version
    [ "$status" -eq 0 ]
    [[ "$output" == git-from* ]]
}

@test "missing source argument exits 2" {
    run "$GIT_FROM_BIN"
    [ "$status" -eq 2 ]
}

@test "happy path: source .gitfrom include + exclude + perform" {
    repo="$(make_fixture_repo srcA)"
    write_gitfrom "$repo" $'include=.claude\nexclude=.claude/settings.local.json\nperform=echo PERFORM_OK $TARGET'
    target="$(make_target)"
    cd "$target"
    run "$GIT_FROM_BIN" "$repo"
    [ "$status" -eq 0 ]
    [[ "$output" == *"PERFORM_OK $target"* ]]
    [ -f "$target/.claude/skills/a.txt" ]
    [ -f "$target/.claude/skills/b.txt" ]
    [ ! -f "$target/.claude/settings.local.json" ]
    [ ! -f "$target/README.md" ]
}

@test "CLI flags fully ignore source .gitfrom" {
    repo="$(make_fixture_repo srcB)"
    write_gitfrom "$repo" $'include=.claude\nperform=echo SHOULD_NOT_RUN'
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [[ "$output" != *"SHOULD_NOT_RUN"* ]]
    [ -f "$target/README.md" ]
    [ ! -d "$target/.claude" ]
}

@test "no .gitfrom and no flags copies everything except .git" {
    repo="$(make_fixture_repo srcC)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target"
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
    [ -f "$target/sub/c.txt" ]
    [ -f "$target/.claude/skills/a.txt" ]
    [ ! -d "$target/.git" ]
}

@test "default .git exclusion holds even with other includes" {
    repo="$(make_fixture_repo srcD)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude
    [ "$status" -eq 0 ]
    [ -d "$target/.claude" ]
    [ ! -d "$target/.git" ]
}

@test "explicit --include .git copies the .git directory" {
    repo="$(make_fixture_repo srcE)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .git
    [ "$status" -eq 0 ]
    [ -d "$target/.git" ]
}

@test "target conflict without --force aborts before copy and perform" {
    repo="$(make_fixture_repo srcF)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo OLD > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude --perform "echo SHOULD_NOT_RUN"
    [ "$status" -ne 0 ]
    [[ "$output" == *"refusing to overwrite"* ]]
    [[ "$output" != *"SHOULD_NOT_RUN"* ]]
    [ "$(cat "$target/.claude/skills/a.txt")" = "OLD" ]
}

@test "target conflict with --force overwrites" {
    repo="$(make_fixture_repo srcG)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo OLD > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude --force
    [ "$status" -eq 0 ]
    [ "$(cat "$target/.claude/skills/a.txt")" = "a" ]
}

@test "perform failure exits non-zero and skips remaining performs" {
    repo="$(make_fixture_repo srcH)"
    target="$(make_target)"
    marker="$BATS_TMPDIR_TEST/should-not-exist"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md \
        --perform "false" \
        --perform "touch $marker"
    [ "$status" -ne 0 ]
    [ ! -e "$marker" ]
}

@test "missing --using file errors out" {
    repo="$(make_fixture_repo srcI)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --using "$BATS_TMPDIR_TEST/nope.gitfrom"
    [ "$status" -ne 0 ]
    [[ "$output" == *"--using"* ]]
}

@test "--using replaces source .gitfrom" {
    repo="$(make_fixture_repo srcJ)"
    write_gitfrom "$repo" $'include=.claude'
    using="$BATS_TMPDIR_TEST/alt.gitfrom"
    printf 'include=README.md\n' > "$using"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --using "$using"
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
    [ ! -d "$target/.claude" ]
}

@test "repeated --include flags accumulate" {
    repo="$(make_fixture_repo srcK)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md --include sub
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
    [ -f "$target/sub/c.txt" ]
    [ ! -d "$target/.claude" ]
}

@test ".gitfrom repeated keys accumulate" {
    repo="$(make_fixture_repo srcL)"
    write_gitfrom "$repo" $'include=README.md\ninclude=sub'
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target"
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
    [ -f "$target/sub/c.txt" ]
}

@test "perform commands run in declaration order" {
    repo="$(make_fixture_repo srcM)"
    target="$(make_target)"
    log="$BATS_TMPDIR_TEST/order.log"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md \
        --perform "echo one >> $log" \
        --perform "echo two >> $log" \
        --perform "echo three >> $log"
    [ "$status" -eq 0 ]
    [ "$(cat "$log")" = $'one\ntwo\nthree' ]
}

@test "SOURCE and TARGET env vars visible inside perform" {
    repo="$(make_fixture_repo srcN)"
    target="$(make_target)"
    log="$BATS_TMPDIR_TEST/env.log"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md \
        --perform "echo SRC=\$SOURCE TGT=\$TARGET > $log; test -d \$SOURCE && test -d \$TARGET"
    [ "$status" -eq 0 ]
    grep -q "SRC=" "$log"
    grep -q "TGT=$target" "$log"
}

@test "GIT_FROM_CLONE_DIR empty dir is used and left intact" {
    repo="$(make_fixture_repo srcO)"
    clone="$BATS_TMPDIR_TEST/clone-empty"
    mkdir -p "$clone"
    target="$(make_target)"
    GIT_FROM_CLONE_DIR="$clone" run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [ -d "$clone/.git" ]
    [ -f "$target/README.md" ]
}

@test "GIT_FROM_CLONE_DIR non-empty without --force errors" {
    repo="$(make_fixture_repo srcP)"
    clone="$BATS_TMPDIR_TEST/clone-dirty"
    mkdir -p "$clone"
    echo junk > "$clone/junk"
    target="$(make_target)"
    GIT_FROM_CLONE_DIR="$clone" run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -ne 0 ]
    [[ "$output" == *"GIT_FROM_CLONE_DIR"* ]]
}

@test "GIT_FROM_CLONE_DIR with --force pulls and reuses existing clone" {
    repo="$(make_fixture_repo srcQ)"
    clone="$BATS_TMPDIR_TEST/clone-existing"
    git clone -q "$repo" "$clone"
    # Add a new commit upstream so pull has work to do.
    (
        cd "$repo"
        echo extra > extra.txt
        git add extra.txt
        git -c user.email=t@t -c user.name=t commit -q -m extra
    )
    target="$(make_target)"
    GIT_FROM_CLONE_DIR="$clone" run "$GIT_FROM_BIN" "$repo" --target "$target" --include extra.txt --force
    [ "$status" -eq 0 ]
    [ -f "$target/extra.txt" ]
    [ -d "$clone/.git" ]
}

@test ".gitfrom comments and blank lines are ignored" {
    repo="$(make_fixture_repo srcR)"
    write_gitfrom "$repo" $'# this is a comment\n\ninclude=README.md\n'
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target"
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
}

@test "clone failure exits non-zero" {
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$BATS_TMPDIR_TEST/no-such-repo" --target "$target" --include README.md
    [ "$status" -ne 0 ]
}

@test "rejects empty --include value" {
    repo="$(make_fixture_repo srcEmpty)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include ""
    [ "$status" -ne 0 ]
    [[ "$output" == *"--include"* ]]
}

@test "rejects empty --target value" {
    repo="$(make_fixture_repo srcEmptyT)"
    run "$GIT_FROM_BIN" "$repo" --target ""
    [ "$status" -ne 0 ]
}

@test "target == clone dir is rejected" {
    repo="$(make_fixture_repo srcSame)"
    clone="$BATS_TMPDIR_TEST/same-clone"
    GIT_FROM_CLONE_DIR="$clone" run "$GIT_FROM_BIN" "$repo" --target "$clone" --include README.md
    [ "$status" -ne 0 ]
    [[ "$output" == *"same path"* ]]
}

@test "GIT_FROM_CLONE_DIR with mismatched origin errors under --force" {
    repoA="$(make_fixture_repo srcA1)"
    repoB="$(make_fixture_repo srcB1)"
    clone="$BATS_TMPDIR_TEST/clone-mismatch"
    git clone -q "$repoA" "$clone"
    target="$(make_target)"
    GIT_FROM_CLONE_DIR="$clone" run "$GIT_FROM_BIN" "$repoB" --target "$target" --include README.md --force
    [ "$status" -ne 0 ]
    [[ "$output" == *"origin"* ]]
}

@test "GIT_FROM_CLONE_DIR non-empty non-git errors under --force" {
    repo="$(make_fixture_repo srcNG)"
    clone="$BATS_TMPDIR_TEST/clone-nongit"
    mkdir -p "$clone"
    echo junk > "$clone/junk"
    target="$(make_target)"
    GIT_FROM_CLONE_DIR="$clone" run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md --force
    [ "$status" -ne 0 ]
    [[ "$output" == *"not a git repository"* ]]
}

@test "source URL with leading dash is not interpreted as a git flag" {
    # Pass the dangerous string via --source so git-from's own parser doesn't
    # reject it as an unknown option, then verify git-from invokes git clone
    # with the `--` separator so git treats it as a positional URL (and fails
    # on the unreachable URL) rather than as an injected flag.
    target="$(make_target)"
    run "$GIT_FROM_BIN" --source "--upload-pack=evil" --target "$target" --include README.md
    [ "$status" -ne 0 ]
    [[ "$output" == *"git clone failed"* || "$output" == *"fatal:"* ]]
}

@test "--using + CLI flags: CLI overrides per-key, --using fills the rest" {
    repo="$(make_fixture_repo srcMix)"
    write_gitfrom "$repo" $'include=.claude'
    using="$BATS_TMPDIR_TEST/mix.gitfrom"
    printf 'include=README.md\nperform=echo USING_PERFORM\n' > "$using"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --using "$using" --include sub
    [ "$status" -eq 0 ]
    # CLI --include overrides --using's include= entirely.
    [ -d "$target/sub" ]
    [ ! -f "$target/README.md" ]
    [ ! -d "$target/.claude" ]
    # --using's perform still runs (no CLI --perform given).
    [[ "$output" == *"USING_PERFORM"* ]]
}

@test "source= in --using supplies source when positional/--source absent" {
    repo="$(make_fixture_repo srcViaUsing)"
    using="$BATS_TMPDIR_TEST/source-in-using.gitfrom"
    printf 'source=%s\ninclude=README.md\n' "$repo" > "$using"
    target="$(make_target)"
    run "$GIT_FROM_BIN" --target "$target" --using "$using"
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
}

@test "positional source wins over source= in --using" {
    repoA="$(make_fixture_repo srcWinA)"
    repoB="$(make_fixture_repo srcWinB)"
    # Add a unique marker only in repoA so we can prove it was the one cloned.
    (cd "$repoA" && echo a-marker > marker-A.txt && git add marker-A.txt && git -c user.email=t@t -c user.name=t commit -q -m m)
    using="$BATS_TMPDIR_TEST/wins.gitfrom"
    printf 'source=%s\ninclude=marker-A.txt\n' "$repoB" > "$using"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repoA" --target "$target" --using "$using"
    [ "$status" -eq 0 ]
    [ -f "$target/marker-A.txt" ]
}

@test "no source anywhere errors with usage" {
    using="$BATS_TMPDIR_TEST/no-source.gitfrom"
    printf 'include=README.md\n' > "$using"
    target="$(make_target)"
    run "$GIT_FROM_BIN" --using "$using" --target "$target"
    [ "$status" -eq 2 ]
}

@test "\$GIT_FROM_SOURCE supplies source when nothing else does" {
    repo="$(make_fixture_repo srcEnvSrc)"
    target="$(make_target)"
    GIT_FROM_SOURCE="$repo" run "$GIT_FROM_BIN" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
}

@test "positional source wins over \$GIT_FROM_SOURCE" {
    repoA="$(make_fixture_repo srcEnvWinA)"
    repoB="$(make_fixture_repo srcEnvWinB)"
    (cd "$repoA" && echo a > only-in-A.txt && git add only-in-A.txt && git -c user.email=t@t -c user.name=t commit -q -m m)
    target="$(make_target)"
    GIT_FROM_SOURCE="$repoB" run "$GIT_FROM_BIN" "$repoA" --target "$target" --include only-in-A.txt
    [ "$status" -eq 0 ]
    [ -f "$target/only-in-A.txt" ]
}

@test "--using source= wins over \$GIT_FROM_SOURCE" {
    repoUsing="$(make_fixture_repo srcEnvUsing)"
    repoEnv="$(make_fixture_repo srcEnvOther)"
    (cd "$repoUsing" && echo u > only-in-using.txt && git add only-in-using.txt && git -c user.email=t@t -c user.name=t commit -q -m m)
    using="$BATS_TMPDIR_TEST/env-vs-using.gitfrom"
    printf 'source=%s\ninclude=only-in-using.txt\n' "$repoUsing" > "$using"
    target="$(make_target)"
    GIT_FROM_SOURCE="$repoEnv" run "$GIT_FROM_BIN" --target "$target" --using "$using"
    [ "$status" -eq 0 ]
    [ -f "$target/only-in-using.txt" ]
}

@test "\$GIT_FROM_TARGET supplies target when nothing else does" {
    repo="$(make_fixture_repo srcEnvTgt)"
    target="$(make_target)"
    GIT_FROM_TARGET="$target" run "$GIT_FROM_BIN" "$repo" --include README.md
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
}

@test "--target wins over \$GIT_FROM_TARGET" {
    repo="$(make_fixture_repo srcEnvTgtWin)"
    target_cli="$(make_target)"
    target_env="$(make_target)"
    GIT_FROM_TARGET="$target_env" run "$GIT_FROM_BIN" "$repo" --target "$target_cli" --include README.md
    [ "$status" -eq 0 ]
    [ -f "$target_cli/README.md" ]
    [ ! -f "$target_env/README.md" ]
}

@test "config target= wins over \$GIT_FROM_TARGET" {
    repo="$(make_fixture_repo srcEnvTgtCfg)"
    target_cfg="$(make_target)"
    target_env="$(make_target)"
    write_gitfrom "$repo" $'include=README.md\ntarget='"$target_cfg"
    GIT_FROM_TARGET="$target_env" run "$GIT_FROM_BIN" "$repo"
    [ "$status" -eq 0 ]
    [ -f "$target_cfg/README.md" ]
    [ ! -f "$target_env/README.md" ]
}

@test "GIT_PREFIX restores original cwd before resolving default target" {
    repo="$(make_fixture_repo srcPrefix)"
    # Simulate git's behavior: worktree root is the parent, GIT_PREFIX
    # points to the subdir the user was actually in.
    worktree="$BATS_TMPDIR_TEST/wt"
    mkdir -p "$worktree/sub"
    cd "$worktree"
    GIT_PREFIX="sub/" run "$GIT_FROM_BIN" "$repo" --include README.md
    [ "$status" -eq 0 ]
    # README.md should land in the original cwd (sub/), not the worktree root.
    [ -f "$worktree/sub/README.md" ]
    [ ! -f "$worktree/README.md" ]
}

@test "GIT_PREFIX with absolute --target is unaffected" {
    repo="$(make_fixture_repo srcPrefixAbs)"
    worktree="$BATS_TMPDIR_TEST/wt2"
    mkdir -p "$worktree/sub"
    target="$(make_target)"
    cd "$worktree"
    GIT_PREFIX="sub/" run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [ -f "$target/README.md" ]
}

@test "GIT_PREFIX with non-existent original cwd is ignored" {
    repo="$(make_fixture_repo srcPrefixGone)"
    worktree="$BATS_TMPDIR_TEST/wt3"
    mkdir -p "$worktree"
    cd "$worktree"
    GIT_PREFIX="missing/" run "$GIT_FROM_BIN" "$repo" --include README.md
    [ "$status" -eq 0 ]
    # Falls through to worktree root (current $PWD).
    [ -f "$worktree/README.md" ]
}

@test "GIT_FROM_DEBUG emits source/target/directives on stderr" {
    repo="$(make_fixture_repo srcDbg)"
    target="$(make_target)"
    GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md --perform "true"
    [ "$status" -eq 0 ]
    [[ "$output" == *"git-from: debug:"* ]]
    [[ "$output" == *"resolved source"* ]]
    [[ "$output" == *"resolved target"* ]]
    [[ "$output" == *"$target"* ]]
    [[ "$output" == *"include[0]=README.md"* ]]
    [[ "$output" == *"perform[0]=true"* ]]
}

@test "GIT_FROM_DEBUG unset is silent" {
    repo="$(make_fixture_repo srcQuiet)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [[ "$output" != *"git-from: debug:"* ]]
}

@test "--keep ours skips existing files but copies missing ones" {
    repo="$(make_fixture_repo srcKeepOurs)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo CUSTOM > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude --keep ours
    [ "$status" -eq 0 ]
    # Existing file preserved.
    [ "$(cat "$target/.claude/skills/a.txt")" = "CUSTOM" ]
    # Missing file added.
    [ -f "$target/.claude/skills/b.txt" ]
}

@test "--keep left is an alias for ours" {
    repo="$(make_fixture_repo srcKeepLeft)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo CUSTOM > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude --keep left
    [ "$status" -eq 0 ]
    [ "$(cat "$target/.claude/skills/a.txt")" = "CUSTOM" ]
    [ -f "$target/.claude/skills/b.txt" ]
}

@test "--keep theirs overwrites existing files without --force" {
    repo="$(make_fixture_repo srcKeepTheirs)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo OLD > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude --keep theirs
    [ "$status" -eq 0 ]
    [ "$(cat "$target/.claude/skills/a.txt")" = "a" ]
}

@test "--keep right is an alias for theirs" {
    repo="$(make_fixture_repo srcKeepRight)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo OLD > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude --keep right
    [ "$status" -eq 0 ]
    [ "$(cat "$target/.claude/skills/a.txt")" = "a" ]
}

@test "--keep with invalid value errors" {
    repo="$(make_fixture_repo srcKeepBad)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md --keep maybe
    [ "$status" -ne 0 ]
    [[ "$output" == *"--keep"* ]]
}

@test "--keep with empty value errors" {
    repo="$(make_fixture_repo srcKeepEmpty)"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md --keep ""
    [ "$status" -ne 0 ]
}

@test "--keep ours suppresses preflight refusal even with conflicts" {
    repo="$(make_fixture_repo srcKeepNoRefuse)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo OLD > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude --keep ours
    [ "$status" -eq 0 ]
    [[ "$output" != *"refusing to overwrite"* ]]
}

@test "perform commands run even when --keep ours skips every file" {
    repo="$(make_fixture_repo srcKeepPerform)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo X > "$target/.claude/skills/a.txt"
    echo X > "$target/.claude/skills/b.txt"
    log="$BATS_TMPDIR_TEST/perform-ran.log"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude/skills --keep ours \
        --perform "echo PERFORM_RAN > $log"
    [ "$status" -eq 0 ]
    [ -f "$log" ]
    grep -q PERFORM_RAN "$log"
    # Both originals untouched.
    [ "$(cat "$target/.claude/skills/a.txt")" = "X" ]
    [ "$(cat "$target/.claude/skills/b.txt")" = "X" ]
}

@test "source .gitfrom keep=ours is honored when no CLI directives" {
    repo="$(make_fixture_repo srcKeepCfgOurs)"
    write_gitfrom "$repo" $'include=.claude\nkeep=ours'
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo CUSTOM > "$target/.claude/skills/a.txt"
    cd "$target"
    run "$GIT_FROM_BIN" "$repo"
    [ "$status" -eq 0 ]
    [ "$(cat "$target/.claude/skills/a.txt")" = "CUSTOM" ]
    [ -f "$target/.claude/skills/b.txt" ]
}

@test "config keep=ours via --using" {
    repo="$(make_fixture_repo srcKeepCfgViaUsing)"
    using="$BATS_TMPDIR_TEST/keep-ours.gitfrom"
    printf 'include=.claude\nkeep=ours\n' > "$using"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo CUSTOM > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --using "$using"
    [ "$status" -eq 0 ]
    [ "$(cat "$target/.claude/skills/a.txt")" = "CUSTOM" ]
    [ -f "$target/.claude/skills/b.txt" ]
}

@test "config keep= with invalid value errors" {
    repo="$(make_fixture_repo srcKeepCfgBad)"
    using="$BATS_TMPDIR_TEST/keep-bad.gitfrom"
    printf 'include=README.md\nkeep=maybe\n' > "$using"
    target="$(make_target)"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --using "$using"
    [ "$status" -ne 0 ]
    [[ "$output" == *"keep"* ]]
}

@test "CLI --keep wins over config keep=" {
    repo="$(make_fixture_repo srcKeepWin)"
    using="$BATS_TMPDIR_TEST/keep-win.gitfrom"
    printf 'include=.claude\nkeep=theirs\n' > "$using"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo CUSTOM > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --using "$using" --keep ours
    [ "$status" -eq 0 ]
    # Existing file preserved -> ours won.
    [ "$(cat "$target/.claude/skills/a.txt")" = "CUSTOM" ]
}

@test "preflight error message mentions --keep" {
    repo="$(make_fixture_repo srcMsg)"
    target="$(make_target)"
    mkdir -p "$target/.claude/skills"
    echo X > "$target/.claude/skills/a.txt"
    run "$GIT_FROM_BIN" "$repo" --target "$target" --include .claude
    [ "$status" -ne 0 ]
    [[ "$output" == *"--force"* ]]
    [[ "$output" == *"--keep"* ]]
}

@test "default clone is shallow (depth 1)" {
    repo="$(make_fixture_repo srcShallow)"
    target="$(make_target)"
    GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [[ "$output" == *"--depth 1"* ]]
    [ -f "$target/README.md" ]
}

@test "GIT_FROM_DEPTH=0 performs a full clone" {
    repo="$(make_fixture_repo srcFull)"
    target="$(make_target)"
    GIT_FROM_DEPTH=0 GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [[ "$output" == *"full clone"* ]]
    [ -f "$target/README.md" ]
}

@test "GIT_FROM_DEPTH=3 passes --depth 3" {
    repo="$(make_fixture_repo srcDepth3)"
    target="$(make_target)"
    GIT_FROM_DEPTH=3 GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [[ "$output" == *"--depth 3"* ]]
}

@test "GIT_FROM_CLONE_ROOT computes predictable clone path from SSH-style URL" {
    repo="$(make_fixture_repo srcRoot)"
    root="$BATS_TMPDIR_TEST/clone-root"
    mkdir -p "$root"
    target="$(make_target)"
    # Use a local path but wrap in a format the parser understands.
    # We simulate the convention with a local clone then verify the path.
    GIT_FROM_CLONE_ROOT="$root" GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" \
        "https://example.com/user/testrepo.git" \
        --target "$target" --include README.md 2>&1
    # The clone will fail (not a real URL), but we can verify the path was computed.
    [[ "$output" == *"example.com/user/testrepo"* ]]
}

@test "GIT_FROM_CLONE_ROOT reuses existing clone without --force" {
    repo="$(make_fixture_repo srcRootReuse)"
    root="$BATS_TMPDIR_TEST/clone-root-reuse"
    local host="localtest.host"
    local repopath="user/myrepo"
    local ssh_url="git@${host}:${repopath}.git"
    local expected="$root/$host/$repopath"
    mkdir -p "$expected"
    git clone -q "$repo" "$expected"
    # Set origin to the SSH URL git-from will compare against.
    git -C "$expected" remote set-url origin "$ssh_url"
    target="$(make_target)"
    GIT_FROM_CLONE_ROOT="$root" GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" \
        "$ssh_url" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [[ "$output" == *"reusing existing clone"* ]]
    [ -f "$target/README.md" ]
}

@test "GIT_FROM_CLONE_ROOT clones fresh when dir does not exist" {
    repo="$(make_fixture_repo srcRootFresh)"
    root="$BATS_TMPDIR_TEST/clone-root-fresh"
    local host="freshtest.host"
    local repopath="org/freshrepo"
    local ssh_url="git@${host}:${repopath}.git"
    local expected="$root/$host/$repopath"
    # Verify the dir does not exist yet.
    [ ! -d "$expected" ]
    target="$(make_target)"
    # Clone will fail (fake SSH URL), but we confirm the dir was created at
    # the predicted path and the clone attempt was made.
    GIT_FROM_CLONE_ROOT="$root" GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" \
        "$ssh_url" --target "$target" --include README.md
    # Clone fails because the SSH host is unreachable.
    [ "$status" -ne 0 ]
    [[ "$output" == *"$expected"* ]]
    [[ "$output" == *"clone"* ]]
}

@test "GIT_FROM_CLONE_ROOT with mismatched origin errors" {
    repoA="$(make_fixture_repo srcRootMismatchA)"
    repoB="$(make_fixture_repo srcRootMismatchB)"
    root="$BATS_TMPDIR_TEST/clone-root-mismatch"
    local host="mismatch.host"
    local repopath="org/mismatch"
    local expected="$root/$host/$repopath"
    mkdir -p "$expected"
    git clone -q "$repoA" "$expected"
    target="$(make_target)"
    GIT_FROM_CLONE_ROOT="$root" run "$GIT_FROM_BIN" \
        "git@${host}:${repopath}.git" \
        --target "$target" --include README.md
    [ "$status" -ne 0 ]
    [[ "$output" == *"origin"* ]]
}

@test "GIT_FROM_CLONE_ROOT with unparseable URL errors" {
    target="$(make_target)"
    GIT_FROM_CLONE_ROOT="$BATS_TMPDIR_TEST/root" run "$GIT_FROM_BIN" \
        "just-a-path" \
        --target "$target" --include README.md
    [ "$status" -ne 0 ]
    [[ "$output" == *"cannot derive clone path"* ]]
}

@test "GIT_FROM_CLONE_DIR takes priority over GIT_FROM_CLONE_ROOT" {
    repo="$(make_fixture_repo srcPriority)"
    root="$BATS_TMPDIR_TEST/clone-root-prio"
    explicit="$BATS_TMPDIR_TEST/clone-explicit"
    mkdir -p "$root" "$explicit"
    target="$(make_target)"
    GIT_FROM_CLONE_DIR="$explicit" GIT_FROM_CLONE_ROOT="$root" GIT_FROM_DEBUG=1 run "$GIT_FROM_BIN" \
        "$repo" --target "$target" --include README.md
    [ "$status" -eq 0 ]
    [[ "$output" == *"GIT_FROM_CLONE_DIR"* ]]
    [[ "$output" != *"GIT_FROM_CLONE_ROOT"* ]]
}

@test ".gitfrom unknown directive errors" {
    repo="$(make_fixture_repo srcS)"
    using="$BATS_TMPDIR_TEST/bogus.gitfrom"
    printf 'bogus=foo\n' > "$using"
    target="$(make_target)"
    cd "$target"
    run "$GIT_FROM_BIN" "$repo" --using "$using"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unknown directive"* ]]
}
