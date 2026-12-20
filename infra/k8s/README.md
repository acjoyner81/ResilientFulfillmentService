# Kubernetes layout — how to run these apps (reference, 2026-12-18)

Rule: **stateless → Deployment + HPA; stateful → StatefulSet or managed service, never blindly replicated.**

## Microservice rule-of-thumb (applies to NexaBank + ResilientFulfillment)

| Component | Kind | Replicas / scaling | Why |
|---|---|---|---|
| api-gateway, account/transaction/notification/loan services, fulfillment app | **Deployment** | HPA 2..5 (CPU/mem or Prometheus custom metrics) | Stateless: state lives in DB/Redis/Kafka; any pod can serve any request |
| Eureka server | Deployment | 1–2 (HA pair, peer-aware) | Registry state is soft/peer-replicated |
| Config server | Deployment | 1–2 | Serves git config; stateless |
| PostgreSQL | **StatefulSet (lab) / RDS (prod)** | 1 (+ read replica separately if needed) | Data + storage identity per pod (PVC) |
| Redis (cache) | Deployment ×1 (lab) / ElastiCache or Sentinel/Cluster (prod) | **Do not** just add replicas | Stateful; needs replication/failover design |
| Kafka / Zookeeper / ActiveMQ | Operator-managed StatefulSets (e.g. Strimzi) or managed (MSK) | Broker count is a capacity/architecture decision | Stateful, quorum-based |
| Splunk | StatefulSet / managed Splunk | Indexer clustering is its own design | Stateful |

## Secrets
- Non-sensitive config → **ConfigMap** (URLs, hosts, usernames).
- Passwords/tokens → **Secret** (`secretRef`), created out-of-band (`kubectl create secret …` from a password manager).
- Native K8s Secrets are **base64, not encryption**. Production: External Secrets Operator → AWS Secrets Manager (or Sealed Secrets/SOPS), encryption at rest on etcd.
- AppDynamics/Dynatrace tokens: same Secret pattern (`APPDYNAMICS_AGENT_ACCESS_KEY`, `DT_TENANTTOKEN`).

## Scaling caveats (interview gold)
1. **DB connection math:** replicas × Hikari `maximum-pool-size` must stay ≪ Postgres `max_connections`. HPA max must be set with this bound.
2. **Kafka consumers:** more notification pods = consumer-group rebalances; scale partitions ≥ consumers.
3. **HPA needs metrics:** CPU/mem via metrics-server; request-rate/p95 needs Prometheus Adapter on `http_server_requests_*`.
4. **Probes:** liveness = app-only endpoint (no DB/Redis dependency, else restart loops during dependency blips); readiness = full `/actuator/health` (leave rotation when dependencies down).
5. **Rolling updates:** `maxSurge: 1, maxUnavailable: 0` + PDB keep ≥1 pod serving during deploys/drains; pin image by SHA/digest, not `latest`.

## Files here (ResilientFulfillment reference set)
`configmap.yaml` · `secret.example.yaml` (template) · `deployment.yaml` (HPA-ready, probes, security contexts) · `hpa.yaml` (2–5, CPU 70%/mem 80%) · `service.yaml` (app + redis) · `redis-deployment.yaml` (×1) · `postgres-statefulset.yaml` (lab only) · `kustomization.yaml`

Apply (kind/minikube/OpenShift): create the real Secret first (see `secret.example.yaml` header), then `kubectl apply -k infra/k8s/`.
For NexaBank, clone this pattern per service and add a Strimzi/managed-Kafka decision — do not put Kafka/Postgres under the compose-style HPA.
