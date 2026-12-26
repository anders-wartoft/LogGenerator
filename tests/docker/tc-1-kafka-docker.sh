#!/bin/bash

set -uo pipefail

TC_ID="TC-1"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
COMPOSE_FILE="$ROOT_DIR/tests/docker/compose.yml"
PROJECT_NAME="loggenerator-tc-1"
PAUSE=false
if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != "--pause" ]; }; then
    echo "Usage: $0 [--pause]" >&2
    exit 2
fi
if [ "$#" -eq 1 ]; then
    PAUSE=true
fi
OUTPUT_FILE="$(mktemp)"
RESULT_FILE="$(mktemp)"
CLEANUP_CONTAINERS=false

cleanup() {
    local status=$?
    trap - EXIT
    if [ "$CLEANUP_CONTAINERS" = true ] && [ "$PAUSE" = false ]; then
        if ! docker compose -f "$COMPOSE_FILE" -p "$PROJECT_NAME" down -v --remove-orphans; then
            echo "Failed to clean up Kafka Docker resources"
            status=1
        fi
    fi
    rm -f "$OUTPUT_FILE" "$RESULT_FILE"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

fail() {
    echo "$1"
    exit 1
}

if ! docker info >/dev/null 2>&1; then
    fail "Docker not running on this machine"
fi

if ! docker compose version >/dev/null 2>&1; then
    fail "Docker Compose v2 is not available"
fi

if [ "$PAUSE" = false ]; then
    if ! docker compose -f "$COMPOSE_FILE" -p "$PROJECT_NAME" down -v --remove-orphans; then
        fail "Failed to clean up previous Kafka Docker resources"
    fi
    CLEANUP_CONTAINERS=true
fi

cd "$ROOT_DIR" || fail "Unable to enter repository directory"

if ! mvn -q -DskipTests package >"$OUTPUT_FILE" 2>&1; then
    fail "Maven build failed"
fi

JAR_FILE="$(find "$ROOT_DIR/target" -maxdepth 1 -type f -name 'LogGenerator-*.jar' ! -name 'original-*' | sort | tail -n 1)"
if [ -z "$JAR_FILE" ]; then
    fail "Executable JAR was not built"
fi

if ! docker compose -f "$COMPOSE_FILE" -p "$PROJECT_NAME" up -d >"$OUTPUT_FILE" 2>&1; then
    fail "Failed to start Kafka Docker container"
fi

READY=false
for _ in $(seq 1 90); do
    if [ -n "$(docker compose -f "$COMPOSE_FILE" -p "$PROJECT_NAME" ps --status running -q kafka)" ] &&
        docker compose -f "$COMPOSE_FILE" -p "$PROJECT_NAME" logs kafka 2>&1 | grep -F "Kafka Server started" >/dev/null; then
        READY=true
        break
    fi
    sleep 1
done

if [ "$READY" != "true" ]; then
    fail "Kafka broker did not become ready"
fi

TOPIC="tc1-topic-$$"

if ! java -jar "$JAR_FILE" \
    -i static -st "kafka-docker-test-record" -l 3 \
    -o kafka -ci loggenerator-tc1-producer -t "$TOPIC" -b localhost:19092 \
    >"$OUTPUT_FILE" 2>&1; then
    fail "Kafka producer failed"
fi

if ! java -jar "$JAR_FILE" \
    -i kafka -ci loggenerator-tc1-consumer -t "$TOPIC" -b localhost:19092 -fb true -l 3 \
    -o file -n "$RESULT_FILE" \
    >"$OUTPUT_FILE" 2>&1; then
    fail "Kafka consumer failed"
fi

if [ ! -f "$RESULT_FILE" ]; then
    fail "Kafka consumer produced no result file"
fi

RECORD_COUNT="$(grep -c '^kafka-docker-test-record$' "$RESULT_FILE" || true)"
if [ "$RECORD_COUNT" -ne 3 ]; then
    fail "Expected 3 Kafka records, found $RECORD_COUNT"
fi

echo "PASS"
