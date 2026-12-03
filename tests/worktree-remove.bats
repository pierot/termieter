#!/usr/bin/env bats
# BATS tests for tmux/worktree-remove.sh
# Each test runs its own tmux server, a git remote, a clone with a worktree,
# and a stub wt that records its arguments

setup() {
    export TEST_DIR="$(mktemp -d)"
    export HOME="$TEST_DIR/home"
    mkdir -p "$HOME"

    # Own tmux server: the socket lives in TEST_DIR, not in the user's server
    export TMUX_TMPDIR="$TEST_DIR"
    unset TMUX

    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

    SCRIPT="$BATS_TEST_DIRNAME/../tmux/worktree-remove.sh"
    CALLS="$TEST_DIR/wt-calls"
    WT="$TEST_DIR/feature"

    # Stub wt records its arguments and exits with $WT_EXIT (default 0)
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/wt" <<EOF
#!/bin/sh
echo "\$*" >> "$CALLS"
exit "\${WT_EXIT:-0}"
EOF
    chmod +x "$TEST_DIR/bin/wt"
    export PATH="$TEST_DIR/bin:$PATH"

    # Remote with a pushed main, and a worktree on branch feature
    git init -q --bare -b main "$TEST_DIR/remote.git"
    git clone -q "$TEST_DIR/remote.git" "$TEST_DIR/repo" 2>/dev/null
    git -C "$TEST_DIR/repo" commit -q --allow-empty -m "initial"
    git -C "$TEST_DIR/repo" push -q -u origin main
    git -C "$TEST_DIR/repo" worktree add -q -b feature "$WT"

    # Window 1 keeps the server alive; window 2 is the one to remove
    tmux -f /dev/null new-session -d -s test -c "$WT"
    WINDOW="$(tmux new-window -t test -c "$WT" -P -F '#{window_id}')"
    cd "$WT"
}

teardown() {
    tmux kill-server 2>/dev/null || true
    rm -rf "$TEST_DIR"
}

# Run the script with $1 as the answer on stdin
remove_with_answer() {
    run sh -c 'printf "%s\n" "$1" | sh "$2" "$3"' _ "$1" "$SCRIPT" "$WINDOW"
}

window_exists() {
    tmux list-windows -a -F '#{window_id}' | grep -qx "$WINDOW"
}

@test "removes a clean worktree without a question" {
    run sh "$SCRIPT" "$WINDOW" </dev/null
    [ "$status" -eq 0 ]
    [[ "$output" != *"Type yes"* ]]
    [ "$(cat "$CALLS")" = "remove --foreground -f -D" ]
    ! window_exists
}

@test "removes without a question when the commits are on the remote" {
    git commit -q --allow-empty -m "pushed work"
    git push -q -u origin feature
    run sh "$SCRIPT" "$WINDOW" </dev/null
    [ "$status" -eq 0 ]
    [[ "$output" != *"Type yes"* ]]
    [ "$(cat "$CALLS")" = "remove --foreground -f -D" ]
    ! window_exists
}

@test "keeps a worktree with an untracked file when the answer is no" {
    touch new.txt
    remove_with_answer no
    [ "$status" -eq 0 ]
    [[ "$output" == *"?? new.txt"* ]]
    [[ "$output" == *"Type yes"* ]]
    [ ! -e "$CALLS" ]
    window_exists
}

@test "removes a worktree with an untracked file when the answer is yes" {
    touch new.txt
    remove_with_answer yes
    [ "$status" -eq 0 ]
    [ "$(cat "$CALLS")" = "remove --foreground -f -D" ]
    ! window_exists
}

@test "keeps a worktree with a commit on no remote when the answer is empty" {
    git commit -q --allow-empty -m "local only work"
    remove_with_answer ""
    [ "$status" -eq 0 ]
    [[ "$output" == *"local only work"* ]]
    [[ "$output" == *"Type yes"* ]]
    [ ! -e "$CALLS" ]
    window_exists
}

@test "keeps the window and waits for Enter when wt fails" {
    export WT_EXIT=1
    remove_with_answer ""
    [[ "$output" == *"Press Enter"* ]]
    [ "$(cat "$CALLS")" = "remove --foreground -f -D" ]
    window_exists
}
