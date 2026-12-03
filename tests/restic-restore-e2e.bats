#!/usr/bin/env bats
# End-to-end test for bin/restic-restore with the real Backrest and a local
# restic repository. Needs backrest on PATH and a free port 9898. Each run
# downloads restic (about 30 MB) into the test folder.
bats_require_minimum_version 1.5.0

setup() {
    command -v backrest >/dev/null || skip "backrest is not installed"
    export TEST_DIR="$(mktemp -d)"
    export TMPDIR="$TEST_DIR/tmp"
    export HOME="$TEST_DIR/home"
    SCRIPT="$BATS_TEST_DIRNAME/../bin/restic-restore"
    mkdir -p "$TMPDIR" "$HOME" "$TEST_DIR/stubs" "$TEST_DIR/source"

    # The restic version that Backrest wants. Backrest uses a newer restic
    # from PATH and then downloads nothing.
    BACKREST_DATA="$TEST_DIR/deps" backrest --install-deps-only > /dev/null 2>&1
    restic="$TEST_DIR/deps/restic"
    [ -x "$restic" ] || restic=$(command -v restic)
    export BACKREST_RESTIC_COMMAND="$restic"

    echo "restore me" > "$TEST_DIR/source/file.txt"
    RESTIC_PASSWORD=test-password "$restic" init -q -r "$TEST_DIR/repo"
    # The tags that Backrest gives a snapshot of plan "data" on another host
    RESTIC_PASSWORD=test-password "$restic" backup -q -r "$TEST_DIR/repo" \
        --tag plan:data --tag created-by:other-host "$TEST_DIR/source"

    # open records the address instead of opening the browser
    printf '#!/bin/bash\necho "$1" > "%s/opened"\n' "$TEST_DIR" > "$TEST_DIR/stubs/open"
    chmod +x "$TEST_DIR/stubs/open"
    export PATH="$TEST_DIR/stubs:$PATH"
}

teardown() {
    if [ -n "${pid:-}" ]; then
        kill "$pid" 2>/dev/null
        wait "$pid" 2>/dev/null
    fi
    rm -rf "$TEST_DIR"
}

api() {
    curl -sS --fail-with-body -H 'Content-Type: application/json' -d "$2" \
        "http://127.0.0.1:9898/v1.Backrest/$1"
}

@test "restores a file from a local repository through Backrest" {
    printf '%s\n' "$TEST_DIR/repo" unused unused test-password > "$TEST_DIR/input"
    "$SCRIPT" < "$TEST_DIR/input" > "$TEST_DIR/out" 2>&1 3>&- &
    pid=$!
    for _ in $(seq 60); do
        [ -e "$TEST_DIR/opened" ] && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 1
    done
    cat "$TEST_DIR/out"
    [ "$(cat "$TEST_DIR/opened")" = "http://127.0.0.1:9898" ]

    run api ListSnapshots '{"repoId":"backup"}'
    [ "$status" -eq 0 ]
    [ "$(/usr/bin/jq '.snapshots | length' <<< "$output")" -eq 1 ]
    id=$(/usr/bin/jq -r '.snapshots[0].id' <<< "$output")

    # The web page sends the plan from the snapshot's plan tag. Without a
    # target, Backrest restores to ~/Downloads/restic-restore-<time>.
    run api Restore "{\"repoId\":\"backup\",\"planId\":\"data\",\"snapshotId\":\"$id\",\"path\":\"$TEST_DIR/source\"}"
    [ "$status" -eq 0 ]
    for _ in $(seq 30); do
        # find fails until the restore makes ~/Downloads
        restored=$(find "$HOME/Downloads" -name file.txt 2>/dev/null || true)
        [ -n "$restored" ] && [ "$(cat "$restored")" = "restore me" ] && break
        sleep 1
    done
    [ "$(cat "$restored")" = "restore me" ]

    kill "$pid"
    wait "$pid" || true
    pid=
    [ -z "$(ls -A "$TMPDIR")" ]
    run ! pgrep -f "$TMPDIR"
}
