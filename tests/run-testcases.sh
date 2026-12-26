#!/bin/bash

set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCKER_DIR="$ROOT_DIR/tests/docker"
SUMMARY=()
STATUS=0
PAUSE=false

if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != "--pause" ]; }; then
    echo "Usage: $0 [--pause]" >&2
    exit 2
fi
if [ "$#" -eq 1 ]; then
    PAUSE=true
fi

echo "Running unit tests..."
if (cd "$ROOT_DIR" && mvn -B test); then
    echo "Unit tests ✅ PASS"
    SUMMARY+=("Unit tests ✅ PASS")
else
    echo "Unit tests ❌ FAIL (see Maven output above)"
    echo "Docker test cases skipped."
    echo "Done."
    echo "Unit tests ❌ FAIL (see Maven output above)"
    exit 1
fi

echo "Checking test prerequisites..."
if ! docker info >/dev/null 2>&1; then
    for case_script in "$DOCKER_DIR"/tc-*.sh; do
        [ -f "$case_script" ] || continue
        TC_ID="$(basename "$case_script" | sed -E 's/^tc-([0-9]+)-.*$/TC-\1/')"
        TC_DESC="$(basename "$case_script" | sed -E 's/^tc-[0-9]+-//; s/\.sh$//; s/-/ /g')"
        echo "Running $TC_ID $TC_DESC"
        echo "$TC_ID ❌ Docker not running on this machine"
        SUMMARY+=("$TC_ID ❌ Docker not running on this machine")
    done
    echo "Done."
    for item in "${SUMMARY[@]}"; do
        echo "$item"
    done
    exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
    DOCKER_ERROR="Docker Compose v2 is not available"
else
    DOCKER_ERROR=""
fi

for case_script in "$DOCKER_DIR"/tc-*.sh; do
    [ -f "$case_script" ] || continue
    TC_ID="$(basename "$case_script" | sed -E 's/^tc-([0-9]+)-.*$/TC-\1/')"
    TC_DESC="$(basename "$case_script" | sed -E 's/^tc-[0-9]+-//; s/\.sh$//; s/-/ /g')"
    echo "Running $TC_ID $TC_DESC"

    if [ -n "$DOCKER_ERROR" ]; then
        echo "$TC_ID ❌ $DOCKER_ERROR"
        SUMMARY+=("$TC_ID ❌ $DOCKER_ERROR")
        STATUS=1
        continue
    fi

    CASE_OUTPUT="$(mktemp)"
    if [ "$PAUSE" = true ]; then
        bash "$case_script" --pause >"$CASE_OUTPUT" 2>&1
        CASE_STATUS=$?
    else
        bash "$case_script" >"$CASE_OUTPUT" 2>&1
        CASE_STATUS=$?
    fi
    if [ "$CASE_STATUS" -eq 0 ]; then
        echo "$TC_ID ✅ PASS"
        SUMMARY+=("$TC_ID ✅ PASS")
    else
        CASE_REASON="$(grep -v '^$' "$CASE_OUTPUT" | tail -n 1)"
        [ -n "$CASE_REASON" ] || CASE_REASON="Test case failed"
        echo "$TC_ID ❌ $CASE_REASON"
        SUMMARY+=("$TC_ID ❌ $CASE_REASON")
        STATUS=1
    fi
    rm -f "$CASE_OUTPUT"
done

if [ "$PAUSE" = true ]; then
    echo "Docker test containers are retained for debugging if started."
    echo "To remove TC-1 resources: docker compose -f \"$DOCKER_DIR/compose.yml\" -p loggenerator-tc-1 down -v --remove-orphans"
fi

echo "Done."
for item in "${SUMMARY[@]}"; do
    echo "$item"
done

exit "$STATUS"
