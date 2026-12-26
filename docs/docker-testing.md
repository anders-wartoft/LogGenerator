# Docker Testing Requirements

## Purpose

Docker test cases verify LogGenerator against real external services. They complement
the Maven unit tests and must not require a Kafka, Elasticsearch, or other service to
be installed on the host.

## General requirements

- Docker Engine or Docker Desktop must be running.
- Docker Compose v2 must be available as `docker compose`.
- Maven and a supported Java runtime must be available for building the executable JAR.
- The test runner must run the Maven unit tests first and skip Docker test cases if
  the unit tests or their build fail.
- Normal test runs must remove resources from earlier runs before starting and remove
  their containers, volumes, and test artifacts afterward, including on failure.
- `tests/run-testcases.sh --pause` retains test containers and volumes, including
  existing ones, for manual debugging. Test artifacts are still removed.
- Test scripts must leave the repository source unchanged.
- Test output must remain concise in the aggregate runner; detailed service logs may be
  shown by a failing test.
- Containers must use loopback or isolated Compose networks and must not expose
  persistent credentials or application data.

## TC-1: Kafka producer and consumer

TC-1 verifies the `kafka-clients` dependency used by LogGenerator against a real Kafka
broker:

1. Start a single-node Apache Kafka broker in KRaft mode.
2. Build the shaded LogGenerator JAR with Maven.
3. Produce three static records using `--input static` and `--output kafka`.
4. Consume the records using `--input kafka --from-beginning true` and write them to a
   file.
5. Verify that exactly three records are present and every record contains the expected
   message.
6. Stop and remove the broker and its volume unless `--pause` is set.

The broker is test infrastructure only. TC-1 does not require any host Kafka installation.
Run all cases with `tests/run-testcases.sh`. To retain the broker after the run, use
`tests/run-testcases.sh --pause`; it remains available at `localhost:19092`. Remove it
later with:

```sh
docker compose -f tests/docker/compose.yml -p loggenerator-tc-1 down -v --remove-orphans
```

A subsequent normal run also removes the retained broker and volume before testing.
