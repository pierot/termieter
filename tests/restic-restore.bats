#!/usr/bin/env bats
bats_require_minimum_version 1.5.0
# BATS tests for bin/restic-restore
# Stubs stand in for backrest, curl, nc, open and brew. A jq stub runs the
# real jq. Each stub appends its name and arguments to $ARGS.

setup() {
    export TEST_DIR="$(mktemp -d)"
    export TMPDIR="$TEST_DIR/tmp"
    export ARGS="$TEST_DIR/args"
    STUBS="$TEST_DIR/stubs"
    SCRIPT="$BATS_TEST_DIRNAME/../bin/restic-restore"
    mkdir -p "$TMPDIR" "$STUBS"
    # No Homebrew folder in PATH, so a real backrest cannot start
    export PATH="$STUBS:/usr/bin:/bin:/usr/sbin:/sbin"

    URI='s3:https://s3.example.com/test-bucket'
    KEY_ID='test-key-id'
    KEY='test-application-key'
    PASSWORD='test-password'
    printf '%s\n' "$URI" "$KEY_ID" "$KEY" "$PASSWORD" > "$TEST_DIR/input"

    # Stub behaviour, changed per test
    export NC_STATUS=1 READY_STATUS=0 ADDREPO_STATUS=0 ADDREPO_ANSWER='{}'
    export BACKREST_SECONDS=1 BACKREST_FAIL=

    stub nc <<'EOF'
exit "$NC_STATUS"
EOF
    stub curl <<'EOF'
case "$*" in
    *AddRepo*)
        cat > "$TEST_DIR/addrepo.json"
        echo "$ADDREPO_ANSWER"
        exit "$ADDREPO_STATUS" ;;
    *) exit "$READY_STATUS" ;;
esac
EOF
    stub open </dev/null
    stub jq <<'EOF'
exec /usr/bin/jq "$@"
EOF
    stub brew <<'EOF'
cp "$TEST_DIR/backrest" "$(dirname "$0")/backrest"
EOF
    stub backrest <<'EOF'
if [ -n "$BACKREST_FAIL" ]; then
    echo "error finding or installing restic"
    exit 1
fi
cp "$2" "$TEST_DIR/config.json"
echo "$RESTIC_CACHE_DIR" > "$TEST_DIR/cache-dir"
echo $$ > "$TEST_DIR/backrest.pid"
exec sleep "$BACKREST_SECONDS"
EOF
    # Copy for the brew stub
    cp "$STUBS/backrest" "$TEST_DIR/backrest"
}

teardown() {
    [ -e "$TEST_DIR/backrest.pid" ] && kill "$(cat "$TEST_DIR/backrest.pid")" 2>/dev/null
    rm -rf "$TEST_DIR"
}

# Write the stub $1 with the body from stdin
stub() {
    {
        echo '#!/bin/bash'
        echo 'echo "$(basename "$0") $*" >> "$ARGS"'
        cat
    } > "$STUBS/$1"
    chmod +x "$STUBS/$1"
}

backrest_runs() {
    [ -e "$TEST_DIR/backrest.pid" ] && kill -0 "$(cat "$TEST_DIR/backrest.pid")" 2>/dev/null
}

@test "starts Backrest on 127.0.0.1:9898 from a temporary folder" {
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 0 ]
    dir="$TMPDIR/restic-restore\.[^/]+"
    grep -Eqx "backrest --config-file $dir/config\.json --data-dir $dir/data --bind-address 127\.0\.0\.1:9898" "$ARGS"
    grep -Eqx "$dir/cache" "$TEST_DIR/cache-dir"
    [ "$(/usr/bin/jq -cS . "$TEST_DIR/config.json")" = '{"auth":{"disabled":true},"instance":"restore","modno":1,"version":6}' ]
}

@test "adds the repository with the answers and --no-lock" {
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 0 ]
    grep -Eq "^curl .*Content-Type: application/json.*http://127\.0\.0\.1:9898/v1\.Backrest/AddRepo" "$ARGS"
    expected=$(/usr/bin/jq -cS -n --arg uri "$URI" --arg id "$KEY_ID" --arg key "$KEY" --arg pw "$PASSWORD" \
        '{repo: {id: "backup", uri: $uri, password: $pw,
          env: ["AWS_ACCESS_KEY_ID=" + $id, "AWS_SECRET_ACCESS_KEY=" + $key],
          flags: ["--no-lock"]}}')
    [ "$(/usr/bin/jq -cS . "$TEST_DIR/addrepo.json")" = "$expected" ]
}

@test "opens the web page" {
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 0 ]
    grep -qx "open http://127.0.0.1:9898" "$ARGS"
}

@test "keeps the secrets out of program arguments and output" {
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 0 ]
    echo "$output" >> "$ARGS"
    run ! grep -F -e "$KEY_ID" -e "$KEY" -e "$PASSWORD" "$ARGS"
}

@test "deletes the temporary folder when Backrest stops" {
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 0 ]
    [ -e "$TEST_DIR/config.json" ]
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "Ctrl-C stops Backrest and deletes the temporary folder" {
    export BACKREST_SECONDS=30
    # Job control gives the script its own process group, as in a terminal
    set -m
    "$SCRIPT" < "$TEST_DIR/input" > "$TEST_DIR/out" 2>&1 3>&- &
    pid=$!
    set +m
    for _ in $(seq 50); do
        grep -q "^open " "$ARGS" 2>/dev/null && break
        sleep 0.1
    done
    backrest_runs
    # Ctrl-C sends SIGINT to the process group
    kill -INT -- "-$pid"
    status=0
    wait "$pid" || status=$?
    [ "$status" -eq 130 ]
    run ! backrest_runs
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "stops when port 9898 is in use" {
    export NC_STATUS=0
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 1 ]
    grep -q "9898" <<< "$output"
    run ! grep -q "^backrest " "$ARGS"
}

@test "stops Backrest and deletes the folder when the repository cannot be added" {
    export BACKREST_SECONDS=30 ADDREPO_STATUS=22
    export ADDREPO_ANSWER='{"code":"unknown","message":"failed to init repo: wrong password"}'
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 1 ]
    grep -q "wrong password" <<< "$output"
    run ! grep -q "^open " "$ARGS"
    run ! backrest_runs
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "stops when Backrest exits before it answers" {
    export READY_STATUS=7 BACKREST_FAIL=1
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 1 ]
    grep -q "error finding or installing restic" <<< "$output"
    run ! grep -q "AddRepo" "$ARGS"
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "installs Backrest with brew when it is missing" {
    rm "$STUBS/backrest"
    run "$SCRIPT" < "$TEST_DIR/input"
    [ "$status" -eq 0 ]
    grep -qx "brew install garethgeorge/backrest-tap/backrest" "$ARGS"
    grep -q "^backrest " "$ARGS"
}
