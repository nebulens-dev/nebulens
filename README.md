# NebuLens

**A clear lens on your microservices.** Self-hosted, OpenTelemetry-native observability: traces, logs and metrics
from every service, shown as live signals so you see traffic waves, latency spikes and error bursts the moment they happen.

**Website:** https://nebulens.dev/ ([developers](https://nebulens.dev/developers.html) · [enterprise](https://nebulens.dev/enterprise.html) · [product tour](https://nebulens.dev/tour.html) · [AI](https://nebulens.dev/ai.html))

One OTLP endpoint (`:4318`), one web UI, your own infrastructure. Predictable per-node pricing with no per-GB, per-span or per-seat fees, and your telemetry is stored on your own infrastructure.
Data goes out only through connections you turn on, such as an AI model or alert webhooks.

## See it install

[![One Helm command on GKE, AKS and EKS: pods Ready in 21 to 35 seconds](docs/media/nebulens-install-poster.jpg)](docs/media/nebulens-install-55s.mp4)

[55 second video](docs/media/nebulens-install-55s.mp4) · [full 110 second walkthrough](docs/media/nebulens-install-110s.mp4)

Real recordings of the install command from [Get started](#get-started) on three 3-node clusters (11.9.68, image pulled from ghcr.io): all pods Ready after 34.7 s on GKE, 34.5 s on AKS and 21.4 s on EKS, and the built-in smoke test (`scripts/smoke.py`) passed 35 of 35 checks on each. Times depend on cluster, region and image pull speed. The sample data in the consoles comes from the built-in simulator in `demo/`, and the voice-over and music are synthetic.

## What's new

**11.9.68** (chart `0.4.78`) ships the application compiled to native modules: the image no longer holds readable Python source, and the container starts with `run.py` (see UPGRADE.md before overriding the container command). **11.9.67** (chart `0.4.77`) fixes the new server priority class option for `helm upgrade --reuse-values` (chart only; see UPGRADE.md). **11.9.66** (chart `0.4.76`) fixes the three Medium findings of a Pro test on GKE: injected apps no longer store each log line twice, a network policy no longer silently cuts off a LoadBalancer UI (`networkPolicy.allowExternal`), and the server pod can be given a scheduling priority (see UPGRADE.md). **11.9.65** (chart `0.4.75`) lowers the health of steadily slow services, encrypts the saved AI key with HKDF, adds an opt-in NetworkPolicy for the collector ports and caps by-pod charts at 10 series (see UPGRADE.md). **11.9.64** (chart `0.4.74`) records a signed-in user's refused writes in the audit log, found by testing sign-in against a real Dex identity provider (see UPGRADE.md). **11.9.63** (chart `0.4.73`) fixes what a full Pro test on GKE with a 47-service app found: the `nebulens` Service could select a collector pod, the failing-synthetic alert counted runs instead of checks, and the upgrade pop-up claimed to save any key (see UPGRADE.md). **11.9.62** (chart `0.4.72`) fixes the findings of a full security review of 11.9.60 (no Critical or High): a slow email-redaction pattern, the VM collector's open receivers, and several smaller ones (see UPGRADE.md). 11.9.61 (chart `0.4.71`) builds the image from a hash-pinned dependency lock and splits the release workflow so the tests cannot publish. 11.9.60 (chart `0.4.70`) stops the Kubernetes host-network metric from showing only the collector pod, fixes the cluster-name guard for removed environments with data, and keeps shared-peer map history on a data delete. 11.9.59 (chart `0.4.69`) refuses to start with no authentication unless you opt out with `NEBULENS_ALLOW_NO_AUTH=1` (see UPGRADE.md before upgrading), adds a Content-Security-Policy to the console and encrypts the saved AI key. 11.9.58 (chart `0.4.68`) upgrades the bundled OpenTelemetry Collector from 0.111.0 to 0.167.0 (a scan of 0.111.0 found 7 critical and 93 high vulnerabilities; 0.167.0 has none), adds an opt-in NetworkPolicy and fixes hex-word trace search. 11.9.57 (chart `0.4.67`) masks more passwords in URLs, `mysqlsh` commands and logfmt cookies. 11.9.56 (chart `0.4.66`) keeps data stored under Pro for its full retention when a trial or licence ends, redacts more secrets (database URL passwords, cookies, `mysql -p`), and no longer leaves the API open when only an ingest token is set. 11.9.55 (chart `0.4.65`) fixes host CPU and memory: the charts and alerts averaged the CPU states (user, system, idle, …) and memory states together, so CPU read a constant figure and the CPU alert could not fire. 11.9.54 (chart `0.4.64`) adds the cluster list to the service detail page, names the cluster in alert messages, and lets environment-restricted users open service pages; 11.9.53 (chart `0.4.63`) adds a cluster filter to Services and Traces for consoles that receive [more than one cluster](UPGRADE.md), and refuses a cluster name that would merge with the console's own data; 11.9.52 (chart `0.4.62`) shows the install ID and node count in Settings straight after you save the API token; 11.9.51 (chart `0.4.61`) fixes a case where heavy ingest filled a small volume and NebuLens stayed refusing data ([what was tested](ON-PREM.md#staying-alive-on-a-small-volume)), keeps a deleted environment deleted, and masks more secrets on command lines; 11.9.50 (chart `0.4.60`) redacts resource attributes at ingest, apart from the names and ids that telemetry is grouped by ([details](ON-PREM.md#redacting-sensitive-data-before-it-is-stored)); 11.9.49 (chart `0.4.59`) shows restarts in Insights with no alert rule: Kubernetes containers, and processes on VMs once [process monitoring or `host.name`](ON-PREM.md#restart-detection) is set up (no notification is sent, and nothing is reported while an application stays down); 11.9.48 (chart `0.4.58`) adds a disk guard and a Storage page: retention is now size-aware, so NebuLens prunes the oldest data before a volume fills; 11.9.47 (chart `0.4.57`) replaces the automatic 14-day trial with signed Pro trial keys and gives Community 15 nodes, unlimited dashboards and 100 AI answers a month; 11.9.46 (chart `0.4.56`) gives Community 30 free AI answers in total instead of per day; 11.9.45 (chart `0.4.55`) makes short Service map windows follow the real rollup lag on busy installs; 11.9.44 (chart `0.4.54`) answers "what does X depend on" and "which services are in namespace Y" in Ask NebuLens instead of looping, tells you when the 1-3 minute service map shows the last 4 minutes, lists resource attributes such as namespace in Logs > Groups, fills the Capacity > Storage dashboard, gives the collectors their own ingest-only token, and applies the outbound-call rule to alert webhooks; 11.9.43 (chart `0.4.53`) checks the Node.js, Go, Python, MySQL and RabbitMQ dashboard metric names against the OpenTelemetry docs, makes the Services page load with two requests instead of about 130, removes a cluster's environment with the cluster, refuses internal names and the cluster's own network for synthetic checks and the AI endpoint, and lets you forget purged environment markers; 11.9.42 (chart `0.4.52`) fixes the empty Kafka dashboard (and four more integration panels charting metrics no receiver sends), no-data alerts shown as ok, slow service charts on 15 and 30 minute windows, Ask NebuLens missing services on big installs, and Logs grouping by resource attributes; 11.9.41 (chart `0.4.51`) is a security release (environment-restricted users, internal-address probing, collector token); 11.9.40 (chart `0.4.50`) adds Ask NebuLens usage: answers used, free answers left, tokens in and out, as an API, metrics, a dashboard and alert templates on both editions; 11.9.39 (chart `0.4.49`) adds AI provider presets (Gemini, Mistral, xAI, DeepSeek, OpenRouter, Together, Azure OpenAI) and fixes the Logs Groups tab; 11.9.38 (chart `0.4.48`) clarifies the free-plan banner; 11.9.37 (chart `0.4.47`) makes the 1 minute service map answer; 11.9.36 (chart `0.4.46`) fixes the 1 minute service map; 11.9.35 (chart `0.4.45`) fixes the service map for 1 to 4 minute windows; 11.9.34 (chart `0.4.44`) stops trusting the unused online licence key and corrects the install instructions; 11.9.33 (chart `0.4.43`) fixes "See matching logs" on the Errors page; 11.9.32 (chart `0.4.42`) makes removed environments stay removed, files a deployment's logs under the same environment as its traces, requires a token on first install, and closes the other open test findings ([behaviour changes](UPGRADE.md)); 11.9.31 (chart `0.4.41`) fixes the free edition's dashboard limit after a restart and a rejected batch when a service or environment name is sent as a list; 11.9.30 (chart `0.4.40`) narrows the collector's cluster permissions and fixes further crashes on malformed input and two ingest deadlocks; 11.9.29 (chart `0.4.38`) keeps the Service map counting on large Postgres databases on slow disks and fixes a deadlock; 11.9.28 (chart `0.4.37`) fixes a Service map that could stall on Postgres or undercount while claiming to be complete, a dropped batch caused by a NUL character, several HTTP 500s, the Kubernetes workload inventory and rates on new installs; 11.9.27 (chart `0.4.36`) enforces the rollup's time budget and is the first tag that points at its own release — `v11.9.19` to `v11.9.26` were cut one commit early, so pin `v11.9.27` if you pin tags; 11.9.26 restores the alert for a service that stops reporting, which 11.9.25 could miss; 11.9.25 fixes Insights, Home and Ask returning errors on windows under three hours and makes the Service map say when it is still catching up; 11.9.24 makes the service map say how much of the window it has counted and stops it losing minutes while it catches up; 11.9.23 keeps the service map working on a busy database; 11.9.22 makes the 24-hour Logs and Insights views much faster on busy installs; 11.9.21 is a Postgres reliability release with better pod-restart alerts; 11.9.20 fixes Postgres restarts hanging on locks; 11.9.19 stops pages waiting on slow summaries; 11.9.18 improves rule-based Ask NebuLens (namespaces, restart totals, clear "cannot answer"); 11.9.17 lets rule-based Ask NebuLens answer pod/restart questions and say clearly when no AI key is set; 11.9.16 bounded AI tool calls to the query timeout; 11.9.15 fixed a log group-by search filter; 11.9.14 closed the remaining QA findings; 11.9.13 fixed monitoring gaps. 11.9.11 and 11.9.12 were security releases; [upgrading](UPGRADE.md) is recommended. Recent 11.9.x patches added:

- 20 integrations with ready-made dashboards and alert templates, including LLM and GenAI, databases and queues.
- AI model setup in Settings: no server configuration needed.
- Alert rules that name the pod or service that triggered them, and burn-rate alerting (Pro).
- Fixes to alerting, dashboard safety, search (literal `%`/`_`), PromQL POST, stricter input handling and clearer read-only errors.
- Security hardening, and releases that are gated and vulnerability-scanned before they are tagged.

Full notes, including behaviour changes to read before upgrading: [UPGRADE.md](UPGRADE.md).

## What you get

- **Services and health:** request rate, errors and latency (RED) for every service, with a health score per service.
- **Service map:** how traffic flows between services, and where errors and latency spread.
- **Traces, logs and metrics:** search, filter and drill down, from a slow request to its logs and its host.
- **Kubernetes:** clusters, nodes, workloads and pods, with CPU and memory, from a collector the Helm chart installs.
- **Dashboards, alerts, SLOs and synthetic checks,** with a template library and 20 integrations.
- **Built-in metrics from spans and logs,** with nothing to configure: request rate, errors, error rate, latency (avg, p50,
  p95, p99), log volume and error logs per service, ready for dashboards and alerts.
- **Live Insights:** anomalies and regressions, found automatically.
- **Ask NebuLens:** an AI assistant that explains what changed and why. Connect Claude, OpenAI or any OpenAI-compatible
  model in Settings; without a key it falls back to rule-based analysis.
- **Browser monitoring:** page views, JavaScript errors and slow requests from real users, with a script under 9 KB.
- **SSO and roles** (OIDC; viewer, editor, admin) and an audit log (Pro).
- **SQLite or Postgres**, on Kubernetes (Helm) or a VM with Docker Compose.
- **Disk guard and Storage page:** retention is time- and size-based; at its size cap NebuLens deletes the oldest data first, keeps a reserve file to prune with, asks senders to retry (HTTP 429) if a small volume is about to fill, and the Storage page shows size, growth and what was removed.

## Get started

**New here? Read [GETTING-STARTED.md](GETTING-STARTED.md)**: build, install, first login and getting data in, in about 20 minutes.

| You want to | Read |
|---|---|
| Install on Kubernetes, a VM or a laptop | [GETTING-STARTED.md](GETTING-STARTED.md), every option in [ON-PREM.md](ON-PREM.md) |
| Give or set up a client demo | [DEMO.md](DEMO.md) |
| Upgrade to a new version | [UPGRADE.md](UPGRADE.md) |

Try it on one machine with Docker Compose and SQLite, no Kubernetes:

```bash
git clone https://github.com/nebulens-dev/nebulens && cd nebulens && export NEBULENS_TOKEN=$(openssl rand -hex 24) && docker compose -f deploy/quickstart/docker-compose.yml up -d --wait && echo "Open http://localhost:4318 with token: $NEBULENS_TOKEN"
```

For sample data: `docker compose -f deploy/quickstart/docker-compose.yml --profile demo up -d`. To remove it and its data:
`docker compose -p nebulens-quickstart down -v`. It listens on localhost only; for a server other hosts send to, use
[`deploy/vm`](ON-PREM.md).

On Kubernetes:

```bash
# signed image from the release (SBOM + vulnerability report attached): ghcr.io/nebulens-dev/nebulens:11.9.68
helm install nebulens ./helm/nebulens -n observability --create-namespace \
  --set image.repository=ghcr.io/nebulens-dev/nebulens --set-string image.tag=11.9.68 \
  --set auth.token=$(openssl rand -hex 24)
```

The token is your login. To read it back later: `kubectl -n observability get secret nebulens-auth -o jsonpath='{.data.token}' | base64 -d`.

Then point any OpenTelemetry SDK or collector at `http://<host>:4318`, and check it end to end:

```bash
python scripts/smoke.py http://<host>:4318 --token <your token>
```

## Bare metal (Postgres on a local disk, short retention for dev)

Do **not** put the NebuLens database on NFS. The default SQLite database runs in WAL mode, which SQLite does not support over network
filesystems: you risk "database is locked" errors and corruption, not only slow pages. On bare metal either keep SQLite on a node-local
disk (`local-path`, OpenEBS hostpath, Longhorn) or, recommended, use Postgres on a local or block volume as below. NFS is fine for backups only.

```bash
kubectl create namespace observability
PGPW=$(openssl rand -hex 16)
kubectl -n observability create secret generic nebulens-pg --from-literal=password=$PGPW
kubectl -n observability create secret generic nebulens-db   --from-literal=database-url="postgresql://postgres:$PGPW@nebulens-pg:5432/nebulens"

# Postgres on a local volume: edit storageClassName in the file first (local-path, openebs-hostpath, longhorn; never NFS)
kubectl apply -f examples/postgres-baremetal.yaml
kubectl -n observability rollout status statefulset/nebulens-pg

# NebuLens, using that Postgres, 2 hours of logs and traces and 12 hours of metrics (a small dev environment)
helm install nebulens ./helm/nebulens -n observability -f helm/nebulens/values-baremetal.yaml   --set-string image.tag=11.9.68 --set auth.token=$(openssl rand -hex 24)   --set postgres.enabled=true --set postgres.existingSecret=nebulens-db --set persistence.enabled=false   --set-string env.NEBULENS_RETENTION_HOURS=2 --set-string env.NEBULENS_METRICS_RETENTION_HOURS=12

kubectl -n observability rollout status statefulset/nebulens
kubectl -n observability get svc nebulens          # NodePort: open http://<node-ip>:<nodePort>
kubectl -n observability get secret nebulens-auth -o jsonpath='{.data.token}' | base64 -d   # your login token
```

Change retention later with `helm upgrade nebulens ./helm/nebulens -n observability --reuse-values --set-string env.NEBULENS_RETENTION_HOURS=24`.
Retention is time- and size-based since 11.9.48 (the disk guard), so size the volume for your ingest: see [ON-PREM.md](ON-PREM.md).
An air-gapped site (an offline bundle script exists, not yet independently tested) imports the image on every node and adds `--set image.repository=ghcr.io/nebulens-dev/nebulens --set image.pullPolicy=Never`.

## Community and Pro

Community is free to self-host on up to 15 nodes across 2 clusters, with the full product: traces, logs, metrics, the service map,
eBPF tracing, built-in metrics and Live Insights. It includes unlimited dashboards, 50 alert rules, 5 SLOs, 10 synthetic
checks, 14-day retention and 100 AI answers a month with your own model key. Community needs no key. A 14-day Pro trial is available on request: **Settings → Plan** shows your install ID; email it to sales@nebulens.dev (you choose to send it, NebuLens never sends anything on its own) and paste the trial key you get back. The key only unlocks Pro features for the trial. Pro adds unlimited nodes, clusters, alerts, SLOs, synthetic checks,
retention and AI answers, plus burn-rate alerting, the SLO pack, SSO with roles and the audit log;
Enterprise adds per-environment access, SIEM audit export and help with offline installs. Comparing with Coroot, OpenObserve, SigNoz or Grafana? See [how NebuLens compares](https://nebulens.dev/compare.html). Questions or a licence: **sales@nebulens.dev**. See the [pricing page](https://nebulens.dev/pricing.html).

## Security

Every release passes a full gate before it ships (tests, dependency audit, static analysis, secret scan, Helm and UI checks).
Release images are built in CI, scanned (a fixable high or critical vulnerability stops the release), signed with Sigstore, and
shipped with an SBOM. Please report a vulnerability privately through GitHub security advisories, not in a public issue.

## Development

The application source is maintained in a private repository. This repo holds the Helm chart, deployment scripts and
documentation needed to install and run NebuLens — see [GETTING-STARTED.md](GETTING-STARTED.md).

Layout: `helm/nebulens/` (Kubernetes chart), `deploy/vm/` (Compose and collector files),
`scripts/` (smoke test, demo helpers), `demo/` (sample traffic generators for client demos).

## License

Business Source License 1.1, see [LICENSE](LICENSE).
