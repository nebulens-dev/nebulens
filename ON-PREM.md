# NebuLens on-premises

NebuLens runs entirely inside your network. By default it stores everything in one SQLite file, so there is no database to install.

| You have | Use | Section |
|---|---|---|
| A Kubernetes cluster (k3s, kubeadm, Rancher, OpenShift) | Helm chart | [Kubernetes](#kubernetes-bare-metal) |
| One Linux VM or server, Docker allowed | Docker Compose | [VM with Docker](#vm-with-docker) |

Every path ends with the same check: [Verify](#verify).

## 1. Get the image onto your machines

Kubernetes and Docker both need the `nebulens` image. Pick the one that matches your site.

**Private registry (most common).** On a machine with Docker:

```bash
docker pull ghcr.io/nebulens-dev/nebulens:11.9.67
docker tag ghcr.io/nebulens-dev/nebulens:11.9.67 registry.example.com/nebulens:11.9.67
docker push registry.example.com/nebulens:11.9.67
```

**Air-gapped, no registry.** Export once, copy the file, import on each node:

```bash
docker pull ghcr.io/nebulens-dev/nebulens:11.9.67
docker save ghcr.io/nebulens-dev/nebulens:11.9.67 | gzip > nebulens-11.9.67.tar.gz

# on every Kubernetes node (or the Docker VM):
gunzip -c nebulens-11.9.67.tar.gz | sudo k3s ctr images import -            # k3s
gunzip -c nebulens-11.9.67.tar.gz | sudo ctr -n k8s.io images import -      # kubeadm with containerd
gunzip -c nebulens-11.9.67.tar.gz | docker load                              # plain Docker
```

The OpenTelemetry Collector image (`otel/opentelemetry-collector-contrib:0.167.0`) comes from Docker Hub. In an air-gapped site, mirror it the same way and set `collector.image` in the Helm values.

## Kubernetes (bare metal)

Prerequisites: `kubectl` and `helm` pointed at your cluster, and a storage class (`kubectl get storageclass`).

**1. Choose storage and exposure.** The commented options are in `helm/nebulens/values-baremetal.yaml`. Storage defaults to `local-path` (the k3s default); change `persistence.storageClass` if you use Longhorn, OpenEBS or Rook-Ceph (not NFS: SQLite is unsafe on it). The UI is exposed as a `NodePort` by default; switch to `LoadBalancer` if you run MetalLB, or enable `ingress`.

**2. Install.**

```bash
helm install nebulens ./helm/nebulens -n observability --create-namespace \
  -f helm/nebulens/values-baremetal.yaml \
  --set image.repository=registry.example.com/nebulens \
  --set-string image.tag=11.9.67 \
  --set auth.token=$(openssl rand -hex 24)
```

- Air-gapped, image imported on every node: use `--set image.repository=ghcr.io/nebulens-dev/nebulens --set image.pullPolicy=Never`.
- Private registry that needs a login:
  ```bash
  kubectl -n observability create secret docker-registry regcred \
    --docker-server=registry.example.com --docker-username=<user> --docker-password=<password>
  # then add to the helm command:
  --set imagePullSecrets[0].name=regcred
  ```
- Always pass the tag with `--set-string`. A tag made only of digits is otherwise read as a number and breaks the image name.
- NebuLens uses SQLite and must stay at one replica. On a multi-node cluster, pin it to one node with `nodeSelector` (see the values file).

**3. Reach the UI.**

```bash
kubectl -n observability get svc nebulens                  # NodePort: open http://<any-node-ip>:<nodePort>
kubectl -n observability port-forward pod/nebulens-0 4318:4318   # quick look: http://localhost:4318
```

The bundled collector DaemonSet collects pod logs and node and cluster metrics automatically. Point your applications at `http://nebulens-collector.observability.svc.cluster.local:4319` (OTLP/HTTP).

**Tracing without code changes (optional).** NebuLens can switch on distributed tracing for Java, .NET, Python, Node.js and Go services with no code or image changes, using the OpenTelemetry Operator.

```bash
# Install the Operator together with NebuLens (add this to the helm install/upgrade command above):
#   --set opentelemetry-operator.enabled=true --wait --timeout 5m
# Do not enable it if the Operator is already installed on the cluster.

kubectl get instrumentation -n observability             # should list "nebulens"

# Switch tracing on per workload (pods restart; use --remove to switch it off again):
scripts/instrument.sh java   -n <namespace> <deployment>
scripts/instrument.sh dotnet -n <namespace> <deployment> --musl   # --musl only for Alpine images
```

Traces appear under Traces within a minute. The Operator and agent images come from `ghcr.io`; in an air-gapped site, mirror them to your registry and set `manager.image.repository` under `opentelemetry-operator:` and the agent images in `helm/nebulens/templates/instrumentation.yaml`. If an app already ships another APM agent (for example Elastic APM), turn that agent off first.

**4. Upgrade and remove.**

```bash
helm upgrade nebulens ./helm/nebulens -n observability -f helm/nebulens/values-baremetal.yaml \
  --set image.repository=registry.example.com/nebulens --set-string image.tag=11.9.67 \
  --set auth.token=<same token>
helm uninstall nebulens -n observability      # the data volume is kept until you delete the PVC
```

Pass the full set of values on upgrade rather than `--reuse-values`, which keeps stale defaults across chart versions.

## OpenShift (OCP 4.x, OKD, ROSA, ARO)

```bash
oc new-project nebulens
helm install nebulens ./helm/nebulens -n nebulens -f helm/nebulens/values-openshift.yaml \
  --set image.repository=<your-registry>/nebulens --set auth.token=<CHOOSE_A_TOKEN>
oc get route nebulens -n nebulens          # the UI URL
```

OpenShift differs from vanilla Kubernetes in three ways, all handled by that values file:

- **No fixed UID.** `restricted-v2` assigns each pod a UID from the project's range, so the chart's default `runAsUser`/`fsGroup` are cleared. (Clearing needs `null`, not `{}` — Helm merges maps, so an empty map would leave the defaults in place.)
- **Container logs need an SCC.** Reading `/var/log/pods` is a hostPath mount, which `restricted-v2` forbids, so the chart ships its own SCC for the collector's ServiceAccount (`openshift.scc.enabled`). It allows a read-only `/var/log` host path and nothing else: no privileged container, no added capabilities, no host network or PID. Installing an SCC needs cluster-admin once. To avoid it entirely, set `collector.enabled=false` and send OTLP straight to NebuLens — you then lose container-log collection and node metrics.
- **Routes replace Ingress.** `openshift.route.enabled` creates one with edge TLS.

For zero-code tracing, install the **Red Hat build of OpenTelemetry** from OperatorHub (it is the same Operator), leave `opentelemetry-operator.enabled=false`, and use `scripts/instrument.sh`.

## AWS (EKS) and Azure (AKS)

```bash
helm install nebulens ./helm/nebulens -n observability --create-namespace \
  -f helm/nebulens/values-eks.yaml --set auth.token=<CHOOSE_A_TOKEN>     # or values-aks.yaml
```

Edit the values file first: it ships placeholders for the image registry (ECR or ACR), the storage class (`gp3` / `managed-csi-premium`), the ingress (ALB with an ACM certificate on EKS, nginx with cert-manager on AKS) and the hostname. The collector's `resourcedetection` processor adds cloud attributes (region, instance, cluster) automatically on both, with no configuration.

## VM with Docker

Needs Docker with the Compose plugin. Files are in `deploy/vm/`.

```bash
cd deploy/vm
cp .env.example .env          # set NEBULENS_TOKEN (openssl rand -hex 24); set NEBULENS_IMAGE if you use a registry
docker compose up -d
docker compose ps             # both services should be "running" / "healthy"
```

Open `http://<vm-ip>:4318`. Applications send OTLP to `http://<vm-ip>:4318` directly, or through the host collector on `:4317` (gRPC) and `:4319` (HTTP), which since 11.9.67 listen on this machine only (the collector's receivers have no authentication; set `NEBULENS_OTLP_BIND=0.0.0.0` in `.env` to open them, and firewall them yourself). Set `NEBULENS_INGEST_TOKEN` too and the collector sends with that instead of the admin token. The collector also reports the VM's CPU, memory, disk, network and load as the service `host-metrics`.

Data lives in the `nebulens-data` Docker volume and survives restarts and upgrades.

Upgrade: load or pull the new image, set `NEBULENS_IMAGE`, then `docker compose up -d`.

`NEBULENS_HOST=0.0.0.0` in the env file is required for other machines to connect; the default is localhost only.

## Restart detection

Insights (and Ask NebuLens) list applications that restarted in the selected time window. No alert rule is needed. **No notification
is sent, and nothing is reported while an application stays down:** a finding appears once the application is running again. To be
notified on Kubernetes, create an alert from the *Pod restarts* template.

| Where | What NebuLens reads | What you have to do |
|---|---|---|
| Kubernetes | growth of `k8s.container.restarts` | nothing with the bundled chart collector |
| Processes on a VM or server | the collector's process scraper: a process ended and another with the same command started | turn it on, below |
| Applications with an OpenTelemetry SDK | a new `service.instance.id` or `process.pid` for the same service on the same host or pod | the application must send `host.name` (or `k8s.pod.name`) |

One or two restarts of the same thing in the window are a warning, three or more are critical. The list is worked out in the background,
so a restart can take about a minute to appear.

### Processes on a VM (opt-in)

Add to `deploy/vm/.env`, then run `docker compose up -d`:

```bash
COMPOSE_FILE=docker-compose.yml:docker-compose.processes.yml
NEBULENS_PROCESS_NAMES='["^java$", "^node$"]'     # regular expressions matched against executable names
NEBULENS_HOST_NAME=my-server                      # shown in the findings; do not change it between restarts
```

Only processes whose executable name matches are read. Names differ between systems: `^python$` does **not** match `python3`,
`python3.12`, or `gunicorn` or `uvicorn` started by their own command. For Python applications use for example
`'["^python[0-9.]*$", "^gunicorn$", "^uvicorn$"]'`.

**What is sent and stored.** For each matching process, every 30 seconds: the pid, parent pid, executable name, start time, memory use,
your `NEBULENS_HOST_NAME`, and these, taken from the command line:

- a SHA-256 of the whole command line. It is not salted, so someone who can read your NebuLens data can test a guessed command line
  against it;
- the script or jar file name, only for `java [JVM options] -jar name.jar` (`-cp`, `--module-path` and `--add-opens` with their values may come before `-jar`) or `python|node|ruby|php|dotnet name.ext` (a few options without a
  value, such as `python -u`, may stand in between). Any other form gives no name, and the value of an option is never used;
- a `name:` prefix, if the command line starts with one (as in `nginx: master process`);
- a flag saying that the command line mentions "worker" or "multiprocessing".

The command line itself, the executable path and the owner are removed before the data leaves the collector.

### A collector installed directly on the server

This needs the **contrib** build of the OpenTelemetry Collector (`otelcol-contrib`; tested version 0.167.0). We tested this variant in a
container, not as a native service.

1. Copy `deploy/vm/otel-collector.processes.yaml` and delete its `root_path: /hostfs` line.
2. The file defines the receiver, the processor and a `metrics/apps` pipeline, but not the memory limiter, the batch processor or the
   exporter that the pipeline uses. Put them in a second file, `nebulens.yaml` (or add them to your own configuration, and name your
   own exporter in the `metrics/apps` pipeline):

   ```yaml
   processors:
     memory_limiter: { check_interval: 1s, limit_percentage: 80, spike_limit_percentage: 25 }
     batch: {}
   exporters:
     otlphttp/nebulens:
       endpoint: http://your-nebulens:4318
       headers: { Authorization: "Bearer ${env:NEBULENS_TOKEN}" }
   ```

3. Set `NEBULENS_PROCESS_NAMES` and `NEBULENS_HOST_NAME` (and `NEBULENS_TOKEN`, an ingest token) in the service's environment. The
   collector does not start if either of the first two is unset. **A variable that is set but empty is not caught:** an empty
   `NEBULENS_PROCESS_NAMES` reads every process, and an empty `NEBULENS_HOST_NAME` sends no host name.
4. Run `otelcol-contrib --config=nebulens.yaml --config=otel-collector.processes.yaml`.

If you copy only the receiver and processor into an existing configuration, you also have to add a pipeline that connects them to your
exporter, and define every processor that pipeline names.

### Applications with an OpenTelemetry SDK

Set on the application, for example:

```bash
export OTEL_RESOURCE_ATTRIBUTES=host.name=$(hostname)
export OTEL_EXPERIMENTAL_RESOURCE_DETECTORS=process     # optional, Python: also sends the pid
```

Tested with the Python SDK 1.46.1, which sends a new `service.instance.id` on every start by itself. Other SDKs work if what they
send has `host.name` and a `service.instance.id` or `process.pid` that changes on restart; we have not tested them.

Resource attributes are [redacted at ingest](#redacting-sensitive-data-before-it-is-stored) like other attributes. If your SDK sends the
command line (`process.command_line`, `process.command_args`), a secret in a form the rules do not recognise is stored with it.

### What is not detected

- **An application that is down and has not come back.** Nothing is reported while it stays down. To be told, add a synthetic check
  for it, or the *traffic dropped to zero* alert (services with traces only).
- A program none of whose runs has lasted 2 minutes, for example one that has crashed since its very first start.
- Process scraper: a process that lives and dies between two 30-second samples is not seen. A new version whose command line differs
  (for example `app-1.jar` to `app-2.jar`) is a different process. Worker processes forked by a parent of the same program are
  ignored; this was tested in containers with real gunicorn, nginx and Python multiprocessing pools, not with php-fpm.
- SDK: if several processes of one service run on one host, one of them restarting is not reported; all of them being replaced is.
  A container that is re-created gets a new host name, so it is not matched with the old one.
- Kubernetes: a pod that is deleted and created again (a deploy) is not a restart, and neither is a restart that happened before the
  first sample of a new pod. Restarts from before the upgrade to 11.9.49 are not listed.
- On very large installs only the 50,000 most recently seen process and container records are compared.

### What can be listed when nothing crashed

- A deliberate stop and start (a deploy, `systemctl restart`, a reboot) is a restart and is listed.
- A scheduled job (cron, a timer) is listed as restarting once any of its runs has lasted 2 minutes or longer.
- With a Python pattern such as `^python[0-9.]*$`, NebuLens's own server on the same machine matches too, so it is listed after
  its own restarts, including upgrades.
- On Kubernetes without the restart counter, an SDK pod that is re-created under the same name (a StatefulSet) is listed.
- Two processes of one service on one host that send data rarely can look like a restart until the first one reports again.

### How findings are grouped

- Process scraper findings are grouped by **script or jar name** (executable name where there is none) on each host, not by command
  line. Two different programs both called `app.py` on one host appear as one finding, with their restarts added together, and its
  pids may belong to either.
- An application watched by both the process scraper and its SDK is **usually listed twice**, once by process and once by service.
  The two are merged only when the SDK sends `process.pid` and it is the pid the host sees (so not for an application in a container).

## Reinstalling: wait for the old Service to go

If you `helm uninstall` and then `helm install` again at once with `service.type=LoadBalancer`, the cloud keeps the old `nebulens` Service for a minute or more while it releases the load balancer. Helm sees that Service, treats it as present, and the cloud then finishes deleting it: the release shows `deployed` but there is no `nebulens` Service and no external address. This is Helm and cloud behaviour, not something the chart does. Wait until `kubectl -n observability get svc nebulens` says not found before reinstalling, or run `helm upgrade` with the same values afterwards, which creates the Service again.

## Optional: use your own Postgres

Set `NEBULENS_DATABASE_URL=postgresql://user:password@host:5432/dbname?sslmode=require`. NebuLens creates its own schema (`nebulens`, change with `NEBULENS_PG_SCHEMA`) and tables on first start, so you only need an empty database and a user that can create schemas. SQLite is simpler and faster for a single instance, so use Postgres only if you need it. Use a Postgres with real disks and memory; a small shared or free-tier instance makes the dashboards slow.

In Helm: create a secret holding the URL, then `--set postgres.enabled=true --set postgres.existingSecret=<secret> --set persistence.enabled=false`.

## Environments (namespaces, clusters, deployment environments)

The **Environments** page lists every connected slice of telemetry with its services, span volume, error rate and log errors. Nothing to configure: an environment registers itself the first time data arrives. Each span, log and metric is tagged, resolved in this order:

1. `deployment.environment` — a service that labels itself `staging` or `production` wins.
2. the cluster — `k8s.cluster.name` from telemetry, or `env.NEBULENS_CLUSTER_NAME` from the chart.

Namespaces are listed **inside** each environment, not treated as environments themselves. On a single cluster with no cluster name set, everything rolls up into one environment called `default`; set `NEBULENS_CLUSTER_NAME` to name it after your cluster (e.g. `staging-baremetal`).

The bundled collector already adds the namespace. To label a service explicitly, set `OTEL_RESOURCE_ATTRIBUTES=deployment.environment=production` on it.

**Connecting more clusters to one console.** One NebuLens can show any number of clusters. Each cluster runs a small agent (the collector, no server) that sends to this console with its **own token**:

1. In the console open **Clusters → Add cluster**, give it a name, and copy the token. It is shown once; NebuLens keeps only a hash.
2. The dialog shows the commands for the new cluster. They create a Secret with the token and install the chart in agent-only mode:

```bash
kubectl create namespace observability
kubectl -n observability create secret generic nebulens-cluster-token --from-literal=token=<TOKEN>
helm upgrade --install nebulens-agent ./helm/nebulens -n observability -f helm/nebulens/values-agent.yaml \
  --set collector.clusterName=<cluster-id> --set collector.remote.endpoint=http://<console-host>:<port>
```

3. The cluster shows as **live** on the Clusters page within a minute and as its own environment everywhere else. Every page can be filtered by it (`?env=<cluster-id>`), and the Kubernetes page has a cluster selector.

What the console guarantees:

- **The token decides the cluster.** Everything sent with a cluster's token is stored under that cluster, whatever `k8s.cluster.name` or `deployment.environment` the sender claims. A cluster cannot write into another cluster's environment.
- **Each token is its own credential.** Rotate it, disable it or remove it without touching the other clusters. A rotated, disabled or removed token stops working within about 10 seconds.
- **Only administrators** can list, create, rotate or remove cluster tokens (`/api/clusters`). Creating, rotating and removing are written to the audit trail; the token itself is never logged.
- **Make the console refuse anonymous senders.** Set `auth.ingestToken` (`NEBULENS_INGEST_TOKEN`). Without any global token the console still accepts data without one, and the Clusters page warns about it. The console's own collector then needs `auth.token`.
- **The cluster must be able to reach the console.** Use the console's NodePort, LoadBalancer or ingress address. For HTTPS with a self-signed certificate set `collector.remote.insecureSkipVerify=true`, or better, give the console a certificate the cluster trusts.
- An agent-only install can still run the OpenTelemetry Operator and auto-injection (`opentelemetry-operator.enabled=true`); the injected agents send to the cluster's own collector, which forwards to the console.

Hosted (multi-tenant) mode manages data separation with organizations and projects instead; the Clusters page is for self-hosted consoles.

**Per-environment access control (Enterprise).** Limit an SSO group to certain environments:

```bash
curl -X PUT http://<nebulens>/api/environments/access -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H 'content-type: application/json' -d '{"grp":"dev-team","slugs":["cluster-a/application"]}'
```

Rules apply to SSO sessions only, matched against the group claim in `NEBULENS_OIDC_ROLE_CLAIM`. Behaviour worth knowing:

- With no rules configured, everyone sees every environment.
- Once any rule exists, a user whose groups match no rule sees nothing (deny by default).
- **Admins are always exempt**, so a bad rule can never lock every operator out.
- A restricted user asking for another environment gets `403 env_forbidden`, and pages that cannot apply the filter are refused rather than silently showing everything.
- API tokens (`NEBULENS_TOKEN`, `NEBULENS_READ_TOKEN`) are not restricted. Use SSO for per-environment access.

## Security defaults

- **The API is same-origin only.** `/api/*` sends no CORS headers, so a page on another site (or another host under the same parent domain) cannot read NebuLens data with a signed-in user's session. Only `/v1/*` (OTLP ingest) accepts cross-origin browser requests, for browser RUM, and it still requires the ingest token.
- **Response headers:** `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, a restrictive `Permissions-Policy`, and `Strict-Transport-Security` over HTTPS (also behind a proxy when `NEBULENS_TRUST_PROXY=1` and it sends `X-Forwarded-Proto: https`). Set `NEBULENS_ALLOW_FRAMING=1` only if you embed NebuLens in another page. Since 11.9.59 the console pages and static files also carry a Content-Security-Policy: scripts run only from NebuLens itself (no inline scripts, no other hosts) and the page cannot be framed; styles stay open because the UI sets them inline. It was checked on every console page in a real browser. `NEBULENS_CSP=off` removes it and any other value replaces it. The API and its documentation page are left out. The AI provider key saved in Settings is encrypted in the database with a key derived from `NEBULENS_SESSION_SECRET` (or, on SQLite, the secret file beside the database); a copy of the database file alone does not reveal it. With Postgres and no `NEBULENS_SESSION_SECRET`, the secret changes at every restart, so the key is kept as before: set the variable to get the encryption.
- **Internal addresses are blocked for outbound checks.** Synthetic checks and an AI endpoint entered in Settings refuse loopback, private (RFC 1918), CGNAT and in-cluster addresses, and always refuse cloud metadata addresses. The name is resolved once and the connection goes to that checked address, and redirects are re-checked. Set `NEBULENS_ALLOW_PRIVATE_TARGETS=1` to monitor internal URLs or use a local Ollama from Settings.
- **Environment-restricted users (Pro)** can read only the pages that can be limited to their environments (traces, metrics, services, stats, logs, environments). Other pages answer 403 for them.
- **The collector** authenticates with an ingest-only token, so a compromised node cannot use the admin token. With `auth.token` set the chart makes that token itself (kept across upgrades; set `auth.ingestToken` to choose it, or when you render the chart without cluster access). With `auth.existingSecret`, put the token in the key named by `auth.existingSecretIngestKey`. `collector.logs.enabled=false` drops the `/var/log` mount.
- **The container runs as uid 1000**, not root, and has a health check. Dependencies are pinned and scanned on every release.

## Integrations catalog (v9)

A new `/integrations` page lists every data source NebuLens knows about: Kubernetes, Java/Spring Boot, Node.js, Python, PostgreSQL, Redis, Kafka, nginx, Browser RUM. Each one bundles its own dashboards, alert templates, saved views, and a Setup tab with the exact commands to connect it.

**Install:** one click creates the dashboards and views for that integration. Re-installing is a no-op; uninstall removes exactly what the integration added (hand-made rules you built from a template are kept).

**Detection:** the detail page shows a green "● Receiving data" banner when the required attributes or metric names (listed on the Detection tab) are seen in the last hour. If dashboards look empty, this tab tells you which attribute is missing instead of leaving you to guess.

**Kubernetes integration** wraps the OpenTelemetry Operator approach — the Setup tab has the `helm upgrade --set opentelemetry-operator.enabled=true` command and the pod annotations for each language.

API: `/api/integrations`, `/api/integrations/{id}`, `/api/integrations/{id}/install`, `/api/integrations/{id}/uninstall`. Dashboards and views created this way sit alongside user-made ones; they are tracked by a per-integration manifest so uninstall never removes something a user added.

## Saved views, Errors page, PromQL, Browser RUM (v8)

**Saved views.** Every page that supports views has a `Views` button in its toolbar. Click a view to apply its filters. Pin views to the top with the star. Create your own with "Save current filters as view". NebuLens ships eight built-in views (all-errors, warn-and-up, pod-logs, kubernetes-events, noisy-services, recurring, latest-errors, frequent-errors). Deleting a built-in is remembered across restarts, so hiding it is a one-time choice. API: `/api/views`.

**Errors page.** A new page at `/errors` groups error-level logs by message pattern, showing count, affected services, first and last seen, and a sparkline per group. One row per *kind* of error, not per occurrence, so a flood of similar failures reads as one line. Click a row for the drawer with the example message and jump-to-logs or jump-to-trace buttons. Sort by most frequent, latest, first seen, or "new in the last 24 hours". API: `/api/errors`.

**PromQL (subset).** NebuLens answers a usable subset of PromQL at `/api/promql/query`, `/api/promql/query_range`, `/api/promql/labels` and `/api/promql/label/{name}/values`. These endpoints are for scripts and the NebuLens UI. They are not a complete Prometheus API, so NebuLens cannot yet be added as a Prometheus data source in Grafana. Supported: selectors with matchers (`=`, `!=`, `=~`, `!~`), range vectors (`[5m]`), `sum|avg|min|max|count` with `by` and `without`, `rate()`, `deriv()`, binary and comparison operators. Not yet supported: `histogram_quantile`, `topk`/`bottomk`, subqueries, `absent()`, string functions, the `@` modifier.

**Browser RUM.** Drop `<script src="<nebulens>/sdk/nebulens-rum.js" data-endpoint="<nebulens>" data-service="<name>" data-token="<ingest token>"></script>` into a page and NebuLens starts receiving page views, Core Web Vitals (LCP, CLS, INP, FID), uncaught errors, and slow `fetch`/XHR calls. Web pages are public, so use the ingest-only token (`NEBULENS_INGEST_TOKEN`), never the admin token. The SDK is under 9 KB, has no dependencies, and uses `navigator.sendBeacon` where available so data arrives even if the page unloads. A new page at `/browser` shows the summary. Send custom events with `nebulens.event("name", {attrs})`.

## Audit trail (Pro)

Every change, sign-in and sign-out is recorded with the actor, role, how they authenticated, the request, the response status, **the source IP** and the request id. Settings that regulated buyers ask about:

| Variable | Default | What it does |
|---|---|---|
| `NEBULENS_AUDIT_RETENTION_DAYS` | `90` | How long records are kept. **`0` keeps them forever** — use this where a retention period is mandated. |
| `NEBULENS_AUDIT_READS` | off | Also record every read (`GET /api/*`), so "who viewed production logs" is answerable. Adds one row per API call. |
| `NEBULENS_AUDIT_SYSLOG` | off | Mirror each record to a SIEM as RFC 5424 syslog, e.g. `siem.internal:514/udp` or `siem:601/tcp`. Best effort: if the SIEM is down, requests still succeed. |
| `NEBULENS_TRUST_PROXY` | off | Set to `1` behind an ingress so the real client IP is recorded instead of the proxy's. Only enable behind a proxy you control — any client can forge the header. |

**Tamper evidence.** Each record stores a SHA-256 hash of its own fields plus the previous record's hash. Editing or deleting any record breaks every hash after it:

```bash
curl -s -H "Authorization: Bearer $ADMIN_TOKEN" https://<nebulens>/api/audit/verify
# {"ok": true, "checked": 48213, "message": "48213 audit records verified; the chain is intact."}
```

A failure reports the exact record id and whether it was altered or removed. Records written by a NebuLens older than this release have no hash and are reported as `unchained` rather than as tampered with.

**Export for an auditor or SIEM import:**

```bash
curl -s -H "Authorization: Bearer $ADMIN_TOKEN" "https://<nebulens>/api/audit/export?since_minutes=43200" -o audit.csv
```

Filter the API with `actor`, `method`, `path_prefix`, `status` and `since_minutes`.

Two limits worth stating plainly: the chain proves records were not changed *in the database*, but an administrator with write access could rebuild the whole chain, so ship records to a SIEM (`NEBULENS_AUDIT_SYSLOG`) for independent retention. Audit rows live in the same database as telemetry, so they are included in its backup, not a separate one.

## Automatic severity (no configuration)

Many services write the level into the log text but leave the OTLP severity field empty, so every record would show as UNSET. NebuLens infers the level at ingest, the same approach Dash0's "Log AI" takes:

- Reads the level from the body: Java/Logback, .NET (`fail:`/`warn:`), Python, JSON `level`, logfmt `level=`, klog (`E1110 …`), and bare `ERROR`/`WARN`/`INFO` prefixes.
- Understands the Kafka client format (`%4|…|REQTMOUT|…`), bracketed mixed-case levels (`[Error]`), and Spring/Elastic notices.
- Recognises common framework noise: Spring Boot banner and JVM/agent startup lines as INFO; `Error:` / `Missing required environment variable` / `+-> Exception:` / `failed to …` as ERROR.
- Treats an uncaught Java stack trace or a `... warning:` line as ERROR / WARN.
- For access logs, infers from the HTTP status code: 2xx/3xx INFO, 4xx WARN, 5xx ERROR.
- Never overrides a severity the service already set, and tags inferred records with `nebulens.severity.inferred` (shown as a small `~` next to the level).

The Logs histogram shows the full breakdown (Error, Warn, Info, Debug, Unset), and each pattern shows its own severity mix, so "which services have errors" is visible at a glance rather than hidden in a single "Other" bucket.

When a log is a multi-line stack trace, the table row shows only its first line with a `+ stack` badge, so the list stays scannable. Clicking any log opens a slide-in detail panel with the full message, its attributes, resource metadata, and a link to the correlated trace.

## Logs: Table, Patterns and Groups

The Logs page has three views over the same filters:

- **Table** — the raw entries, with live tail.
- **Patterns** — near-identical messages collapsed into one row. Timestamps, ids, IP addresses, paths and numbers are replaced with placeholders, so a flood of 40 errors that differ only by a job id becomes a single `ERROR Export failed for job <n> after <qty>` row with a count. Click a pattern to drill into its entries.
- **Groups** — counts by any attribute, resource attribute or built-in field (service, severity, environment), with error counts per value. Click a value to filter by it.

`CSV` downloads the current view. The same views are available on the API: `/api/logs/patterns`, `/api/logs/groupby?field=…`, `/api/logs/fields` and `/api/logs/export`, each accepting the usual `minutes`, `service`, `min_severity`, `q_` and `env` filters.

## Redacting sensitive data before it is stored

Logs and attributes routinely carry card numbers, national IDs and credentials. NebuLens strips them **at ingest**, so a matched value is not written to the database or its backups. Each match becomes `<card:redacted>`, keeping the line readable.

This covers log bodies, span, log and metric attributes, and resource attributes (the details an SDK sends about the process and host). **Not covered:** the resource attributes that services, hosts and pods are grouped by are stored as sent: service name, namespace, instance id and version; deployment environment; host name and id; container id, name and image; Kubernetes names and uids; process id and executable name; and the SDK name, language and version. Do not put secrets in those. In `process.command_line` and `process.command_args` the value is masked too after an option or in a `name=value` whose name ends in `password`, `passwd`, `passphrase`, `secret`, `token`, `api-key`, `secret-key`, `access-key`, `private-key`, `requirepass` or `masterauth` (or the same with `_`), or ends in `-pass`, `_pass`, `-pwd` or `_pwd`, and after `--pass`, `--pwd` and `--auth`: for example `--client-secret x`, `SECRET_KEY=x` or `AWS_SECRET_ACCESS_KEY=x`. A name without a leading `-` is only matched as `name=value`. Pattern matching cannot catch everything: a password given as `-p value` or inside a connection URL is stored, and so is a secret under a name not listed here. Span names, metric names, log severity text and numeric attributes are not scanned either.

| Variable | Default | What it does |
|---|---|---|
| `NEBULENS_REDACT` | `card,ssn,iban,jwt,apikey` | Rules to apply. Also available: `email`, `phone`. `off` disables redaction. |
| `NEBULENS_REDACT_CUSTOM` | — | Your own patterns, `name=<regex>` separated by `;`, e.g. `acct=\bACC-\d{8}\b` |

Card numbers must pass the Luhn check **and** start with a real card-issuer prefix (Visa, Mastercard, Amex, Discover, JCB, Diners, UnionPay, Maestro), so order ids and 19-digit nanosecond timestamps are left alone while real card numbers are removed. Blank log lines are discarded at ingest (the count is in `/api/redaction`). `GET /api/redaction` reports the active rules and how much each has removed, which is useful evidence for a reviewer. Redaction applies to new data only; anything stored before a rule was enabled is unchanged.

## TLS and mutual TLS

NebuLens can terminate TLS itself, for sites with no ingress or service mesh:

```bash
NEBULENS_TLS_CERT=/certs/tls.crt
NEBULENS_TLS_KEY=/certs/tls.key
NEBULENS_TLS_KEY_PASSWORD=...        # only if the key is encrypted
NEBULENS_TLS_CLIENT_CA=/certs/ca.crt # also require a client certificate (mTLS)
```

With `NEBULENS_TLS_CLIENT_CA` set, only clients holding a certificate signed by that CA can connect, so an approved collector can send telemetry and nothing else on the network can — a common requirement for ingest endpoints in regulated networks. Mount the certificates with `extraVolumes` / `extraVolumeMounts` or a cert-manager Secret.

## High availability

> This multi-replica configuration exists in the chart, but failover and restarts under load have not been tested. The default install is a single server.

The default SQLite storage is single-writer, so `replicaCount` must stay at 1. For HA, move to Postgres:

```bash
kubectl -n observability create secret generic nebulens-db \
  --from-literal=database-url='postgresql://user:pass@host:5432/nebulens?sslmode=require'

helm upgrade --install nebulens ./helm/nebulens -n observability \
  --set postgres.enabled=true --set postgres.existingSecret=nebulens-db \
  --set auth.token="$NEBULENS_TOKEN" \
  --set persistence.enabled=false --set replicaCount=3 \
  --set highAvailability.podDisruptionBudget.enabled=true \
  --set highAvailability.antiAffinity=hard --set highAvailability.topologySpreadZones=true
```

The chart **refuses** more than one replica on SQLite rather than silently splitting your telemetry across replicas. HA then depends on your Postgres being highly available too, so use a managed or replicated instance and back it up; the audit trail lives in the same database.

## Air-gapped installation

> The bundle script exists but has not yet been independently tested end to end. Try it in a test environment first.

```bash
scripts/airgap-bundle.sh --with-operator            # on a machine with internet access
# carry nebulens-airgap-<date>.tar.gz across, then inside the network:
tar -xzf nebulens-airgap-<date>.tar.gz && cd airgap && ./load.sh registry.internal:5000
```

The bundle holds every container image, the chart, the docs and a `sha256sum` manifest that `load.sh` verifies before loading. NebuLens makes no outbound connection you have not configured — no licence check-in, no update ping, no usage telemetry — so it runs indefinitely with no internet access. A licence key is validated offline. The only outbound traffic is what you configure: alert webhooks, synthetic checks, your own identity provider, and the AI assistant if you enable it.

## Supply-chain evidence

From 11.9.11, `.github/workflows/release.yml` publishes each image only after the release checks and a vulnerability scan
pass. The image is signed with Sigstore (keyless), the CycloneDX SBOM is attached as a signed attestation, and the SBOM and
vulnerability report (SARIF) are files on the GitHub release. Verify the signature with:

```bash
cosign verify ghcr.io/nebulens-dev/nebulens:<tag> \
  --certificate-identity https://github.com/nebulens-dev/nebulens/.github/workflows/release.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## Disk guard and the Storage page

**Retention is time- and size-based.** Time retention (`NEBULENS_RETENTION_HOURS`, default 72; Community is limited to 14 days) removes data by
age. It cannot protect a small disk: a trace-heavy demo wrote about 5 GB an hour on three nodes. The **disk guard** adds a size cap. At 100% of
the cap it deletes the **oldest data first** (spans, logs and metrics by time), in batches of 2,000 rows, each its own short transaction, down to
90% of the cap. The guard tries to keep the volume from filling and to keep enough room to prune, but that is not guaranteed (see "Staying alive on a small volume" below). It removes healthy spans and logs before error ones, and it
leaves the newest 60 minutes alone until nothing else is left; if the database is still over the cap after that, it removes those too, because
the alternative is a full disk.

| Setting | Default | Effect |
|---|---|---|
| `diskGuard.maxDbGb` or `env.NEBULENS_MAX_DB_GB` | 80% of `persistence.size` (SQLite), else **20** | Size cap in GiB; a unit is accepted (`8`, `8GB`, `8GiB`, `500MB`, `1TB`; GB and GiB both mean 1024^3 bytes). `0` = no size cap. A value that cannot be read (`inf`, `lots`, `-1`) is **shown as an error on the Storage page and the banner** and the fallback applies meanwhile: 80% of the volume with SQLite persistence, otherwise the 20 GB default. Use one of the two, not both: if both are set, `env.` wins and the chart renders it once. The page shows where the cap came from: `env`, `chart` (diskGuard), `persistence` or `default`. |
| `diskGuard.minFreePercent` / `env.NEBULENS_MIN_FREE_PERCENT` | `10` | SQLite only: also prune when less than this share of the data volume is free. Never prunes NebuLens below 25% of the cap (at least 256 MB) for this reason, because the space may be taken by something else on the volume. `0` = off. |
| `diskGuard.mode` / `env.NEBULENS_DISK_GUARD` | `on` | `warn`: measure, show the banner and the Storage page, **never delete**. `off`: switch the guard off. |
| `env.NEBULENS_GUARD_GRACE_MINUTES` | `60` | See "After an upgrade". |
| `env.NEBULENS_GUARD_KEEP_MINUTES` | `60` | The newest data the guard avoids touching. |
| `env.NEBULENS_GUARD_RESERVE_MB` | 2% of the volume, 32 to 256 | SQLite: size of the emergency reserve file (`<database>.reserve`) kept next to the database. `0` = none. |
| `env.NEBULENS_GUARD_BACKPRESSURE` | `on` | `off`: never refuse data (the volume can then fill and wedge the database). |
| `env.NEBULENS_SQLITE_COMPACT` | `auto` | `auto`: an existing SQLite file of 1 GiB or less is rebuilt once at start (needs about 2.5x its size free); `force`: any size; `off`: never. |

GiB: `NEBULENS_MAX_DB_GB=16` means 16 x 1024^3 bytes. The guard is off in hosted (multi-tenant) mode.

### What the Storage page shows

**Storage** (rail, under Configure; the menu item, the page and `GET /api/storage` are for administrators only; the banner is shown to every signed-in user, and the two metrics can be read by anyone who is not limited to some environments) show: database size now, the cap and where it came from, percent
used, size by table (spans, logs, metrics, rollups), the span of data held (oldest and newest timestamp), net growth per hour over the last hours,
projected days until the cap and until the volume is full, the guard state, how much it has removed since start and when it last pruned. States:
**ok** (below 80% of the cap), **warning** (80% and above, or short of free space), **pruning** (the guard is removing data, or did in the last 10 minutes),
**critical** (at or over the cap and not coming down, refusing data, or the volume nearly full), **error** (the guard tried to remove data and could not; the page shows the database error). A banner appears on every page from 80%: *"Storage is 87% of its
20 GB limit; ..."*. Two alert templates use the new built-in metrics `nebulens.storage.used_percent` and `nebulens.storage.pruned_bytes` (service
`nebulens-storage`): *Storage above 80% of its limit* and *Disk guard is deleting data*. Callers limited to some environments do not see the page, the metrics or the banner.

Projections are a guide: the first days look steep because time retention has not started deleting yet.

### What really happens to the disk

- **SQLite.** Deleted rows free no file space until a vacuum. New database files use `auto_vacuum=INCREMENTAL`; after every batch the guard returns the freed pages in small steps and checkpoints the WAL, so the **file really shrinks** (we measured it, see below). Time retention also returns its freed pages now. An **existing** file created by an older NebuLens is in the old mode: at 1 GiB or less NebuLens rebuilds it once at start (`VACUUM`, a short start-up delay, needs about 2.5x the file's size free); a larger file is left alone and the Storage page says so. Then the guard still holds the database under the cap by **live bytes** (pages in use), freed pages are reused and the file stops growing, but it does not get smaller. To let a large file shrink: stop, free disk for about 2.5x its size, set `NEBULENS_SQLITE_COMPACT=force`, start, wait for the rebuild, remove the setting.
- **PostgreSQL.** Deleted space is reused by new rows, and a plain `VACUUM` can give empty pages at the end of a table back to the disk, so the allocated size **often falls (in one QA run 7.1 to 3.5 GB) but is not guaranteed to**; only `VACUUM FULL` or `pg_repack` return everything (they lock or copy the tables; NebuLens does not run them). So the guard budgets the **estimated live size** of the NebuLens tables (live rows x average stored row width from the planner statistics x index overhead; it ran within about 1% of a `VACUUM FULL` in our test, but it is an estimate) and runs a plain `VACUUM (ANALYZE)` after each prune so the space is reusable at once. The Storage page shows both the live estimate and the allocated size, and `reclaimable_bytes` is what could still be returned by a `VACUUM FULL`. Put Postgres on its own volume, leave headroom of at least the cap again for WAL and vacuum, and monitor that volume yourself: NebuLens cannot see Postgres' disk. We do not claim a guarantee that Postgres cannot fill its volume.

### Staying alive on a small volume

A guard that needs disk space to delete data fails on a full disk, so it does not wait for 100%:

- **Early and continuous.** Pruning starts at 100% of the cap or when the volume has less than `NEBULENS_MIN_FREE_PERCENT` (10) free, runs back to back (a new pass every 1 to 2 seconds while it is behind, 20 seconds of work per pass), and once started it **carries on to 90% of the cap** and then holds. Batches grow (up to 20,000 rows) while removal is slower than the measured ingest rate.
- **Write-ahead log (SQLite).** Recent writes sit in a `-wal` file next to the database. Once it passes 4% of the volume (between 16 and 256 MB) NebuLens tries to empty it, which running queries can delay; before storing on a nearly full volume it waits longer for them, and when the volume is nearly full it refuses new data while the file is above four times that figure. On a volume with plenty of room nothing is refused for this reason, and a long-running query can keep the file large (we saw 796 MB against an 80 MB limit). In our tests on a nearly full volume the file reached at most 170 MB on 1 GiB.
- **Backpressure.** NebuLens answers `/v1/traces`, `/v1/logs` and `/v1/metrics` with **HTTP 429 and `Retry-After: 10`** and stores nothing when the volume has less than about 16 MB free (or half the reserve), counting the space the database still needs to apply its write-ahead log; when a request is too large for the room left on a nearly full volume; or when the database is above 115% of its cap and still growing. It resumes by itself, logs when the whole intake stops and starts, and the Storage page shows "New data: refused" and the count. Collectors retry; **data that a sender cannot hold and send again is lost at the sender**. (`warn` mode never refuses.)
- **Emergency reserve.** SQLite: a preallocated file (`<database>.reserve`, 2% of the volume, 32 to 256 MB) is kept next to the database. It is first made only while the volume has three times its size free. If the volume fills anyway, NebuLens deletes it to make room, applies the write-ahead log, deletes old data, and makes the reserve again as soon as it fits (smaller, if the whole size no longer does). A pod that restarts on a full volume does the same at start. If nothing helps, the page says `error` with the database error.
- **What was tested (11.9.51).** Docker, one node, SQLite on a RAM-backed volume, 8 senders posting 3.3 MB log batches, offered 20 to 32 GB per hour. On 1 GiB (cap 0.8 GB) and 384 MiB (cap 0.3 GB), runs of 2 and 8 minutes kept at least 12 MB free (4 to 24 MB in some other runs) and data was accepted again after the load stopped. With logs, traces and metrics sent together, gzip-compressed, the volume touched 0 bytes free for about a second and recovered by itself. **The volume is held by refusing data:** over the 8-minute runs about 9 to 10 GB per hour were accepted and the rest got 429. Accepted requests took up to 19 seconds; a sender with a shorter timeout sends the batch again, which can store it twice. When another file filled the volume to zero while the reserve existed, NebuLens recovered without help.
- **What is not guaranteed.** Not tested: Kubernetes volumes, network storage, trace- or metric-heavy load, other rates and longer runs. **Size the volume for your ingest rate (section 4a) and watch the Storage page**: a volume smaller than a few hours of data cannot be held by any guard. Postgres' volume is not visible to NebuLens and is not protected by the reserve or by backpressure beyond the cap-based rule.
- **A volume that is completely full with no reserve left** (11.9.50 and earlier could end up like this) cannot be repaired by NebuLens without free space. It refuses new data, and the log gives an estimate of the space it needs (in our tests freeing 40 MB was enough). Upgrading or restarting is not enough. Enlarge the volume or remove other files from it; NebuLens then carries on without a restart. **Never delete or move the `-wal` file** (or `-shm`): the `-wal` file holds data the database needs, and removing it damaged the database in our test.

### After an upgrade: a database that is already over the cap

An existing install with no setting gets the default cap. If its database is **already larger than the cap**, the guard would delete the oldest
data. To make that gentle and visible: the first time the guard runs and finds the database over the cap it only **warns** for
`NEBULENS_GUARD_GRACE_MINUTES` (60); the banner and Storage page say how long is left and how much would be removed. Then it prunes in the
normal small batches (about 20 seconds of work per 30-second check, so a very large excess takes a while). Before the grace period ends you can raise
`NEBULENS_MAX_DB_GB` (or `diskGuard.maxDbGb`) to keep the data, or set `NEBULENS_DISK_GUARD=warn` to opt out entirely.

## Sizing, retention and storage

**Metrics are the largest table by far.** Every scrape of every node writes hundreds of rows, so a small cluster can produce tens of millions of metric rows a week. Three settings control it:

| Setting | Default | Effect |
|---|---|---|
| `collector.metricsInterval` | `60s` | How often node, kubelet and Prometheus metrics are scraped. `30s` doubles the volume. |
| `env.NEBULENS_METRICS_RETENTION_HOURS` | same as retention | Keep metrics for less time than logs and traces. On a busy cluster `24` keeps the database small. |
| `env.NEBULENS_RETENTION_HOURS` | `72` | Retention for logs and traces. |
| `collector.hostScrapers` | `[cpu, memory, disk, filesystem, load]` | Host metrics to collect. `[cpu, memory, filesystem, load]` also drops disk (the disk scraper alone writes four metrics per device on every scrape). `network` is not collected by default on Kubernetes: inside a pod it sees only the pod's own network, so it would show just the collector's traffic. Node and pod network come from the kubelet (`k8s.node.network.*`, `k8s.pod.network.*`). |
| `collector.hostUtilization` | `true` | Collects host `system.cpu.utilization`, `system.memory.utilization` and `system.filesystem.utilization` (the collector leaves them off by default). |
| `collector.kubeletMetrics` | `[k8s.pod.cpu.usage, k8s.container.cpu_limit_utilization, k8s.container.memory_limit_utilization]` | Kubelet metrics to collect on top of the collector's defaults. Names must exist in the collector version, otherwise it does not start. Limit and request utilisation only appear for containers that have limits or requests. |
| `collector.metrics.namespaces` | every namespace | Keep pod and container metrics only from the listed namespaces. Node and host metrics are always kept. Namespaces left out no longer appear on the Kubernetes page. |

**Logs: store only what you need.** Verbose Java and .NET applications can write hundreds of thousands of DEBUG and TRACE lines an hour, which fills the database and makes pages slow. Three settings keep the stored volume down:

| Setting | Default | Effect |
|---|---|---|
| `env.NEBULENS_MIN_LOG_SEVERITY` | `0` (store everything) | Lowest severity stored: `9` INFO, `13` WARN, `17` errors only. Applied after NebuLens has read the level from the log text, so it also covers container logs that arrive with no severity. |
| `env.NEBULENS_LOG_UNKNOWN_SEVERITY` | `drop` | With a minimum set: `drop` discards lines whose level cannot be determined, `keep` stores them. |
| `collector.logs.namespaces` | every namespace | Read container logs only from the listed namespaces, so system and operator namespaces never reach NebuLens. |
| `collector.logs.minSeverity` | `0` | Drops records that already carry a severity below this at the collector, before they are sent. |

Dropped records are not stored and are not reported as rejected, so exporters do not retry. `/api/redaction` shows `logs_below_min_severity_dropped_since_start`, which is how you can confirm the setting is working. Data stored before you set a minimum stays until retention removes it.

Old data is removed in small batches so a large backlog never stalls ingest, and the table has a timestamp index (built in the background on first start of an older database, so startup is never blocked).

**Storage matters.** The default database is SQLite. Do not put it on NFS or other network storage: every read and write crosses the network, so large scans are many times slower, and the SQLite WAL mode that NebuLens uses is not supported over network filesystems (risk of lock errors and corruption). Use a node-local or block volume, or Postgres on one (see [README](README.md#bare-metal-postgres-on-a-local-disk-short-retention-for-dev) for a bare-metal example). For anything beyond evaluation use local or SSD-backed storage for the volume, or move to Postgres (see High availability). If pages become slow as data grows, shorten retention first, then check the storage class.

## Editions: Community and Pro

A new install runs as Community; there is no automatic trial. The trial is a signed key that you request in **Settings → Plan**: copy the install ID, email it to sales@nebulens.dev (you choose to send it; NebuLens never sends anything on its own) and paste the key you get back. The key only unlocks Pro features for 14 days; the free Community plan is fully usable without it, and when a trial ends nothing is cut short: data already stored keeps the retention it had until it ages out, and Community then keeps up to 14 days. A Pro licence is configured with `NEBULENS_LICENSE_KEY`. Installs that were already part-way through the old automatic trial keep their remaining days, then drop to Community.

| | Community | Pro |
|---|---|---|
| Traces, logs, metrics, service map, dashboards, alerts, SLOs, synthetics | Yes | Yes |
| Footprint | Up to 15 nodes across 2 clusters | Licensed nodes, unlimited clusters |
| Dashboards | Unlimited | Unlimited |
| Alert rules | 50 | Unlimited |
| SLOs | 5 | Unlimited |
| Synthetic checks | 10 | Unlimited |
| Data retention | Up to 14 days | Configurable |
| Admin, read-only and ingest API tokens | Yes | Yes |
| SSO (OIDC) with viewer / editor / admin roles | No | Yes |
| Per-environment access control | No | Enterprise only |
| Audit log: source IP, read auditing, tamper-evident hash chain, CSV export, syslog/SIEM feed (the SIEM feed is Enterprise only) | No | Yes |
| AI assistant (with your own model: Claude, OpenAI, or a self-hosted model via any OpenAI-compatible endpoint) | 100 answers a month | Unlimited |

**The free plan in writing.** Community has no limit on data volume, retention beyond 14 days is a Pro setting, and there is no per-user or per-GB charge. It covers up to **15 Kubernetes nodes in total, across at most 2 registered clusters** (the cluster the console itself runs in is not a registered cluster, but its nodes count). Going over the node limit shows a banner; it never stops data. Registering a third cluster, or a 51st alert rule, is refused with the `403` below. AI answers use your own model key and cost you only what your model provider charges: **100 a month** on Community, counted per calendar month (UTC), failed answers not counted, the rule-based analysis always free. Pro and the 14-day trial are unlimited. These limits are enforced in the product and can change only with a release that says so in `UPGRADE.md`; the legal terms of use are published separately.

Over a limit, the API answers `403` with `"error": "tier_limit"` and says which limit was hit. Telemetry keeps flowing. The audit log is still recorded on Community, so the history is there when you upgrade.

## Production checklist

- **Token.** Set a strong `NEBULENS_TOKEN`. It protects `/v1/*` and `/api/*`. Since 11.9.59 the server refuses to start with no token, no read token, no ingest token and no SSO. For a throwaway local trial only, `NEBULENS_ALLOW_NO_AUTH=1` (Helm: `auth.allowNoAuth=true`) runs it open.
- **HTTPS.** Put a reverse proxy in front of port 4318. With Caddy, a two-line `Caddyfile` does it: `nebulens.example.com { reverse_proxy 127.0.0.1:4318 }`. Apps then send OTLP to `https://nebulens.example.com`.
- **Network policy (Kubernetes).** `--set networkPolicy.enabled=true` (needs a CNI that enforces NetworkPolicy) limits who can reach the server pod to the release's own collectors and the namespaces you list in `networkPolicy.allowedNamespaces`; add `networkPolicy.extraFrom` for other sources. If the UI is published through a LoadBalancer or NodePort Service, also set `networkPolicy.allowExternal=true`, or the UI times out (that traffic comes from outside the cluster). It is off by default.
- **Firewall.** Open only 4318 (or 443 behind the proxy), plus 4317 and 4319 if you use the host collector from other machines.
- **Sizing.** Use the formula in GETTING-STARTED.md section 4a (GB per node per day x nodes x days x 1.3). Spans measured about 1.3 KB per stored row, so about 1.3 GB per million spans (the old 0.3 to 1 GB estimate was too low); the disk guard keeps the database under its cap, but size the disk so it rarely has to. Give the process memory roughly equal to the database size for fast dashboards.
- **Backups.** SQLite: `sqlite3 /var/lib/nebulens/nebulens.db ".backup /backup/nebulens.db"` works while running. Docker: `docker exec` the same command against `/data/nebulens.db`. Kubernetes: snapshot the PVC.

## Verify

From any machine that can reach NebuLens:

```bash
python scripts/smoke.py http://<host>:4318 --token <your token>
```

It sends a test service over OTLP and checks the UI and each main API read it back. It prints PASS or FAIL per check and ends with a line like `35/35 checks passed`; it exits non-zero if anything failed. The first FAIL line tells you where to look.

Quick manual check: `curl http://<host>:4318/healthz` returns `{"status":"ok"}`, and `curl http://<host>:4318/readyz` confirms the database is reachable.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Pod stuck in `ImagePullBackOff` or `InvalidImageName` | image not on the node or registry login missing (see section 1); a numeric tag passed without `--set-string` |
| Pod `Pending` | no storage class, or none marked default; set `persistence.storageClass` |
| UI unreachable from other machines (VM) | `NEBULENS_HOST` still `127.0.0.1`, or the firewall blocks 4318 |
| `401` from the API or collector | token missing or different from `NEBULENS_TOKEN` |

## Postgres connection and query settings

| Variable | Default | Meaning |
|---|---|---|
| `NEBULENS_PG_POOL` | `20` | Database connections per replica (readiness uses one more). Keep replicas x this below the server's `max_connections`. |
| `NEBULENS_BACKGROUND_QUERY_TIMEOUT` | `300` | Seconds a background read (backfill, alert check) may run; `0` = no limit. |
| `NEBULENS_CACHE_STALE` | `120` | Seconds an expired summary may still be shown while it is recalculated. |
| `NEBULENS_EDGE_WORK_MEM_MB` | `64` | Working memory for the service map's parent/child join alone (`SET LOCAL work_mem`). Raise it if that join spills to disk: `EXPLAIN (ANALYZE, BUFFERS)` shows `temp written=` on the hash node. `0` leaves the server's own `work_mem` in place. |
| `NEBULENS_EDGE_TIMEOUT` | `60` | Seconds one slice of the map's background count may run before it is retried smaller. |
| `NEBULENS_EDGE_PARENT_MINUTES` | `60` | How far back a call's parent span may have started. A child whose parent began earlier than this is not drawn on the map. |

**When the map says it is incomplete.** The Service map page says so above the graph while the background count
is behind, and `GET /api/map/status?minutes=N` gives the same figures. If a minute's spans cannot be joined even
at the smallest slice, the map **leaves that minute out permanently** and logs `the map leaves it out`; it is
subtracted from the coverage, so the page keeps saying the window is incomplete rather than quietly under-counting.
Those minutes do not come back on their own — the usual cause is a database that cannot serve the join at all, so
fix the cause (memory, storage, disk space) and the following minutes recover.
