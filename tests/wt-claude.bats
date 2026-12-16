#!/usr/bin/env bats
# BATS tests for wt_claude and wt_tmux in zsh/common.sh
# Each test runs its own tmux server. Window 0 runs the function with a stub
# wt that waits 1 s; window 1 is the active window during that wait.

setup() {
    export TEST_DIR="$(mktemp -d)"
    export HOME="$TEST_DIR/home"
    mkdir -p "$HOME"

    # Own tmux server: the socket lives in TEST_DIR, not in the user's server
    export TMUX_TMPDIR="$TEST_DIR"
    unset TMUX TMUX_PANE

    COMMON="$BATS_TEST_DIRNAME/../zsh/common.sh"
    WT="$TEST_DIR/feature"
    mkdir -p "$WT"
}

teardown() {
    tmux kill-server 2>/dev/null || true
    rm -rf "$TEST_DIR"
}

# Run function $1 in window 0 while window 1 is the active window
run_in_inactive_window() {
    cat > "$TEST_DIR/run.sh" <<EOF
wt() { sleep 1; cd "$WT"; }
claude() { touch "$TEST_DIR/claude"; }
eval "\$(sed -n '/^$1() {/,/^}/p' "$COMMON")"
echo "\$TMUX_PANE" > "$TEST_DIR/pane"
$1 feature
touch "$TEST_DIR/done"
exec sleep 300
EOF
    tmux -f /dev/null new-session -d -s test -x 200 -y 50 "bash $TEST_DIR/run.sh"
    tmux new-window -t test: "sleep 300"

    for _ in $(seq 50); do
        [ -f "$TEST_DIR/done" ] && break
        sleep 0.2
    done
    [ -f "$TEST_DIR/done" ]
    PANE="$(cat "$TEST_DIR/pane")"
}

window() {
    tmux display-message -p -t "test:$1" '#{window_name} #{window_panes} #{window_active}'
}

# Window 1 keeps its name, so check only its panes and that it stays active
window1_unchanged() {
    [ "$(tmux display-message -p -t test:1 '#{window_name}')" != "feature" ]
    [ "$(tmux display-message -p -t test:1 '#{window_panes} #{window_active}')" = "1 1" ]
}

@test "wt_claude sets up the window that runs it, not the active window" {
    run_in_inactive_window wt_claude
    [ "$(window 0)" = "feature 2 0" ]
    window1_unchanged
    [ "$(tmux display-message -p -t "$PANE" '#{pane_active}')" = "1" ]
    [ -f "$TEST_DIR/claude" ]
}

@test "wt_tmux sets up the window that runs it, not the active window" {
    run_in_inactive_window wt_tmux
    [ "$(window 0)" = "feature 3 0" ]
    window1_unchanged
    # The left pane is active and has the full height
    [ "$(tmux display-message -p -t "$PANE" '#{pane_active} #{pane_at_top} #{pane_at_bottom}')" = "1 1 1" ]
}
