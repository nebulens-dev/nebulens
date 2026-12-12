# Getting started with NebuLens

NebuLens is self-hosted observability built on OpenTelemetry. It gives you one endpoint that receives traces, logs and metrics, and a web
UI to explore them: services with request rate, errors and latency, a service map, traces, logs, metrics, Kubernetes, dashboards,
alerts, SLOs, synthetic checks, website monitoring and an optional AI assistant. Everything runs on your own infrastructure and your
data stays there.

This guide takes you from nothing to a working install with data. It takes about 20 minutes.

| If you want to... | Read |
|---|---|
| Install NebuLens for the first time | this guide |
| See every install option and setting in detail | [ON-PREM.md](ON-PREM.md) |
| Run a demo for a client, or reset one | [DEMO.md](DEMO.md) |
| Upgrade an existing install | [UPGRADE.md](UPGRADE.md) |
| Operator notes for a hosted, multi-tenant mode (not offered today; NebuLens is self-hosted only) | [HOSTED.md](HOSTED.md) |

---

## 1. What you need

- **Somewhere to run it**, one of:
  - a Kubernetes cluster (k3s, kubeadm, Rancher, OpenShift, EKS, AKS) with `kubectl` and `helm`, **or**
  - one Linux VM or server with Docker and the Compose plugin, **or**
  - a laptop with Docker, just to try it.
- **Git** to download the chart and files. The NebuLens image is published ready to run; there is nothing to build.
- **Storage on a local disk or SSD.** Do not put the database on NFS or other network storage: pages become many times slower, and SQLite's WAL mode is not supported over network filesystems (risk of lock errors and corruption). If you
  must use network storage, use Postgres instead (see [Storage and performance](#9-storage-and-performance)).
- **Memory roughly equal to the database size** for fast dashboards. The Helm chart requests 1 GiB and allows 2 GiB by default.

## 2. Download

This repository holds the Helm chart, the Compose files and the scripts:

```bash
git clone https://github.com/nebulens-dev/nebulens.git
cd nebulens
```

Run every command below from this folder.

## 3. Get the image

**Use the published image (recommended).** Every release is built in CI, signed with Sigstore and shipped with an SBOM
and a vulnerability report on its [GitHub release](https://github.com/nebulens-dev/nebulens/releases):

```bash
docker pull ghcr.io/nebulens-dev/nebulens:11.9.51
# optional: check the signature before you deploy
cosign verify ghcr.io/nebulens-dev/nebulens:11.9.51   --certificate-identity-regexp '^https://github.com/nebulens-dev/nebulens/'   --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

The Helm chart uses this image by default. To use your own registry instead, mirror it
(`docker tag ghcr.io/nebulens-dev/nebulens:11.9.51 registry.example.com/nebulens:11.9.51 && docker push registry.example.com/nebulens:11.9.51`)
and pass `--set image.repository=registry.example.com/nebulens`.

No registry (air-gapped)? Save the image to a file and import it on each node: see [ON-PREM.md](ON-PREM.md) section 1.

## 4. Choose a token

NebuLens protects its API and its ingest endpoint with a token. Make a long random one and keep it somewhere safe:

```bash
openssl rand -hex 24
```

Use a different token for every install. Never use a shared or example value.

## 4a. Size the disk (before you install)

Retention used to be time-only, so on a small disk the database could fill before old data aged out. NebuLens now has a **disk guard**:
retention is **time and size based**. When the database reaches its size cap, the guard deletes the **oldest** data first, in small
batches, down to 90% of the cap. It also protects the volume itself: if the volume is nearly full NebuLens answers new data with HTTP 429 (collectors retry) until it has made room, and it keeps an emergency reserve so it can always delete. Work out the size first so the cap is a safety net, not the normal state.

**Formula:** `disk = GB per node per day x nodes x retention days x 1.3` (the 1.3 is headroom for indexes, WAL and vacuum space; it is
our suggestion, not a measurement). Add Postgres WAL and vacuum space if you use Postgres.

**What we measured, and what we did not.** One synthetic, **trace-heavy** run (3 nodes, 61 services, a load generator, unsampled
traces, Postgres, about 1.5 hours, 7.8 GB) wrote about **5 GB an hour for the cluster, roughly 40 GB per node per day**; spans were about
1.3 KB per stored row (6.6 of the 7.8 GB). That is the only profile we have measured. **We have not measured a typical or a chatty
cluster, so there is no published figure for them: measure yours.** Install, wait 24 hours, then read **Storage** in the console
(growth per hour, projected days until the cap) and size from that.

**Safe starting defaults** (recommendations, from that one run, until you have measured your own):

| Setting | Start with | Why |
|---|---|---|
| Traces / logs retention | `env.NEBULENS_RETENTION_HOURS=24` (traces and logs share this one setting today; there is no separate trace retention yet) | Traces are the largest and least reused data. 72 h of the trace-heavy demo would need about 360 GB for 3 nodes. |
| Metrics retention | `env.NEBULENS_METRICS_RETENTION_HOURS=72` is fine; use `24` on a busy cluster | Metrics were 1.1 GB of the 7.8 GB. |
| Log severity | `env.NEBULENS_MIN_LOG_SEVERITY=13` (WARN and up) and `collector.logs.namespaces=[your app namespaces]` | Keeps system and operator namespaces and DEBUG noise out of the database. |
| Size cap | the default (below) or `diskGuard.maxDbGb` | The safety net. |

**The size cap.** Helm sets `NEBULENS_MAX_DB_GB` to **80% of `persistence.size`** when SQLite persistence is on. With Postgres, or with no
persistence, nothing tells NebuLens how big the disk is, so the default is **20 GB**: set it yourself to about 80% of the volume
Postgres uses (`--set diskGuard.maxDbGb=<GiB>`). The Storage page shows the cap and where it came from. `0` means no size cap.

Settings (Helm `diskGuard.*` or `env.*`): `NEBULENS_MAX_DB_GB` (GiB), `NEBULENS_MIN_FREE_PERCENT` (SQLite only; also prune when less
than this share of the data volume is free, default 10, `0` off), `NEBULENS_DISK_GUARD` (`on`, `warn` = measure and warn but never
delete, `off`). Details, behaviour on SQLite and Postgres and the upgrade notes: [ON-PREM.md](ON-PREM.md) "Disk guard and the Storage page".

## 5. Install

Pick **one**.

### A. Kubernetes (recommended)

**Bare metal, every app traced with no restarts (eBPF is on in `values-baremetal.yaml`):**

```bash
TOKEN=<the token from step 4>
helm upgrade --install nebulens ./helm/nebulens -n observability --create-namespace \
  -f helm/nebulens/values-baremetal.yaml \
  --set image.repository=ghcr.io/nebulens-dev/nebulens \
  --set-string image.tag=11.9.51 --set image.pullPolicy=Always \
  --set persistence.storageClass=local-path \
  --set auth.token=$TOKEN \
  --set collector.traceSamplingPercent=100 \
  --set-string collector.clusterName=baremetal \
  --wait --timeout 10m
```

Your applications are not restarted or changed: one eBPF agent per node traces them from the kernel. Needs Linux 5.8+ on
every node (`uname -r`; `ls /sys/kernel/btf/vmlinux` must exist). Turn it off with `--set ebpf.enabled=false`.

**Bare metal, everything on (eBPF + OpenTelemetry Operator + automatic agent injection):** same command plus
`values-full.yaml` and your application namespaces. Each workload in those namespaces restarts once to get the language
agent (here 10 every 5 minutes); everything else stays on eBPF with no restart.

```bash
helm upgrade --install nebulens ./helm/nebulens -n observability --create-namespace \
  -f helm/nebulens/values-baremetal.yaml -f helm/nebulens/values-full.yaml \
  --set image.repository=ghcr.io/nebulens-dev/nebulens \
  --set-string image.tag=11.9.51 --set image.pullPolicy=Always \
  --set persistence.storageClass=local-path \
  --set auth.token=$TOKEN \
  --set-string collector.clusterName=baremetal \
  --set "autoInstrumentation.autoInject.namespaces={shop,payments}" \
  --set autoInstrumentation.autoInject.maxChangesPerRun=10 \
  --set-string autoInstrumentation.autoInject.schedule="*/5 * * * *" \
  --wait --timeout 10m
```

Leave out the Operator (`--set opentelemetry-operator.enabled=false`) if the cluster already runs one. Apps whose language
cannot be read from the Deployment are skipped (still traced by eBPF); label them `nebulens.io/language=java` (or `dotnet`,
`python`, `nodejs`, `go`).

Check it:

```bash
kubectl -n observability get pods -o wide        # nebulens-0, collectors, one nebulens-ebpf per node
kubectl -n observability logs -l app.kubernetes.io/component=ebpf --tail=-1 | grep -o "type=[a-z]* service=[^ ]*" | sort -u
```

- Use `values-eks.yaml`, `values-aks.yaml` or `values-openshift.yaml` instead of `values-baremetal.yaml` on those platforms.
- Edit the values file first if your cluster has no `local-path` storage class (`kubectl get storageclass`).
- Always pass the image tag with `--set-string`.

Open the UI:

```bash
kubectl -n observability port-forward pod/nebulens-0 4318:4318      # then http://localhost:4318
# or, with the default NodePort: kubectl -n observability get svc nebulens  ->  http://<node-ip>:<nodePort>
```

### B. One VM with Docker

```bash
cd deploy/vm
cp .env.example .env        # set NEBULENS_TOKEN to your token, and NEBULENS_IMAGE=ghcr.io/nebulens-dev/nebulens:11.9.51
docker compose up -d
docker compose ps           # both services should be running / healthy
```

Open `http://<vm-ip>:4318`.

### C. Just try it on a laptop

One container with SQLite, reachable from this machine only:

```bash
export NEBULENS_TOKEN=$(openssl rand -hex 24) && echo "token: $NEBULENS_TOKEN"
docker compose -f deploy/quickstart/docker-compose.yml up -d --wait
# optional sample traffic from 23 simulated services:
docker compose -f deploy/quickstart/docker-compose.yml --profile demo up -d
```

Open <http://localhost:4318>. Remove it and its data with `docker compose -p nebulens-quickstart down -v`.

## 6. First login

1. Open the UI. If it asks for a token, go to **Settings → Access**, paste your token and click **Save token**.
2. A new install runs on the free **Community** plan, which is fully usable without a key. To try Pro, open **Settings → Plan**, copy the install ID and use **Request a 14-day Pro trial key** (it opens an email to sales@nebulens.dev that you send yourself; NebuLens sends nothing). Paste the key you get back into the same panel. The key only unlocks Pro features for 14 days; then the install is back on Community with all its data.
3. The **Get started** page shows the commands to connect data sources from this point on.

## 7. Get data in

**Kubernetes:** the chart already installs an OpenTelemetry Collector on every node. Within a minute or two you will see pod logs, node
and cluster metrics, and the **Kubernetes** page fills, without changing any application.

**Your applications' traces:**

- **Every app, no code changes, no restarts (Kubernetes, eBPF):** one switch traces every application in every namespace
  from the Linux kernel: HTTP, gRPC, SQL, Redis, Kafka and more, for Java, .NET, Go, Python, Node.js, Ruby and Rust.
  Calls between services are joined into one trace, so the service map fills by itself.

  ```bash
  helm upgrade nebulens ./helm/nebulens -n observability --reset-then-reuse-values --set ebpf.enabled=true
  ```

  Running pods are picked up within seconds. Needs Linux 5.8+ (RHEL 8 works) and runs one privileged agent per node.
  NebuLens' own namespace is never traced; skip others with `--set "ebpf.excludeNamespaces={ns1,ns2}"`.
- **Deeper detail for chosen services (language agent):** for spans inside your code (functions, custom attributes),
  enable the OpenTelemetry Operator once, then switch it on per workload:

  ```bash
  helm upgrade nebulens ./helm/nebulens -n observability --reset-then-reuse-values --set opentelemetry-operator.enabled=true --wait --timeout 5m
  scripts/instrument.sh java -n my-namespace my-deployment       # also: dotnet, python, nodejs, go
  ```

  The pod restarts once with the language agent attached, and eBPF then skips it. Do not enable the Operator if it is
  already installed in the cluster.
- **Everything at once (full test):** `helm/nebulens/values-full.yaml` turns on the collector (keeping every trace), eBPF,
  the OpenTelemetry Operator and automatic agent injection. On bare metal:

  ```bash
  helm upgrade --install nebulens ./helm/nebulens -n observability --create-namespace \
    -f ./helm/nebulens/values-baremetal.yaml -f ./helm/nebulens/values-full.yaml \
    --set image.repository=ghcr.io/nebulens-dev/nebulens --set-string image.tag=11.9.51 \
    --set persistence.storageClass=local-path \
    --set auth.token=$(openssl rand -hex 24) \
    --set "autoInstrumentation.autoInject.namespaces={shop,payments}" \
    --wait --timeout 10m
  ```

  eBPF traces every app straight away. Every 10 minutes the injector also adds the language agent to up to 3 workloads in
  the listed namespaces (each restarts once) for in-code detail. Use the same token on later upgrades, or keep it in a
  secret (`auth.existingSecret`).
- **Apps that already use OpenTelemetry:** point their OTLP exporter at the collector,
  `http://nebulens-collector.observability.svc.cluster.local:4319` (inside the cluster), or straight at NebuLens on port 4318 with the
  header `Authorization: Bearer <token>`.
- **Docker VM:** apps send to `http://<vm-ip>:4319` (the host collector) or `http://<vm-ip>:4318`.

**Restarts:** Insights lists applications that restarted, with no alert rule. Kubernetes needs nothing extra. On a VM, turn on process
monitoring or have the application send `host.name`. No notification is sent, and nothing is reported while an application stays down;
see [Restart detection](ON-PREM.md#restart-detection), including what is not detected.

**Your website (optional):** the **Website** page explains itself and shows the one line to add to your site, with copy buttons.

**CPU and memory dashboard (optional):** the chart already collects host and pod CPU / memory. To get a ready-made
*Cluster - CPU & Memory* dashboard, run `python3 scripts/create-dashboards.py --url http://<host>:4318 --token <token>`. It also
tells you which panels have data yet (allow 2-3 minutes after install).

**Demo traffic (optional):** see [DEMO.md](DEMO.md) for a simulated 22-service shop with realistic faults.

## 8. Check that it works

```bash
python scripts/smoke.py http://<host>:4318 --token <your token>
```

It sends a test service and checks the UI and the main APIs. It ends with a line like `35/35 checks passed`.

On the first start NebuLens also fills its fast summary tables from any data already stored. When that is done the log says so:

```bash
kubectl -n observability logs nebulens-0 | grep "rollups ready"
# rollups ready: span rollup
# rollups ready: environment counts
# rollups ready: Kubernetes resource registry
```

Until those lines appear, some pages use slower queries (never wrong numbers). On a new install they appear within seconds.

## A quick tour

| Page | What it is for |
|---|---|
| **Home** | Requests, error rate, latency and the problems NebuLens found, on one screen |
| **Services** | Every service with request rate, errors, p50/p95/p99 latency, a health score and a trend |
| **Service map** | Which service calls which, built from traces; red means errors |
| **Traces** | Search requests and open one to see its path through every service |
| **Logs** | Search and filter; expand a row to see the full message, stack trace, pod and trace; error rows stand out |
| **Kubernetes** | Namespaces, workloads and pods, and which are instrumented |
| **Environments** | Each cluster or deployment environment with its namespaces |
| **Website** | What real visitors experience in their browsers (needs the website script) |
| **Dashboards, Alerts, SLOs, Synthetics** | Your own charts, alert rules with templates, service-level objectives, uptime checks |
| **Ask NebuLens** | Ask questions in plain English (button at the top) |

## AI assistant

**Ask NebuLens** always works with built-in rules, free, and no data leaves your network. Connect an AI model for AI answers. NebuLens works
with any provider; you bring your own model and key.

| Provider | Helm settings |
|---|---|
| Claude | `--set ai.enabled=true --set ai.provider=anthropic --set ai.existingSecret=nebulens-ai` |
| OpenAI, Azure OpenAI, Groq, Mistral, OpenRouter... | `--set ai.enabled=true --set ai.provider=openai --set ai.baseUrl=<https://.../v1> --set ai.model=<model> --set ai.existingSecret=nebulens-ai` |
| Self-hosted (Ollama, vLLM, LM Studio): nothing leaves your network | `--set ai.enabled=true --set ai.provider=openai --set ai.baseUrl=http://<ollama>:11434/v1 --set ai.model=llama3.1` |

Create the key secret first (not needed for a local model without a key):

```bash
kubectl -n observability create secret generic nebulens-ai --from-literal=api-key=<YOUR_API_KEY>
```

Then restart NebuLens (`kubectl -n observability rollout restart statefulset/nebulens`). The model must support tool (function) calling.
**Settings → AI assistant** shows whether it is on and, if not, why. With a cloud model, snippets of query results (service names, error
messages, log lines) are sent to that provider.

## Plans: Community, Pro and Enterprise

| | Community (free) | Pro | Enterprise |
|---|---|---|---|
| Traces, logs, metrics, service map, Kubernetes, eBPF tracing, built-in metrics, Live Insights, website monitoring | Yes | Yes | Yes |
| PII redaction, mTLS, signed images | Yes | Yes | Yes |
| Footprint | Up to 15 nodes across 2 clusters | Licensed nodes, unlimited clusters | Licensed nodes |
| Dashboards / alert rules / SLOs / synthetic checks | Unlimited / 50 / 5 / 10 | Unlimited | Unlimited |
| AI answers with your own model | 100 a month (`NEBULENS_COMMUNITY_AI_ANSWERS`); rule-based answers unlimited | Unlimited | Unlimited |
| Retention | Up to 14 days | Your choice | Your choice |
| SSO (OIDC) with viewer / editor / admin roles, audit log | No | Yes | Yes |
| Per-environment access, audit log streamed to a SIEM (syslog) | No | No | Yes |
| Support | Community | Email | Priority, response targets in your contract |

Prices: [pricing page](https://nebulens.dev/pricing.html). A 14-day Pro trial is available as a signed key on request (Settings → Plan); when it ends NebuLens keeps running as Community and
nothing is deleted. Going over your node count shows a banner; data is never refused.

**Licence key.** Pro and Enterprise keys start with `NBL1.` and carry the plan, the node count and the expiry date. They are
checked offline (nothing is sent anywhere) and cannot be created or edited without NebuLens' private signing key:

```bash
kubectl -n observability create secret generic nebulens-license --from-literal=license-key=NBL1....
helm -n observability upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set license.existingSecret=nebulens-license
```

Docker VM: set `NEBULENS_LICENSE_KEY=NBL1....` in `.env`. **Settings → Plan** shows the plan, the licensed nodes and how many
nodes are sending data.

## Upgrading

1. In your copy of the repository, run `git pull`.
2. Read the newest section of [UPGRADE.md](UPGRADE.md).
3. Kubernetes: `helm -n observability upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=<new tag>`.
   Docker VM: set the new `NEBULENS_IMAGE` in `.env`, then `docker compose up -d`.
4. Reload the browser once with **Ctrl+Shift+R** so it picks up the new UI.

Your data is kept. New tables are created automatically.

## 9. Storage and performance

- **Use local disk or SSD for the database.** NFS makes every page slow and is unsafe for SQLite (WAL); this is the most common cause of a slow install.
- **Or use Postgres:** set `NEBULENS_DATABASE_URL` (Helm: `--set postgres.enabled=true --set postgres.existingSecret=<secret>`), with a
  properly sized Postgres; a small free-tier database is too slow. See [ON-PREM.md](ON-PREM.md).
- **Give it memory:** roughly the size of the database.
- **Retention and the disk guard:** `NEBULENS_RETENTION_HOURS` (default 72) removes data by age; the disk guard (section 4a) also removes the **oldest** data when the database reaches its size cap, so a small disk does not fill. Watch **Storage** in the console.
- NebuLens is a single instance: keep one replica.

## Troubleshooting

| Symptom | What to check |
|---|---|
| Pages are slow | Storage on NFS? Not enough memory? Wait for the `rollups ready` lines after an upgrade |
| `401` from the UI, API or collector | The token in Settings → Access or in the collector does not match `NEBULENS_TOKEN` |
| Pod `ImagePullBackOff` | The image is not in a registry the nodes can reach, or the tag was not passed with `--set-string` |
| Pod `Pending` | No storage class: set `persistence.storageClass` |
| UI unreachable from other machines (VM) | Firewall blocks port 4318 |
| No data | Run `scripts/smoke.py`; check `kubectl -n observability logs nebulens-0` and the collector pods |
| `403 tier_limit` when adding something | Community allows 2 clusters, 50 alert rules, 5 SLOs and 10 synthetic checks; a Pro trial key or a licence lifts that. There is no service limit |
| Old-looking page after an upgrade | Reload with Ctrl+Shift+R |
| AI answers not working | Settings → AI assistant shows the reason; the pod must be able to reach the model's address |

## Security checklist

- Verify the image signature before you deploy (step 3) and review the SBOM and vulnerability report on the GitHub release.
- A long random `NEBULENS_TOKEN`, different for every install. The chart refuses the placeholder tokens in its values files.
- HTTPS in front of port 4318 (any reverse proxy or ingress).
- Open only the ports you use: 4318 (UI and API), and 4317 / 4319 for the collector if other machines send to it.
- For a website, use an ingest-only token (`NEBULENS_INGEST_TOKEN`), never the admin token: web pages are public.
- Keep API keys in Kubernetes secrets or environment variables, never in values files or in Git.
