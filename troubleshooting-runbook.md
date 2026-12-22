# Troubleshooting Runbook — NexaBank local docker-compose stack

Scope: the local NexaBank stack (`~/Documents/Projects/nexabank`, `docker-compose.yml`).
It runs: Postgres, Zookeeper, Kafka (+Kafka UI), ActiveMQ Artemis, Eureka, Config Server,
API Gateway, account/transaction/notification/loan services, AI layer, UI, Prometheus, Grafana.

All commands assume these variables (edit the block to match your checkout):

```bash
DC="docker compose -f docker-compose.yml"
SVC_EUREKA=nexabank-eureka
SVC_CONFIG=nexabank-config
SVC_GATEWAY=nexabank-gateway
SVC_ACCOUNTS=nexabank-accounts
SVC_TRANSACTIONS=nexabank-transactions
SVC_NOTIFICATIONS=nexabank-notifications
SVC_LOANS=nexabank-loans
SVC_POSTGRES=nexabank-postgres
```

## Environment map (host port → service)

| Host port | Service | Notes |
|---|---|---|
| 5433 | postgres | `docker exec nexabank-postgres psql ...` |
| 9092 | Kafka | TCP |
| 9090 | Prometheus | kafka-ui cannot also use 9090 (compose defect) — remap kafka-ui (e.g., `"19090:8080"`) |
| 8161 / 61616 | ActiveMQ Artemis | admin console / AMQP |
| 8761 | Eureka | discovery REST/UI |
| 8888 | Config Server | config REST + actuator health |
| 8080 | API Gateway | routes to services |
| 8081 | account-service | actuator health at `/actuator/health` |
| 8082 | transaction-service | actuator health at `/actuator/health` |
| 8083 | notification-service | actuator health at `/actuator/health` |
| 8084 | loan-service | actuator health at `/actuator/health` |
| 3000 | Grafana | provisioned dashboards |
| 4200 | NexaBank UI | |
| 8000 | ai-layer | Python FastAPI ML scorer |
| *(internal)* | Zookeeper | no host port |

## Generic commands (work for every issue)

```bash
DC ps                                  # container status (Up/Dead/Exited)
DC logs -f $SVC_TRANSACTIONS          # follow one service
DC restart $SVC_TRANSACTIONS         # restart one service
docker inspect --format '{{.State.Status}}' <container>   # liveness
DC exec <container> sh -c 'top -b -n1' # CPU/mem inside a container
```

## Work triage table

| # | Symptom | Likely cause | First commands | Deeper commands | Expected evidence / fix |
|---|---|---|---|---|---|
| 1 | Container crash-loops / unhealthy | bad image, missing config, port conflict | `DC ps`, `DC logs -f <svc>` | `docker inspect <container>` | `Exited`/`unhealthy` + error in logs |
| 2 | Eureka shows no instances | eureka/config not up, service didn't register | `curl -s localhost:8761/eureka/apps` | `DC logs -f $SVC_EUREKA` | empty list → check eureka logs |
| 3 | Services can't boot (config import failure) | config-server down/unreachable | `curl -s localhost:8888/actuator/health` | `DC logs -f $SVC_CONFIG`, `DC logs -f $SVC_ACCOUNTS` | config client error in service logs |
| 4 | Gateway 503 / no routes | eureka discovery empty, gateway can't resolve route | `curl -i localhost:8080/` | `curl -s localhost:8761/eureka/apps` | 503 + no instances behind gateway |
| 5 | Kafka/ActiveMQ send errors | broker down, wrong topic, auth | `DC logs -f <broker>` | kafka-ui (9090→8080) / Artemis console (8161) | connection refused / auth errors |
| 6 | `SagaCompensationException` / `MANUAL RECONCILIATION` in transaction-service logs | saga step failed, remote balance changed then compensation ran | `DC logs -f $SVC_TRANSACTIONS` | grep `MANUAL RECONCILIATION\|Saga` | balance restored to pre-saga; check DB ledger |
| 7 | `account-service unavailable` / `FROZEN` fallback in logs | Feign client fallback active (account-service unreachable) | `DC logs -f $SVC_TRANSACTIONS` | grep `account-service unavailable` | fallback response → restore account-service, retry |
| 8 | `/actuator/health` DOWN on a service | DB/Kafka dependency down | `curl -s localhost:8081/actuator/health` (per service) | `DC logs -f <svc>` | `{"status":"DOWN"}` + dependency cause |
| 9 | JVM: OOM / long GC / hung threads | heap pressure, GC thrash | `docker exec <svc> jcmd <pid> GC.heap_info` | `Thread.print`, `GC.class_histogram` (below) | histogram counts, thread dump with stuck TX |
| 10 | Postgres not reachable | postgres container down | `docker exec nexabank-postgres psql -U postgres -c "select 1"` | `DC logs -f $SVC_POSTGRES` | connection refused → start postgres |
| 11 | Prometheus target down / Grafana empty | scrape config wrong | `curl -s localhost:9090/api/v1/targets` | Grafana (3000) dashboards | target `up: false` |

## Issue walk-throughs

### 1. A container crash-loops / unhealthy

```bash
DC ps
DC logs -f $SVC_EUREKA          # or the failing service
docker inspect --format '{{.State.Status}}' nexabank-eureka
```

Look for: `Exited (1)` (crash) vs `unhealthy` (healthcheck fail). Fix the underlying error, then `DC restart <svc>`.

### 2. Eureka shows no instances

```bash
curl -s localhost:8761/eureka/apps | python3 -m json.tool
DC logs -f $SVC_EUREKA
```

Likely: config-server down (services fail to fetch config) or services never registered (network).

### 3. Config Server unreachable

```bash
curl -s localhost:8888/actuator/health
DC logs -f $SVC_CONFIG
DC logs -f $SVC_ACCOUNTS
```

Service logs will show `ConfigServicePropertySourceLocator` / connection refused to `http://config-server:8888` (from inside the containers the config-server is reachable via the compose network, not localhost).

### 4. Gateway 503

```bash
curl -i localhost:8080/
curl -s localhost:8761/eureka/apps
```

If Eureka list is empty → no route can be built.

### 5. Kafka/ActiveMQ errors

```bash
DC logs -f nexabank-kafka | grep -i "error\|warn"
DC logs -f nexabank-activemq | grep -i "error\|warn"
```

Kafka UI: open the kafka-ui host port (the compose file maps kafka-ui to `9090:8080`, which conflicts with Prometheus — remap kafka-ui, e.g. `"19090:8080"`, then open `http://localhost:19090`). Artemis console: `http://localhost:8161`.

### 6. Saga compensation / MANUAL RECONCILIATION

```bash
DC logs -f $SVC_TRANSACTIONS | grep -E "MANUAL RECONCILIATION|Saga compensation"
```

Evidence: `Saga compensation applied for ... account X restored to <pre-saga>`. Also check:
`curl -s localhost:8082/actuator/health` (transaction-service) and its DB ledger/outbox rows.

### 7. Feign fallback (account-service unavailable) / FROZEN response

```bash
DC logs -f $SVC_TRANSACTIONS | grep -i "unavailable\|FROZEN"
```

`updateBalance` fallback returns FROZEN → the transaction fails loudly (by design). Restart account-service and retry.

### 8. Service health endpoint DOWN

```bash
curl -s localhost:8081/actuator/health
curl -s localhost:8082/actuator/health
```

`{"status":"DOWN"}` → check dependency logs (postgres, kafka, activemq).

### 9. JVM diagnostics (jstack / GC)

First check the JVM tools exist in the service container (the JRE base image may not ship JDK tools):

```bash
docker exec nexabank-transactions sh -c 'which jcmd || echo NO_JCMD'
```

If `jcmd` is missing in the service container, run a JDK container instead (see below); the JDK container cannot attach to the running service container's JVM, so use the JDK container only if you exec into the service container with a JDK-based image.
simplest is to exec into a JDK container with the same image but JDK:

```bash
docker run --rm -it eclipse-temurin:17-jdk bash
```

For a running container that has jcmd:

```bash
PID=$(docker exec nexabank-transactions sh -c 'pgrep -f transaction-service | head -1')
docker exec nexabank-transactions jcmd $PID VM.uptime
docker exec nexabank-transactions jcmd $PID GC.heap_info
docker exec nexabank-transactions jcmd $PID Thread.print > /tmp/threads.txt
docker exec nexabank-transactions jcmd $PID GC.class_histogram | head -20
docker exec nexabank-transactions jcmd $PID GC.heap_dump:/tmp/heap.hprof
```

Heap dump lands in the container's filesystem; copy it out with `docker cp` if needed.

### 10. Postgres

```bash
docker exec nexabank-postgres psql -U postgres -c "select 1"
docker logs -f nexabank-postgres
```

### 11. Prometheus / Grafana

```bash
curl -s localhost:9090/api/v1/targets | python3 -m json.tool
# Grafana: http://localhost:3000 (login admin/admin)
```

Target with `job="nexabank-services"` down → check service logs.

## Updating these commands

All commands are deliberately copy-paste editable. Conventions used:
- `<svc>` = one of the container names in the variable block.
- Evidence = what you should see in the output for the issue to be "resolved".
- If a command fails because a tool is missing (e.g., `jcmd`), the fix is to adjust the command to
  the available tooling (e.g., use the JDK container), not the app.
