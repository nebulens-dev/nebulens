> **v11.9.x** patches. No local build needed: pull the signed image and set the tag.
> `helm upgrade nebulens ./helm/nebulens -n observability --reset-then-reuse-values --set image.repository=ghcr.io/nebulens-dev/nebulens --set-string image.tag=11.9.68`
> Read the **Behaviour changes** under 11.9.68, 11.9.67, 11.9.66, 11.9.65, 11.9.64, 11.9.63, 11.9.62, 11.9.61, 11.9.60, 11.9.59, 11.9.58, 11.9.57, 11.9.56, 11.9.55, 11.9.54, 11.9.53, 11.9.52, 11.9.51, 11.9.50, 11.9.49, 11.9.48, 11.9.47, 11.9.46, 11.9.45, 11.9.44, 11.9.43, 11.9.42, 11.9.41, 11.9.40, 11.9.39, 11.9.38, 11.9.37, 11.9.36, 11.9.35, 11.9.34, 11.9.33, 11.9.32, 11.9.31, 11.9.30, 11.9.29, 11.9.28, 11.9.27, 11.9.26, 11.9.25, 11.9.24, 11.9.23, 11.9.22, 11.9.21, 11.9.20, 11.9.19, 11.9.18, 11.9.17, 11.9.16, 11.9.15, 11.9.14, 11.9.13, 11.9.12, 11.9.11, 11.9.9 and 11.9.2 before upgrading from an older patch.
>
> **v11.9.68** — chart `0.4.78`. The image no longer contains the application's Python source.
> - **Behaviour change, image:** `server.py` and `integrations.py` are compiled to native modules in a build stage and only the compiled files are copied into the image (the Python interpreter and the libraries stay).
>   The container starts with `python -u run.py` (a three-line launcher) instead of `python server.py`. **If you override the container command** (a Compose `command:`, a Kubernetes `command:`/`args:`),
>   change `server.py` to `run.py`; the chart, the quickstart and the VM Compose file already do. Mounting your own `server.py` over the image no longer has an effect. Nothing else changes: same data, same
>   settings, same API. A volume written by 11.9.67 opens as is, and rolling back to 11.9.67 on the same volume works (both checked).
> - **What this is, and is not:** it removes the readable source. It is not encryption. Text constants such as SQL statements, messages and setting names remain visible to anyone who runs `strings` on the image,
>   and a determined person can still reverse-engineer native code. The web console's JavaScript and CSS are served to the browser as before. Images of earlier versions (`11.9.67` and older) still contain readable source and stay
>   public until they are deleted from the registry.
> - **Checked on the compiled build:** the full test suite (1020 tests on SQLite, 1000 on Postgres, run inside a container that has no `server.py`), the 35-check smoke test, the live Dex sign-in tests, TLS and mutual TLS,
>   hosted-mode tenant isolation, the Helm chart on Kubernetes with its read-only, non-root, no-capabilities settings, and a pod restart. Start-up time and ingest speed match 11.9.67; memory use was lower (54 MiB against 87 MiB at idle after the same load).
>   The tests that need a second, independent copy of the server module (hosted billing and hosted isolation fixtures) cannot run against one compiled module; hosted mode was checked end to end instead.
> - The release pipeline now builds the image locally, fails the release if any layer holds `server.py`, `integrations.py`, compiler output or readable application source (`scripts/check-image-no-source.sh`), and only then pushes it.
>
> **v11.9.67** — chart `0.4.77`. Found by upgrading the live GKE test cluster to 11.9.66 with `--reuse-values`.
> - Chart only (the image is the same code as 11.9.66): `helm upgrade --reuse-values` from a release older than 0.4.76 failed to render ("nil pointer evaluating ... priorityClass") and,
>   with `priorityClass.create=true`, created the class with value `0`, which changes nothing. The chart now treats missing `priorityClass` values as unset and defaults the value to `100000`.
>   If you installed 0.4.76 and set `priorityClass.create=true`, the class exists with value `0`. Kubernetes does not allow changing a PriorityClass value, so the upgrade stops with
>   "value: Forbidden: may not be changed in an update": run `kubectl delete priorityclass <release name>`, then upgrade again, then restart the server pod (a pod takes its priority when it is created). `--reset-then-reuse-values` (the documented upgrade command) was not affected by the render error.
>
> **v11.9.66** — chart `0.4.76`. The three Medium findings of the Pro GKE QA run (11.9.65, 47-service Train Ticket app).
> - **Behaviour change, Helm, duplicate logs:** the chart's `Instrumentation` now sets `OTEL_LOGS_EXPORTER=none` while the collectors read container log files (`collector.logs.enabled`, the default),
>   because an injected app that also sent its logs over OTLP stored every line twice and doubled log counts and log alerts. It applies to pods injected after the upgrade (restart the workload).
>   Trade-off: file logs carry no trace id, so "logs of this trace" has less to show. To keep OTLP logs, set `autoInstrumentation.logsExporter=otlp` and turn the file reader off
>   (`collector.logs.enabled=false`) or leave your namespaces out of `collector.logs.namespaces`. With the file reader or the bundled collector off, the exporter stays `otlp`.
> - **New option `networkPolicy.allowExternal`** (default `false`). With `networkPolicy.enabled=true` a **LoadBalancer or NodePort** UI timed out without a word, because that traffic comes from outside the cluster
>   and no rule listed it. `true` adds `ipBlock 0.0.0.0/0` to the **server** policy only; the collector policy (`networkPolicy.collector`) stays restricted to the pods and namespaces you list.
>   `helm install` and `helm upgrade` now print a warning when the policy is on and the UI is published through a LoadBalancer, NodePort or Ingress without it.
> - **New options `priorityClassName` and `priorityClass.create`** (both off). On a cluster whose nodes are fully requested, a rescheduled `nebulens-0` (node drain, upgrade) stayed Pending about 4 minutes
>   until CPU was freed, because it ranked equal to every other pod. Name an existing class, or let the chart create one (cluster-scoped, so it needs the right to create a PriorityClass; value `100000`, `priorityClass.value`).
>   Off by default so an install without that permission still works.
> - Not changed: the other QA notes (burn-rate `expr` fallback to 99.9, private URL accepted when a synthetic check is created, OIDC code replay answered with 502, audit IP sometimes a node address)
>   stay open as Low items.
>
> **v11.9.65** — chart `0.4.75`. The open items from the GKE, QA and security reviews that could be fixed without a design change.
> - **Behaviour change, health score:** a service whose p95 latency is **5 s or more** loses up to 20 points and says so ("p95 latency 17.0 s"), even if it has not changed since the
>   prior window. Before, only a rise against the prior window counted, so a steadily slow service showed "100 healthy". Services above 5 s will now show as degraded.
> - **Stored AI key:** it is now encrypted under a key derived with HKDF (`enc2:`). Keys saved by 11.9.59 to 11.9.64 (`enc1:`) are read as before and re-encrypted at start-up; one that cannot be
>   read (the session secret changed) is left untouched, never blanked. Downgrading to an earlier release after this upgrade means entering the AI key again.
> - **Chart, new option `networkPolicy.collector`** (default `false`): with `networkPolicy.enabled=true` it also limits who may send OTLP (`4317`, `4319`) to the bundled collectors, using the
>   same `allowedNamespaces` and `extraFrom` lists. Before, the policy covered only the server pod. It needs a network plugin that enforces NetworkPolicy; list the namespaces of your apps first.
> - Dashboards: a panel grouped by an attribute (CPU by pod) draws the 10 series with the highest peak instead of hundreds.
> - **Not changed, on purpose:** the service map still shows one node per database *system* (`mysql`), not per server, because the map is built from `db.system` so that calls to different servers of
>   one kind stay readable; use `peer.service` on the client span to get separate nodes. Webhook and synthetic-check URLs are still stored in plain text (the API hides them from viewers).
>
> **v11.9.64** — chart `0.4.74`. Found by signing in through a real identity provider (Dex) with admin, editor, viewer and unmapped users.
> - **Behaviour change, audit log (Pro):** a signed-in user's **refused write** is now recorded (status 403, with the reason: needs the editor or admin role, environment-restricted
>   user, or cross-site write). Before, only allowed writes and sign-ins appeared, so someone repeatedly trying an action their role forbids left no trace. Refused reads are still
>   not logged (turn on `NEBULENS_AUDIT_READS=1` for reads).
> - Checked live against Dex: sign-in maps groups to admin, editor and viewer (the highest wins), a user with no mapped group is refused and audited, viewers see webhook URLs hidden,
>   a tampered session cookie, a replayed code, a forged state and a wrong mail domain are all refused, and sign-out ends the session. The check is `tests/test_sso_dex_live.py`
>   (runs only when `NEBULENS_TEST_DEX` points at a Dex).
>
> **v11.9.63** — chart `0.4.73`. Fixes from the GKE end-to-end run (Pro, 47-service Train Ticket) and the security and QA reviews.
> - **Behaviour change, Helm:** the `nebulens` Service now selects only the server pod (`app.kubernetes.io/component: server`). Before, it also matched the collector pods, so
>   `kubectl port-forward svc/nebulens` or an Ingress could land on a collector. If you pointed anything at the old selector by hand, point it at the server label.
> - **Behaviour change, alerts:** the "synthetic check failing" signal counts failing **checks** (not failed runs) inside the window and the alert text names them. A rule such as `> 2`
>   that only worked because one check failing every minute added up to 3 runs now needs three failing checks.
> - The "Get Pro" pop-up's key box no longer says "saved" for any text: a `NBT1.` trial key is activated, an install ID is explained, and a paid key points to the server setting.
> - Metrics page: filtering for a name that matches nothing shows a message. Java and .NET integration pages explain the duplicate-log case (container log files plus OTLP logs store each line twice; pick one).
> - Repo: Dependabot keeps the GitHub Actions pinned versions current.
> - **To know:** on a cluster the OTLP port `4319` of the chart collector takes data from any pod without a token, and the chart's `networkPolicy` covers the server pod only, not the
>   collector. If other tenants share the cluster, restrict `4319` with your own NetworkPolicy (needs a CNI that enforces it, e.g. GKE Dataplane V2). A chart option for this is planned.
>
> **v11.9.62** — chart `0.4.72`. Fixes from the 11.9.60 security review (no Critical or High findings).
> - **Behaviour change, `deploy/vm`:** the collector's OTLP receivers (`4317`, `4319`) have no authentication, so they are now published on `127.0.0.1` only. Apps on other hosts
>   should send to `:4318` with the ingest token; to keep the old behaviour set `NEBULENS_OTLP_BIND=0.0.0.0` in `.env` and firewall the two ports. Set `NEBULENS_INGEST_TOKEN` as well and
>   the collector sends with that token instead of the admin token.
> - **Email redaction** (`NEBULENS_REDACT=email`): the pattern could be made to run for minutes by one long log line of digits and dashes; it is now bounded.
> - **Removing an environment** no longer deletes its access rules (an empty rule table means every group sees every environment).
> - **Behind a proxy** (`NEBULENS_TRUST_PROXY=1`) the client address is the last `X-Forwarded-For` entry (the one your proxy added), not the first (written by the caller).
> - Smaller: very deeply nested PromQL returns an error instead of a 500; an identity token with `email_verified: "false"` is refused; audit request ids are capped at 128 characters;
>   start-up notes when SSO is the only credential (ingest is then open), when `NEBULENS_SESSION_SECRET` is shorter than 32 characters, and when the saved AI key stays unencrypted;
>   the server pod and the cluster collector get tighter Kubernetes settings (`automountServiceAccountToken: false`, a container security context).
> - **To know:** the AI key is encrypted with a key derived from the session secret, and that secret is stored beside the database, so a volume snapshot holds both; the encryption protects a copy of the database file alone.
>
> **v11.9.61** — chart `0.4.71`. Same product, safer build.
> - **Build and release:** the image now installs its Python packages from a lock file that pins every file by hash (`pip install --require-hashes`), so a changed or
>   substituted package is refused. The release workflow is split in two: the tests run in a job that can only read, and a second job builds and signs exactly the source commit
>   those tests ran on. Nothing in the running product changes; there is nothing to do when upgrading.
>
> **v11.9.60** — chart `0.4.70`. Small fixes.
> - **Behaviour change, Kubernetes host network:** the chart's default `collector.hostScrapers` no longer includes `network`. Inside a pod that scraper reads the pod's own
>   network namespace, so `system.network.*` showed only the collector pod's traffic, not the node's. Node and pod traffic keep coming from the kubelet (`k8s.node.network.*`,
>   `k8s.pod.network.*`). Installs that set `collector.hostScrapers` themselves are unchanged; `deploy/vm` (a real host) still collects network.
> - **Cluster names:** a cluster can no longer be given the name of an environment that was removed from the list but still holds data (it would have merged with that data).
> - **Removing an environment's data** no longer deletes other environments' service-map history for a database or queue they share with it.
> - **Metrics tab** of a service, with a cluster chosen and no metrics in it, now says so instead of showing an empty page.
> - **Demo:** the demo image runs as an unprivileged user and copies only its own files; the demo pods get no service-account token.
>
> **v11.9.59** — chart `0.4.69`. A server with no authentication at all no longer starts.
> - **Behaviour change, no token:** a self-hosted server with no `NEBULENS_TOKEN`, no `NEBULENS_READ_TOKEN`, no `NEBULENS_INGEST_TOKEN` and no SSO
>   exits at start-up with a message instead of running with every caller as admin. **Before upgrading, check that your install has a token.** The Helm chart
>   already refused to install without one, so chart installs are unaffected unless `auth.allowNoAuth=true` (the chart now passes the opt-out for you).
>   A plain `docker run` without a token now stops: add `-e NEBULENS_TOKEN=$(openssl rand -hex 24)`, or, for a throwaway local trial only,
>   `-e NEBULENS_ALLOW_NO_AUTH=1` (anyone who can reach the port is then an admin, and a warning says so).
> - **Demo:** `demo/docker-compose.yaml` now needs `NEBULENS_TOKEN` (the demo apps send it) and publishes the port on `127.0.0.1` only.
> - **Content-Security-Policy:** the console pages and static files now send one (scripts only from NebuLens itself, no framing). The two inline scripts of
>   `index.html` moved to `/static/theme.js` and `/static/start.js`. Every page was loaded in a real browser with the policy on: no violations, same content, and an
>   injected inline script is refused. If you serve the console behind a proxy that adds its own policy, the stricter of the two wins. `NEBULENS_CSP=off` removes ours.
> - **AI key encrypted at rest:** the key saved in Settings > AI is stored encrypted (AES-GCM) when the session secret survives a restart (`NEBULENS_SESSION_SECRET`, or SQLite's
>   secret file). An existing plain key is encrypted at start-up. If the session secret is ever lost, the key cannot be read and has to be entered again. With Postgres and no
>   `NEBULENS_SESSION_SECRET` nothing changes: the key is stored as before.
>
> **v11.9.58** — chart `0.4.68`. The bundled collector moves from 0.111.0 to 0.167.0.
> - **Behaviour change, collector image:** `collector.image` now defaults to `otel/opentelemetry-collector-contrib:0.167.0`. If you mirror images
>   (air-gapped sites), mirror this one; `scripts/airgap-bundle.sh` already does. A pinned `collector.image` keeps working, and the chart works on both versions.
> - **Behaviour change, `collector.kubeletMetrics`:** the new collector no longer knows `container.cpu.utilization`, `k8s.node.cpu.utilization` and
>   `k8s.pod.cpu.utilization` and will not start if they are listed. Remove them. Their replacements (`container.cpu.usage`, `k8s.node.cpu.usage`,
>   `k8s.pod.cpu.usage`) report the same CPU cores. NebuLens stores `k8s.node.cpu.usage` and `container.cpu.usage` under the old names, so
>   existing dashboards, alert rules and history keep working with no change.
> - **Filesystem metrics** (`system.filesystem.*`) are collected as before; the chart now lists the real filesystem types, because the new collector
>   reports nothing from inside a pod otherwise.
> - Tested on a kind cluster: metrics, logs and traces, upgrade from 0.111.0 and rollback, remote mode, namespace filters, custom scrapers, and the VM
>   (`deploy/vm`) configs. Start-up logs now show deprecation warnings for component aliases; they are harmless.
> - **New, off by default:** `networkPolicy.enabled=true` limits ingress to the server pod (see ON-PREM.md).
> - **Fixed:** searching a trace list for a hex-looking word (`cafe`, `face`) found nothing when some other trace id started with the same letters.
> - **Fixed:** the 429 message now says why data is being refused (the volume or the database limit) instead of always saying the disk is full.
> - **Masked now:** `--dbPass`, `--adminPwd` and similar database and admin password flags (`--bypass` and `--compass` are left alone).
>
> **v11.9.57** — chart `0.4.67`. Follow-ups from the 11.9.56 security review. No behaviour changes.
> - **Masked now:** URL passwords that contain `@`, `/` or `#` (`postgres://user:p@ss/word@host`), `mysqlsh -pPASSWORD` and the other MySQL client tools,
>   and `cookie="name=value"` in logfmt lines. `mysql -p NAME` (with a space) is a database name and is left alone.
> - With only `NEBULENS_INGEST_TOKEN` set, the startup message now says the API is refused until `NEBULENS_TOKEN` is set (it used to say the API was open).
> - A damaged retention-hold value in the database is ignored with a log line instead of stopping startup, and can never extend retention.
>
> **v11.9.56** — chart `0.4.66`. Retention after Pro, more secrets masked, and a closed API when only an ingest token is set.
> - **Behaviour change, retention:** when a trial or licence ends, or the trial key is removed, data already stored keeps the retention
>   it had under Pro until it ages out. Before, retention fell to 14 days at once (or at the next restart) and older data was deleted.
>   New data then follows Community's 14 days. Settings shows the date the longer retention ends. A lower `NEBULENS_RETENTION_HOURS` still wins.
> - **Behaviour change, ingest token:** with only `NEBULENS_INGEST_TOKEN` set (no admin token, no read token, no SSO) the API used to be open
>   to anyone. It now refuses every API request. Set `NEBULENS_TOKEN` to use the UI and API.
> - **Masked now:** passwords inside URLs (`postgres://user:PASSWORD@host`), `Cookie` and `Set-Cookie` values, and `mysql -pPASSWORD`.
> - **Settings:** a **Remove trial key** button, and a note when `NEBULENS_RETENTION_HOURS` asks for more than Community keeps.
> - **Host CPU grouped by core** now shows each core's busy share.
> - **`scripts/gke.sh`** keeps the UI private (port-forward) unless you set `PUBLIC_LB=1`, which uses plain HTTP.
> - **Docs:** the image signature check names the exact release workflow instead of any workflow in the repository.
>
> **v11.9.55** — chart `0.4.65`. Host CPU and memory, and two alert templates, were wrong.
> - **Fixed:** host CPU charts and the **CPU utilisation above 85%** alert averaged all CPU states together, so CPU read a
>   constant figure (12.5% on Linux) and the alert could not fire. It is now the busy share of all cores (idle and I/O wait excluded).
> - **Fixed:** host memory charts and alerts now read the `used` state only, not a mix of used, free and cached.
> - **Behaviour change, alerts:** **Node CPU saturated** compared CPU cores with 0.9, so it fired at 0.9 of one core. It now uses the
>   host's busy share above 90%. Rules still as shipped are moved automatically; edited rules are not changed. It needs host
>   utilisation metrics (`collector.hostUtilization`, on by default).
> - **Behaviour change:** CPU and memory alerts may start or stop firing after the upgrade, because the values are now correct.
> - **Dashboards:** the chart of `k8s.node.cpu.utilization` is now titled **Node CPU (cores)**, which is what it shows.
> - History already stored is read correctly; nothing needs to be re-collected.
>
> **v11.9.54** — chart `0.4.64`. Multi-cluster and restricted-access fixes.
> - **Restricted users (Pro):** service pages showed an error for anyone limited to some environments. They now open and show only
>   those environments. Insights stay unavailable to restricted users.
> - **Service pages** have the cluster list too. Your choice is remembered in the browser; a link that names a service or trace still
>   shows it.
> - **Behaviour change, alerts:** once you have added a cluster, a firing alert also says where: `[errors in: …]` for error-rate
>   rules, `[service runs in: …]` for others, and a `clusters` field in the webhook body. Rules still judge a service across all clusters.
> - **Adding a cluster** is also refused when an environment of that name already holds traces or logs.
> - **Sizing for more than one cluster:** in our test, two clusters running 61 demo services each overloaded a single server pod
>   (collectors got HTTP 503 and retried). PostgreSQL with `replicaCount=3` stopped it. Watch your collector logs after adding a cluster.
> - **Known limit:** in Kubernetes, the host network chart measures the collector's own traffic, not the node's.
> - Also fixed: an error when clicking the time-range button twice.
>
> **v11.9.53** — chart `0.4.63`. Cluster filter on Services and Traces.
> - **Services and Traces** have a cluster list once you have added a cluster under **Clusters** and there is something to tell it
>   apart from. Choose an added cluster, or **This console's cluster** for everything else.
> - **Only a cluster's own token separates it.** Data another cluster sends with the console's token counts as this console's cluster.
> - **Not filtered yet:** the service detail page combines all clusters (its Traces and Logs links keep your choice), and alert
>   messages do not name the cluster.
> - **Behaviour change:** adding a cluster is refused (HTTP 409) if its name is already used by this console's own data, for example
>   `prod` when your apps set `deployment.environment=prod`. Before, the two were silently merged.
>
> **v11.9.52** — chart `0.4.62`. One fix in Settings, and the chart notes.
> - **Settings:** the install ID (needed to ask for a Pro trial key) and the node count showed as not available after
> saving the API token, until the page was reloaded. They now appear straight away.
> - **Helm:** the access command printed after install now port-forwards to the server pod; the Service command could pick the collector and fail.
>
> **v11.9.51** — chart `0.4.61`. Disk guard fix, environment delete, more command-line masking.
> - **Disk guard (SQLite):** in 11.9.50 and earlier, heavy ingest could fill a small volume completely, after which NebuLens refused
>   all new data until space was added. The write-ahead log is now kept much smaller (in our tests on 1 GiB it reached at most 170 MB, against
>   over 200 MB before) and large requests are refused sooner when room is short. **The volume is held by refusing data (HTTP 429)**, and near a full volume storing a request can take several seconds. What
>   was tested, and what was not, is in [Staying alive on a small volume](ON-PREM.md#staying-alive-on-a-small-volume).
> - **If your volume is already completely full,** upgrading or restarting is not enough: enlarge the volume or remove other files
>   from it. NebuLens then carries on by itself; its log gives an estimate of the space it needs. **Never delete the `-wal` file.**
> - **Environment "delete data":** data that was still waiting to be written no longer brings the environment's services back, and its
>   operation statistics are deleted too. Entries that already came back are not removed by upgrading.
> - **Command-line secrets:** more option names are masked (for example `--secret-key`, `--passphrase`, `--requirepass`,
>   `SECRET_KEY=`, `AWS_SECRET_ACCESS_KEY=`), also values that start with `-` or contain `,`, `;` or `}`. Data already stored is not
>   rewritten.
> - **Java processes** started with `-cp` or `--module-path` before `-jar` now show the jar name. For process monitoring on a VM,
>   update `deploy/vm/otel-collector.processes.yaml` and restart the collector.
>
> **v11.9.50** — chart `0.4.60`. Redaction now covers resource attributes.
> - **Resource attributes are redacted at ingest** (logs, traces and metrics), with the same rules as other attributes, including your
>   `NEBULENS_REDACT_CUSTOM` patterns. The names and ids that services, hosts and pods are grouped by are stored as sent. If you group
>   by another resource attribute that a rule matches, it now shows as `<name:redacted>`. **Data already stored is not rewritten.**
>   See [Redacting sensitive data](ON-PREM.md#redacting-sensitive-data-before-it-is-stored), including what is not caught.
> - Values inside lists and maps, and structured (non-text) log bodies, are now scanned too.
> - Disk guard (SQLite): near the refusal threshold, free space is now read for every ingest request and again just before
>   storing. Before, a reading up to half a second old could let data in after the volume had passed the threshold.
> - Restart detection: a jar name is no longer taken from a Java program's own arguments (take the new
>   `deploy/vm/otel-collector.processes.yaml`), and Ask NebuLens answers about restarts are no longer cached.
> - Hosted mode (not offered): names, environments and counters held in memory are now kept per project.
> - **Known issue, also in earlier versions:** the disk guard does not always keep a volume from filling. In a test, logs arriving at roughly 20 GB per hour filled a 1 GiB volume completely, and NebuLens then refused all new data and did not recover on its own, even after the load stopped.
>
> **v11.9.49** — chart `0.4.59`. Restarts show in Insights without an alert.
> - Insights and Ask NebuLens now list restarts: Kubernetes containers (growth of `k8s.container.restarts`), and, where the data allows,
>   processes on VMs and servers. One or two are a warning, three or more critical. **No notification is sent, and nothing is
>   reported while an application stays down;** a finding appears once it is running again.
> - Restart detection is partial. It can list deployments, deliberate restarts and scheduled jobs that run longer than two minutes.
> - **On a VM or bare metal nothing is detected until you give NebuLens something to compare:** turn on the new process monitoring
>   (`deploy/vm/docker-compose.processes.yml`, off by default) or have the application send `host.name`. See
>   [Restart detection](ON-PREM.md#restart-detection), including what is not detected. Take the new files in `deploy/vm/`; the collector
>   image is unchanged (0.111.0).
> - A collector installed directly on a server needs the contrib build, `NEBULENS_PROCESS_NAMES` and `NEBULENS_HOST_NAME` set,
>   `otel-collector.processes.yaml` without its `root_path: /hostfs` line, and a definition of `memory_limiter`, `batch` and your
>   exporter for its pipeline. Steps: [ON-PREM.md](ON-PREM.md#a-collector-installed-directly-on-the-server).
> - Ask NebuLens no longer tells installs without Kubernetes to enable Kubernetes metrics.
> - Findings, for pods and processes, start with data received after the upgrade; restarts from before it are not listed. A new
>   table `proc_seen` is created automatically.
> - **Hosted mode with Postgres no longer starts** (and the chart refuses `mode=hosted` with `postgres.enabled=true`): every
>   organization's data would go into the same tables, so tenants would not be isolated. Self-hosted installs are not affected.
> - Storage page: projections read "1 minute" / "2 days", short ones are no longer shown as 0 days, and a viewer opening it is told it
>   is admin only. The upgrade dialog states the monthly per-node price and "USD, taxes extra".
>
> **v11.9.48** — chart `0.4.58`. Disk guard and Storage page. **Behaviour change: retention is now time- AND size-based.**
> - A new **disk guard** keeps the database under a size cap (`NEBULENS_MAX_DB_GB`, GiB, units such as `8GB` accepted) by deleting the **oldest** data first (healthy spans
>   and logs before errors, the newest 60 minutes last), in small batches, down to 90% of the cap. **New behaviour: if the volume is nearly full (under ~16 MB free) or the database is far over its cap and still growing, the OTLP endpoints answer HTTP 429 with `Retry-After` until the guard has made room (collectors retry), and SQLite keeps a reserve file `<database>.reserve` (2% of the volume, 32 to 256 MB) next to the database.** `NEBULENS_GUARD_BACKPRESSURE=off` / `NEBULENS_GUARD_RESERVE_MB=0` switch these off. It also prunes SQLite
>   when the data volume has less than `NEBULENS_MIN_FREE_PERCENT` (10) free.
> - **On an existing install with no setting the default cap applies: 80% of `persistence.size` with the Helm chart and SQLite persistence,
>   otherwise 20 GB. If your database is already larger than that, the oldest data WILL be deleted.** The first time the guard runs over the cap
>   it only warns for 60 minutes (`NEBULENS_GUARD_GRACE_MINUTES`; banner and Storage page show the countdown and the amount), then prunes gently.
>   Before upgrading, check the size of your database. To keep your data, set `diskGuard.maxDbGb` (or `NEBULENS_MAX_DB_GB`) above it; `0` = no cap.
>   **Opt out:** `diskGuard.mode=warn` (`NEBULENS_DISK_GUARD=warn`) measures and warns but never deletes; `off` disables the guard.
> - SQLite: new files use `auto_vacuum=INCREMENTAL`, and an **existing file of 1 GiB or less is rebuilt once at the first start** (`VACUUM`; a
>   short start-up delay; needs about 2.5x the file size free, otherwise it is skipped and logged). Larger files are not touched unless you set
>   `NEBULENS_SQLITE_COMPACT=force`; they stay under the cap by live bytes but do not shrink. `off` never rebuilds. Time retention now also returns freed pages.
> - **What gets pruned after the grace period:** only the data above 90% of the cap, oldest first: healthy spans and logs first, then error data, and the newest 60 minutes last. If your database was far over the cap (over 115% and still growing), the OTLP endpoints can answer HTTP 429 (collectors retry) until the guard has caught up, which takes minutes; nothing is refused while the volume has room and the database is shrinking. The disk guard never refuses data in `warn` mode.
> - A `NEBULENS_MAX_DB_GB` that is not a size (typo) is shown as an error on the Storage page; with SQLite persistence the cap falls back to 80% of `persistence.size`, otherwise to 20 GB.
> - PostgreSQL: freed space is reused and often (not always) returned by the VACUUM that follows; the guard budgets the estimated live size and runs a plain `VACUUM (ANALYZE)` after pruning.
> - Chart: an `env.NEBULENS_MAX_DB_GB` (or `_MIN_FREE_PERCENT`, `_DISK_GUARD`) you set yourself now overrides the chart's value and is rendered once (the 11.9.48 release candidates rendered it twice and `helm upgrade` failed). The Storage page names the cap source: env / chart / persistence / default.
> - New: **Storage** page (Configure, admin) and `GET /api/storage`; `storage` summary in `/api/stats`; banner from 80%; built-in metrics
>   `nebulens.storage.used_percent` and `nebulens.storage.pruned_bytes`; alert templates *Storage above 80% of its limit* and *Disk guard is deleting data*.
>   New tables `guard_samples` and `guard_log` (created automatically). New chart values `diskGuard.maxDbGb`, `diskGuard.minFreePercent`, `diskGuard.mode`.
> - New docs: disk-sizing step in GETTING-STARTED.md 4a and ON-PREM.md "Disk guard and the Storage page" (disk = GB per node per day x nodes x days x 1.3;
>   only a trace-heavy profile, about 40 GB per node per day, has been measured).
>
> - **Before upgrading, make sure the data volume is not already full.** A 11.9.47 or older install whose volume is at 100% has no reserve file, and the new pod cannot start (`database or disk is full` while creating its tables). Free some space or expand the volume first (for example `kubectl patch pvc ...` to a larger size, if your storage class allows it), then upgrade.
>
> **Previous (signed Pro trial keys)** — rebuild the image. **Behaviour change: there is no automatic 14-day Pro trial any more.**
> - A **new install starts on Community** (15 nodes across 2 clusters, 14-day retention, 50 alerts, 5 SLOs, 10 synthetic checks,
>   100 AI answers a month): no countdown, no banner, nothing locked. Wiping the database used to start a fresh 14 days; it no longer does.
> - The trial is now a **signed trial key** (`NBT1....`, 14 days by default, 30 at most) that NebuLens emails on request. Each install has a
>   random **install ID** (kept in the `meta` table, shown in Settings → Plan with a Copy button). Settings → Plan → *Request a 14-day Pro
>   trial key* opens an email to sales@nebulens.dev with that ID; you send it yourself, NebuLens never sends anything. Paste the key
>   returned into the same panel. It is checked offline, only for that install ID, and is never accepted as a paid licence (and a paid licence is never accepted as a trial).
> - A banner appears 3 days before a trial key ends; at the end the install drops to Community with all data kept (nothing is deleted).
> - **Installs part-way through the old automatic trial** (a `trial_start` row exists) keep their remaining days, then drop to Community.
> - API: `GET/POST/DELETE /api/settings/trial` (admin); `/api/license` now returns `install_id` and `trial_ends`; `/api/mode` returns `trial: null` on a new install.
> - Operators: `scripts/trial_keys.py` (keygen / sign / verify). The trial public keys are a list (`_TRIAL_PUBKEYS`) so a leaked signing key can be replaced.
>
> **v11.9.47** — chart `0.4.57`. Signed Pro trial keys, new free-plan limits. **Behaviour change: there is no automatic 14-day Pro trial any more.**
> - A **new install starts on Community** (15 nodes across 2 clusters, 14-day retention, 50 alerts, 5 SLOs, 10 synthetic checks,
>   100 AI answers a month): no countdown, no banner, nothing locked. Wiping the database used to start a fresh 14 days; it no longer does.
> - The trial is now a **signed trial key** (`NBT1....`, 14 days by default, 30 at most) that NebuLens emails on request. Each install has a
>   random **install ID** (kept in the `meta` table, shown in Settings → Plan with a Copy button). Settings → Plan → *Request a 14-day Pro
>   trial key* opens an email to sales@nebulens.dev with that ID; you send it yourself, NebuLens never sends anything. Paste the key
>   returned into the same panel. It is checked offline, only for that install ID, and is never accepted as a paid licence (and a paid licence is never accepted as a trial).
> - A banner appears 3 days before a trial key ends; at the end the install drops to Community with all data kept (nothing is deleted).
> - **Installs part-way through the old automatic trial** (a `trial_start` row exists) keep their remaining days, then drop to Community.
> - API: `GET/POST/DELETE /api/settings/trial` (admin); `/api/license` now returns `install_id` and `trial_ends`; `/api/mode` returns `trial: null` on a new install.
> - Operators: `scripts/trial_keys.py` (keygen / sign / verify). The trial public keys are a list (`_TRIAL_PUBKEYS`) so a leaked signing key can be replaced.
>
> - **Free plan limits changed:** 15 nodes across 2 registered clusters, unlimited dashboards, 50 alerts, 5 SLOs, 10 synthetic checks, 14-day retention and **100 AI answers per calendar month** (UTC) instead of 30 in total; Pro and trial keys stay unlimited. An install that had used up its 30 lifetime answers gets 100 again at the start of the next month's counting, i.e. straight away. Failed answers are not counted. The node limit is a soft banner: ingest never stops.
> - To remove an applied trial key early: `DELETE /api/settings/trial` with the admin token (there is no button yet); the install returns to Community and keeps all its data.

> **v11.9.46** — chart `0.4.56`.
>
> - **Behaviour change:** the free Community plan now has **30 AI answers in total**, not 30 per day. Answers already used count towards the 30 (the per-day counts of the last 40 days are added up), so an install that has used 30 or more answers over the last weeks gets the "used all 30 free AI answers" message straight after the upgrade; the rule-based analysis keeps working and Pro (and the 14-day trial) stays unlimited and uncounted. Failed answers are still not counted. `NEBULENS_COMMUNITY_AI_ANSWERS` sets the number (the old name `NEBULENS_COMMUNITY_AI_DAILY` is still read; `0` makes AI answers Pro-only). The usage endpoint's `quota` no longer has a `resets` field, and the `nebulens.assistant.quota.*` metrics are totals instead of daily figures. No new tables.

> **v11.9.45** — chart `0.4.55`.
>
> - Fixed: the Service map for windows of 1-3 minutes still came back empty on a heavily loaded install, because the edge rollup there trails live traffic by 6-10 minutes, longer than the fixed 4 minute fallback. The server now measures how far behind the rollup really is and widens a short window to just past that (up to 30 minutes); `/api/map/status` reports the window actually shown in `effective_minutes`. No behaviour change on a quiet install, no new tables.

> **v11.9.44** — chart `0.4.54`. Fixes from the 11.9.43 QA and security review.
>
> - **Behaviour change (chart, security):** with `auth.token` set and neither `auth.ingestToken` nor `auth.existingSecret`, the chart now makes an **ingest-only token** itself (stored in the `<release>-auth` Secret under `ingestToken`) and the bundled collectors use it, so no DaemonSet holds the admin token any more. The server accepts it on `/v1/*` through `NEBULENS_INGEST_TOKEN`; the admin token keeps working there, so existing senders are unaffected. The token is kept across `helm upgrade` (the chart reads the Secret back); the first upgrade restarts the server and the collectors once. Tools that render the chart without cluster access (`helm template`, some GitOps setups) cannot read the Secret and would make a new value each render: set `auth.ingestToken` yourself there. `auth.existingSecret` installs are unchanged (the collector uses `existingSecretIngestKey` when that Secret has it). `--set auth.generateIngestToken=false` keeps the old behaviour (collectors use `auth.token`).
> - **Behaviour change (security):** alert **webhooks** now follow the same outbound rule as synthetic checks: loopback, private, in-cluster addresses and internal names (`http://nebulens:4318`, `.svc`, `.cluster.local`, `.local`, `.internal`) are refused, and the cloud metadata service always is. A rule that already points at an internal URL stops sending (`webhook blocked: ...` in the server log); saving such a webhook is rejected. `NEBULENS_ALLOW_PRIVATE_TARGETS=1` allows internal targets again (a Slack or Teams webhook on the public internet needs nothing).
> - **Behaviour change (security):** a user limited to some environments no longer sees the install-wide `nebulens.assistant.*` metrics (everyone's AI questions and the day's quota); they are gone from their metric list and return no series.
> - **Behaviour change (chart):** the collector's kubelet receiver now collects the `volume` group (`k8s.volume.available`, `k8s.volume.capacity`, `k8s.volume.inodes*`), which it leaves off by default. The Capacity > Storage dashboard was empty without it. It adds a few series per pod volume; `--set collector.volumeMetrics=false` turns it off. Panels are unchanged.
> - Fixed: Ask NebuLens answered "what does payment-gateway depend on?" with "stopped after 8 tool rounds": the model kept calling the same tool because none could answer it, and some compatible endpoints ignore "no more tools". There are now `service_dependencies` (depends on and called by) and `namespace_services` tools; an identical repeated call gets "already answered", and the last round carries no tools at all so the model has to write the answer.
> - Fixed: the Service map for 1-3 minute windows came back empty on a busy install because the edge rollup trails live traffic by about 170 s. `/api/map` now answers for the last 4 minutes instead (`/api/map/status` reports `requested_minutes`, `effective_minutes`, `shorter_than_lag`, `lag_seconds`, `note` and `complete: false`) and the page says "Showing the last 4 minutes because shorter windows are not available yet". A quiet install still counts the exact window.
> - Fixed: Logs > Groups listed only 8 fields. It now also offers the resource attributes seen in recent logs (`k8s.namespace.name`, `k8s.pod.name`, `k8s.deployment.name`, `k8s.node.name`, `service.version`, ...); `/api/logs/fields` has a new `resource` list.
> - No new tables.

> **v11.9.43** — chart `0.4.53`. Integration metric names checked against the OpenTelemetry documentation, a Services page fix, and a tighter outbound-call guard.
>
> - **Behaviour change (security):** synthetic checks and an AI endpoint typed into Settings now also refuse **internal names** (a name without a dot such as `http://nebulens:4318`, or one ending in `.svc`, `.cluster.local`, `.local`, `.internal`, `.localdomain`) and, when NebuLens runs in Kubernetes, **any address inside the cluster's own networks** (the Kubernetes API Service address's /16 and the networks attached to the pod). Before, a Service name resolved to a ClusterIP that looks public on GKE and the check went through. `NEBULENS_ALLOW_PRIVATE_TARGETS=1` still allows all of these. Webhooks and an AI endpoint set by Helm or environment variables keep the earlier rule. A check or AI endpoint that points at an internal name now fails with a message that names the setting.
> - Fixed (integration dashboards): names verified against the OpenTelemetry semantic conventions and the receiver documentation. **Node.js** now charts `nodejs.eventloop.delay.p99`, `nodejs.eventloop.utilization` and `v8js.memory.heap.used` (the old `nodejs.eventloop.lag`, `v8js.heap.space.used_size` and `process.memory.rss` are not sent by `@opentelemetry/instrumentation-runtime-node`); **Go** charts `go.goroutine.count`, `go.memory.used` (by `go.memory.type`), `go.memory.gc.goal` and `go.memory.allocations` (`go.gc.duration` does not exist; the GC pause histogram is not on by default); **Python** charts `process.memory.usage`, `process.thread.count` and `cpython.gc.collections`; **MySQL** charts `mysql.query.slow.count` (an optional receiver metric: the setup step now shows how to enable it); **RabbitMQ** splits messages by `state`. Older SDK names stay in detection (`process.runtime.go.*`, `process.runtime.cpython.*`, `nodejs.eventloop.lag`). Checked and unchanged: JVM, MongoDB, Docker. **.NET** charts `process.runtime.dotnet.*` (OpenTelemetry.Instrumentation.Runtime); an app on .NET 9 that reports the built-in `dotnet.*` names shows no data there yet.
> - **Behaviour change:** an integration dashboard you installed and did not edit is upgraded in place to the new panels on the first start (it keeps not counting toward the free dashboard limit); an edited copy is left alone.
> - Fixed: the Services page made about 130 requests per load when `/api/services-summary` returned `{}` (windows under 5 minutes, or a window longer than the rollups cover twice). The summary now always answers: from the rollups when they cover the window (without the latency-drift part of the score when the prior window is not covered), otherwise computed on the server in the same request for up to 100 services. The page makes two requests.
> - **Behaviour change:** removing a cluster on the Clusters page now also removes its environment row, like removing the environment (it is listed under "Removed environments" with Restore; creating a cluster with the same name brings it back). Telemetry is not deleted; use Environments > Delete data for that.
> - New: a removed environment whose data is gone (after Delete data) can be dropped from the Removed environments list with **Forget** (`DELETE /api/environments/removed/{slug}`; refused with 409 while data remains or is being deleted).
> - Fixed: after saving a Gemini configuration, Settings showed "Other OpenAI-compatible"; saved addresses are matched to presets with or without a trailing slash.
> - No new tables or settings.

> **v11.9.42** — chart `0.4.52`. Fixes from the 11.9.39-41 QA sweep.
>
> - Fixed: the **Apache Kafka** dashboard was empty because it charted names the OpenTelemetry `kafkametrics` receiver never sends. It now charts `kafka.partition.current_offset`, `kafka.consumer_group.lag_sum`, `kafka.brokers` and `kafka.consumer_group.members`. The same check found three more wrong names: Kubernetes and Capacity > Nodes node memory/filesystem (now `k8s.node.memory.working_set` and `k8s.node.filesystem.usage`, in bytes), PostgreSQL connections (`postgresql.backends`) and RabbitMQ unacknowledged messages (`rabbitmq.message.current` split by `message.state`).
> - **Behaviour change:** an integration dashboard you installed and did not edit is upgraded in place to the corrected panels on the first start; it still does not count toward the free dashboard limit. A copy you edited is left alone (its old panels stay as they are). Panel titles changed for the renamed ones above.
> - **Behaviour change (chart):** the collector now also collects `system.filesystem.utilization` (the collector leaves it off by default), which the Host dashboard and the "Filesystem above 90%" alert read. It adds one series per mounted filesystem per node; `collector.hostUtilization=false` turns it, with host CPU and memory utilisation, off.
> - Fixed: an alert whose metric nobody sends showed a green "ok"; the Alerts list now shows **no data** (the API has a new `no_data` field on each rule). It is still not firing and sends no notification.
> - Fixed: the service chart (`/api/services/{service}/timeseries`) took 15-25 s on a busy service for 15 and 30 minute windows (503 after 25 s) because those windows fell through to the raw spans table. It now reads the per-minute rollup, so those windows return whole-minute points (15 or 30 of them instead of 60 or 30 half-minute ones).
> - Fixed: Ask NebuLens said a service "does not exist" on installs with many services: the service list was cut to the 25 busiest before the model saw it. The list is now compact enough to fit all of them, accepts a `service` filter, and says when anything was left out. When the model keeps calling tools, its last round now has to answer instead of ending with "couldn't produce a final answer".
> - Fixed: Logs > Groups by a resource attribute such as `k8s.namespace.name` showed 100% "(not set)"; and `service=api-gateway` (also `env=`, `trace_id=`, `span_id=`) in the search box now filters on the log's own service, environment and trace instead of matching nothing.
> - Note (changed in 11.9.43): removing a cluster removed its token only; from 11.9.43 it also removes its environment from the list.
> - No new tables or settings. Panels of the Go, Node.js, Docker, MySQL, MongoDB, LLM and Redis integrations were not changed: they chart metrics those receivers or SDKs do send, and stay empty until one is connected.

> **v11.9.41** — chart `0.4.51`. Security release.
>
> - **Behaviour change:** synthetic checks and an AI endpoint typed into Settings refuse private, loopback and in-cluster addresses. To check an internal URL or use a local Ollama from Settings, set `NEBULENS_ALLOW_PRIVATE_TARGETS=1` (`--set-string env.NEBULENS_ALLOW_PRIVATE_TARGETS=1`). Cloud metadata and link-local addresses stay blocked. An AI address set by Helm (`ai.baseUrl`) or the environment is unaffected.
> - **Behaviour change:** users limited to an environment (Pro) now get an exact read-only list of pages: traces, metrics, services, stats, logs, environments. Everything else, including the service map, Errors and PromQL, answers 403 for them. Before, they could read other environments' traces and metrics.
> - The bundled collector uses `auth.ingestToken` when it is set, instead of the admin token. `collector.logs.enabled=false` removes the `/var/log` host mount.
> - The AI test button no longer shows the provider's response body. The audit CSV export escapes spreadsheet formulas. The Gemini preset uses `gemini-3.5-flash-lite`.
> - Hardening of the release workflow (a read-only test job) follows once its change can be pushed.

> **v11.9.40** — chart `0.4.50`.
>
> - New: **Ask NebuLens usage**, on the free and the Pro edition. Every AI answer is now recorded (time, who asked, model, tokens in and out, success or failure, whether the rule-based analysis took over). The question and the answer are not stored. Tokens are the AI provider's own counts; a provider that reports none shows as "not reported", not as zero.
> - `GET /api/assistant/usage` returns today, 7 days and 30 days: answers used, the Community allowance left ("unlimited" on Pro), tokens, and the split by provider and model. Viewers can read it; the per-user split is for admins. Settings > AI assistant and the Ask NebuLens footer show the same numbers ("X of Y free answers left today", tokens today).
> - New metrics under the service `nebulens-assistant`: `nebulens.assistant.answers`, `.failures`, `.failure_rate`, `.answers.today`, `.tokens.input`, `.tokens.output`, `.tokens.total`, `.tokens.today`, `.quota.remaining`, `.quota.used_percent`. They are computed from the usage log, so nothing is ingested and nothing appears under your own LLM integration.
> - New dashboard **NebuLens AI · Usage** (added once, from the new free "NebuLens AI usage" integration; it does not use up your Community dashboards, and if you uninstall it, it stays uninstalled) and four alert templates: free AI answers nearly used up (over 80%), free AI answers used up, Ask NebuLens failing, and token spike. Rules made from the templates use your alert allowance like any other template; none are created for you. On Pro the allowance alerts never fire (unlimited).
> - **Behaviour changes**: one new table (`assistant_usage`, rows kept 40 days) is created on the first start; the Dashboards list gains the new dashboard the first time it is opened. Installs with no AI model configured record nothing (the rule-based analysis is not logged). `POST /api/assistant` responses are unchanged.

> **v11.9.39** — chart `0.4.49`.
>
> - Settings > AI assistant now has presets for Google Gemini, Mistral, xAI (Grok), DeepSeek, OpenRouter, Together AI and Azure OpenAI, next to Claude, OpenAI, Groq and Ollama. Models stay editable.
> - Fixed: the Logs page Groups tab (group by service and others) failed with "unknown query parameter(s): limit" since 11.9.32.

> **v11.9.38** — chart `0.4.48`.
>
> - After the trial the banner now says you are on the free Community plan and what it includes; SLOs and synthetic checks no longer carry a PRO badge.

> **v11.9.37** — chart `0.4.47`.
>
> - On a busy database the service map shows at least two minutes, because a shorter window joined raw spans and timed out.

> **v11.9.36** — chart `0.4.46`.
>
> - The service map answers for a 1 minute window on a busy database (the newest rollup minutes lag, so the window looked empty and was joined from raw spans).

> **v11.9.35** — chart `0.4.45`.
>
> - The service map answers for 1 to 4 minute windows on large databases (it listed service names by scanning every stored span and timed out).
> - Environments you removed no longer appear in the discover list.

> **v11.9.34** — chart `0.4.44`.
>
> - **Behaviour change:** licence keys signed by the online checkout key are no longer accepted. Checkout is off and none were issued; keys from the
>   offline signer are unaffected. The key returns in the release that turns checkout on.
> - The Quick start in the README and the demo guide now generate a token, and show how to read it back.

> **v11.9.33** — chart `0.4.43`.
>
> - **Errors page:** "See matching logs" did nothing. It opens the Logs page again, filtered to errors of that service and environment.

> **v11.9.32** — chart `0.4.42`. Removing environments, and the rest of the open items from end-to-end testing.
>
> **Behaviour changes**
> - **Removed environments stay removed.** Both "Remove from list" and "Remove and delete its data" now take effect at once and are not undone by
>   telemetry that keeps arriving (it is still stored). Removed environments are listed under the Environments page with a **Restore** button.
>   Environments removed before this upgrade need removing once more.
> - **One deployment, one environment.** Logs and Kubernetes metrics that carry no `deployment.environment` now take the one reported by the same
>   service, or by its namespace, when there is exactly one. Data stored earlier keeps its old environment. Turn off with `env.NEBULENS_ENV_INHERIT=0`.
> - **A first install needs a token:** `--set auth.token=$(openssl rand -hex 24)`, or `--set auth.allowNoAuth=true` for a local trial. Upgrades are
>   not affected; tools that render the chart as a fresh install (Argo CD, `helm template`) need one of the two.
> - **`collector.nodeProxyAccess` now defaults to `auto`:** `nodes/proxy` is granted only below Kubernetes 1.33.
> - Dashboard panels need a title or a source, and saved views refuse unknown fields.
> - The collector also gathers the two "% of request" container metrics used by the Capacity dashboards.
>
> **Fixes**
> - Log search understands quoted phrases and `key="two words"`; the CSV export is sent in blocks and no longer takes about a minute for 36,000 rows.
> - Ask narrows to a namespace you name, and answers "what depends on <service>".
> - PromQL accepts underscore metric names, adds Kubernetes labels, and says plainly when a function is not supported.
> - Service map: windows under 5 minutes no longer time out on a busy database, and the banner says when only the newest minutes are missing.
> - Kubernetes page: no duplicate workloads for data that arrived without a namespace, static pods count as one workload, and the overview count
>   matches the list.
> - An SLO with no traffic shows "no data". NUL characters inside dashboards or views are refused, requests refused for them are still audited, and
>   a broken unicode character no longer rejects an ingest batch.

> **v11.9.31** — chart `0.4.41`. Two fixes from testing the free edition.
>
> - **Free edition dashboard limit:** after a server restart, dashboards that came with an integration counted against the limit of 10, so you could
>   not create your own, and uninstalling an integration left them behind. Existing installs are corrected by upgrading; nothing needs reinstalling.
> - **Ingest:** a `service.name`, environment, cluster or Kubernetes name sent as a list or object rejected the whole batch with HTTP 400. It is now
>   stored as text and the rest of the batch is kept.

> **v11.9.30** — chart `0.4.40` (image unchanged since `0.4.39`). Security and QA follow-ups from the same test.
>
> - **Collector permissions reduced:** the chart no longer grants `pods/proxy`, `services/proxy` or cluster-wide `configmaps` (only the `aws-auth`
>   ConfigMap, which EKS detection reads).
>   `nodes/proxy` (access to the kubelet API) is still granted by default for older clusters; on Kubernetes 1.33 or
>   newer set `--set collector.nodeProxyAccess=false`.
> - A NUL character in a URL path or a form field is refused with HTTP 400 instead of failing with 500.
> - A resource attribute sent as a list no longer breaks the Kubernetes pages.
> - Two more database deadlocks under concurrent ingest are fixed.
>
> **Behaviour changes:** if you added your own collector receivers that go through the API server proxy, grant that
> permission yourself. Pull `main` and run `helm upgrade` to apply the new collector role.
>
> **Not yet fixed:** one deployment's logs and traces can appear under two environments when only the application sets
> `deployment.environment`.
>
> **v11.9.29** — chart `0.4.38`. Found while retesting 11.9.28 on the same cluster.
>
> - **Service map on a slow disk:** every step of the background count read an hour of parent spans, which on a large
>   database could take longer than its time limit however small the step. It now looks 5 minutes back instead.
> - A deadlock while recording which services were seen is fixed.
>
> **Behaviour changes:** while the database is too slow for the full look-back, a call whose parent span started more
> than 5 minutes before it is not drawn on the map. The server log says when this happens, and the full 60 minutes
> are tried again later.
>
> **v11.9.28** — chart `0.4.37`. From an end-to-end test of 61 microservices on GKE with Postgres.
>
> - **Service map on Postgres in a container:** the map's background count could fail for ever with "could not resize
>   shared memory segment" (`/dev/shm` is 64 MB by default), leaving an empty or frozen map. It no longer needs shared
>   memory, and a join that keeps failing is left out and reported instead of blocking everything after it.
> - A NUL character in one log record no longer rejects the sender's whole batch on Postgres.
> - Quotes or backslashes in an attribute key, NUL in a query string and `minutes=0` no longer return HTTP 500.
> - Kubernetes pages no longer list every pod and namespace again as an uninstrumented workload.
>
> **Behaviour changes**
> - Under heavy traffic the Service map now says that the newest minutes are not counted yet. Before, it claimed to be
>   complete while the counts were low. `NEBULENS_MAP_TAIL=1` always includes them, at the price of a slower map.
> - A failing synthetic check lowers the health score of only the service its URL addresses (the host name, or its
>   first label). Checks of other addresses no longer lower every service's score; alert on them with `synthetic_down`.
> - On installs younger than the selected window, request rates and the error-log average are computed over the time
>   that has data, so rates read higher (correctly) and fewer "error log burst" findings appear.
>
> **Postgres inside Kubernetes:** give it a larger `/dev/shm` (an `emptyDir` with `medium: Memory` mounted there); the
> container default of 64 MB is too small for parallel queries.
>
> **Moving an existing install from SQLite to Postgres:** `helm upgrade` is refused because a StatefulSet's volume
> claims cannot change. Delete the StatefulSet first (`kubectl -n observability delete sts nebulens`), then run the
> upgrade with `postgres.enabled=true` and `persistence.enabled=false`. History in SQLite is not copied.
>
> **v11.9.27** — chart `0.4.36`. **Use this tag, not `v11.9.23`–`v11.9.26`.**
>
> **The release tags `v11.9.19` to `v11.9.26` point at the wrong commit.** Each was cut before its own version
> bump had been pushed, so the tag landed on the previous release: `git clone -b v11.9.26` gives you 11.9.25, and
> so on back to `v11.9.19`. Pulling `main` and upgrading as the notes describe was never affected — only pinning
> a tag. `v11.9.27` is correct, and the release job now refuses to publish when the tree it is tagging does not
> carry the version being released. If you pin tags, move to `v11.9.27`.
>
> Two fixes in the code:
>
> - **The rollup's time budget is enforced again.** The clamp intended to keep one pass inside its budget was
>   written `max(b/3, min(b/3, b - spent))`, which is always `b/3`, so it never did anything: the backfill could
>   take a further third after the forward pass had already spent the whole budget. Measured at 1.00s against a
>   0.30s budget. This matters most on a slow database, where a pass holding a transaction open for longer than
>   intended is least welcome.
> - **A test that was silently proving nothing now proves something.** The 60-minute log equivalence test added in
>   11.9.26 passed a timestamp to a helper that ignored it, so every row landed in the same minute and the test
>   never touched the window boundary it existed to defend. That boundary is the code path that broke in 11.9.22
>   and again in 11.9.25, so it was the worst place to have no cover. The 24-hour histogram path, which nothing
>   exercised, is covered too.
>
> No behaviour changes beyond the budget fix: if you are already on 11.9.26 this is a small, safe upgrade, and
> **if you pin tags it is the one to take**.
>
> Upgrade as usual: `git pull`, then
> `helm -n <namespace> upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=11.9.27`
>
> **v11.9.26** — chart `0.4.35`. An outage is reported again. **Upgrade if you are on 11.9.25.**
>
> 11.9.25 introduced two faults of its own, both found in review and fixed here.
>
> - **A service that genuinely stops is reported again.** 11.9.25 added a guard meant to stop a lagging rollup
>   reporting every service as silent at once. The guard was wrong in the dangerous direction: it keyed off the
>   newest minute in the span rollup, which is written together with the spans, so it goes stale when traffic
>   **stops** — the very thing the alert is for. On 11.9.25 a real outage could therefore raise nothing. The check
>   now confirms against the spans themselves, only for a service that looks silent and only over five minutes,
>   so a real stop still raises and a rollup that is incomplete for any reason no longer cries outage for every
>   service at once. **If you are running 11.9.25, upgrade: that release can miss an outage.**
> - **The map's backfill no longer erases the record of minutes it could not count.** It was clearing those marks
>   even when it had given up, so a stretch permanently missing from the map was reported as fully covered.
>
> Also in this release:
>
> - The background count keeps a third of each pass for the backfill. 11.9.25 reserved that time only after the
>   forward pass had run, which left nothing on exactly the slow database the reservation was meant for.
> - The Service map keeps its "still catching up" line on installs with more than 400 nodes; it was being
>   overwritten by the "showing the busiest 400" message on the largest maps.
> - Minutes inside a stretch still being backfilled are no longer subtracted from the coverage twice.
>
> Upgrade as usual: `git pull`, then
> `helm -n <namespace> upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=11.9.26`
>
> **v11.9.25** — chart `0.4.34`. The Service map page says when it is incomplete, and the 60-minute views work again.
>
> Two fixes that matter on a busy install.
>
> - **Insights, Home and Ask NebuLens answered 503 on any window under three hours**, including the 60-minute view
>   they open on. Spans switch to their per-minute rollup at 5 minutes, but logs demanded 180, so a 60-minute
>   window took its spans from the rollup and its logs from a raw scan of every matching row - and the *narrower*
>   window was the one that timed out. The two thresholds now match. **This has affected every install since
>   11.9.22**; if your Insights or Home page has been failing while a 24-hour view loaded fine, this is why.
> - **The Service map now says when it is showing less than you asked for.** 11.9.24 added the figures but nothing
>   displayed them, so a 24-hour map could still present a few counted minutes as a whole day of traffic. The page
>   now says so above the graph, for example `Showing 40 min of the 24 h asked for: the service map is still
>   catching up`. `GET /api/map/status?minutes=N` returns the same figures for scripts and dashboards.
>
> Also in this release:
>
> - Minutes the database cannot join are recorded and **subtracted from the map's coverage**, so a window with
>   holes in it no longer reports itself complete. ON-PREM.md explains that those minutes stay missing.
> - **A service is no longer reported silent because the rollup is behind.** The check read "the last five
>   minutes" from a rollup that had not written them yet, so a lagging rollup could raise a critical alert for
>   every service at once while they were all serving normally.
> - The map's backfill gets its own share of each pass, so a pass spent entirely on new minutes no longer starves
>   it, and a pass can no longer overrun its time budget.
> - `NEBULENS_EDGE_WORK_MEM_MB`, `NEBULENS_EDGE_TIMEOUT` and `NEBULENS_EDGE_PARENT_MINUTES` are documented in
>   ON-PREM.md, which 11.9.24 pointed at without having added them.
>
> Upgrade as usual: `git pull`, then
> `helm -n <namespace> upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=11.9.25`
>
> **v11.9.24** — chart `0.4.33`. The service map says what it has counted, and stops losing minutes.
>
> 11.9.23 kept the service map answering while its background job was behind, but it answered from whatever few
> minutes it had counted and gave no sign of it: on a busy install a 24-hour map could return the same numbers as
> a 15-minute one. This release makes that visible, and fixes the ways minutes could go missing.
>
> - **The map reports its own coverage.** `GET /api/map/status?minutes=N` returns how many of the requested
>   minutes were actually counted, whether the job is catching up or still backfilling, and how far behind it is.
> - **The skipped stretch is really filled in.** When the job jumps ahead to show recent traffic first, it now
>   spends part of every pass backfilling what it skipped. Before, that work sat behind the forward pass, so a
>   database that never caught up with live traffic never backfilled at all.
> - **Late-arriving spans are no longer dropped.** If the query that recounts a minute times out, that minute goes
>   back on the queue instead of being lost from the map for good.
> - **A minute the database cannot join keeps whatever was already counted** instead of being blanked.
> - **Recounting cannot double count.** Counting a stretch again replaces it rather than adding to it, so a
>   restored backup or a reset cursor corrects the map instead of inflating it.
> - **The map's join gets its own working memory.** `NEBULENS_EDGE_WORK_MEM_MB` (default 64) applies to that query
>   alone; no server-wide setting is changed. Where the planner hash-joins, a 4MB `work_mem` spills it to disk and
>   64MB holds it in memory. Treat this as one cause to rule out rather than the explanation for a stuck slice:
>   we have measured the spill, not that removing it fixes a map that will not catch up.
> - Ask NebuLens no longer offers an AI answer when a configured key has used up its free daily allowance. It says
>   why instead of promising an answer the assistant would then refuse.
>
> **If your service map has been timing out**, take this together with 11.9.23. It is the fix on the product side,
> but a Postgres running 128MB of `shared_buffers` against tens of GB of spans, or with its data directory on NFS,
> will still be slow. The settings table in ON-PREM.md covers what to raise, and a nearly full disk matters more
> than any of it.
>
> **Rolling back** to 11.9.23 or earlier is safe, but older versions do not know about the backfill markers
> (`edge_gap_lo` / `edge_gap_hi`) that 11.9.23 and this release record. Rolling back while a backfill is open
> leaves that stretch uncounted on the map until retention ages it out. The same applies to a rolling upgrade left
> part-way with replicas on mixed versions.
>
> Upgrade as usual: `git pull`, then
> `helm -n <namespace> upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=11.9.24`
>
> **v11.9.23** — chart `0.4.32`. The service map keeps up on a busy database.
>
> - The map's background job takes steps that shrink when the database is slow, instead of retrying the same five
>   minutes until it times out. It could get stuck that way and never move again (`edge rollup error: canceling
>   statement due to statement timeout` repeating in the log).
> - When it is far behind it counts the newest minutes first, so the map is current within one pass, and fills the
>   skipped stretch afterwards.
> - A busy install no longer falls back to joining raw spans for the map. That join is what timed the page out
>   (`Request timed out: /map?minutes=60`). Small installs still use it while the job catches up.
> - Ask NebuLens: a question the rule-based analysis cannot answer now leads with how to add an AI key, then gives
>   the general overview.
>
> **New settings:** `NEBULENS_EDGE_PARENT_MINUTES` (60) how far back a parent span is looked for — a child whose
> parent started earlier than this is not drawn on the map; `NEBULENS_EDGE_TIMEOUT` (60) seconds for one step;
> `NEBULENS_MAP_RAW_MAX` (100000) requests in the window above which the map waits for its job rather than joining
> raw spans.
>
> **This will not fix a database that is too slow on its own.** If the map's job keeps timing out, check the
> database: data on network storage (NFS), a small `shared_buffers` (the 128MB default is far too low for tens of
> GB of spans), and a nearly full disk each cost far more than this release gains.
>
> Upgrade as usual: `git pull`, then
> `helm -n <namespace> upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=11.9.23`
>
> **v11.9.22** — chart `0.4.31`. Faster 24-hour views on busy installs.
>
> - The Logs sidebar counts and histogram, for windows of 3 hours or more without a text search, are answered from
>   per-minute counts instead of counting every log row.
> - Insights on those windows takes error-log counts from per-minute data too.
> - `/readyz` keeps one database connection (with its own time limit) instead of opening one per check.
>
> **After upgrading:** logs stored earlier are counted in the background, newest first; the wide views get faster once
> their window is covered, and the log says `rollups ready: log counts` when all are done. On Postgres, incoming logs
> wait briefly while each small step is counted (in a test with 3 million logs: 99% of batches under 0.5 s, slowest 5 s).
> Logs-only ingest was about 6% slower in a stress test. Searches with text still read the log rows.
>
> **Known limits:** if a replica on an older version keeps receiving logs for more than a couple of minutes after a new
> one has started (a stalled rolling upgrade), those logs are missing from the wide-window counts (the logs themselves
> are stored and listed). Finish multi-replica upgrades promptly.
>
> Upgrade as usual: `git pull`, then
> `helm -n <namespace> upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=11.9.22`
>
> **v11.9.21** — chart `0.4.30`. Reliability release for installs on Postgres; recommended for everyone on 11.9.x.
>
> - Fixes a hang where a query left behind by a killed pod kept a table locked, so the next pod never became ready.
> - A busy database no longer marks the pod not ready, and incoming data can no longer take every connection.
> - The startup resource backfill runs in half-hour pieces and only once.
> - **Pod restarts** (alert template and Ask NebuLens) now means restarts that happened in the window, shown as
>   `namespace/pod`. Rules you already created keep their old behaviour: delete the rule and add the template again.
> - Chart: the disruption budget and anti-affinity now apply to the server pods only. Use
>   `kubectl port-forward pod/nebulens-0 4318:4318` (forwarding the Service could pick a collector pod).
>
> **Behaviour changes:** up to 20 database connections per replica (`NEBULENS_PG_POOL`), plus one for readiness;
> background reads stop after 5 minutes (`NEBULENS_BACKGROUND_QUERY_TIMEOUT`); when no database slot frees up within
> 20 s, senders get `503` and retry; retention on Postgres deletes in batches; a time index on `metrics` is built in the
> background after the upgrade (needs free disk space). Incoming-data throughput was about 7% lower in our load test.
>
> **Upgrading a Postgres install that is slow or not ready:** old sessions that are already stuck stay until they are
> ended. Stop NebuLens, end its remaining database sessions (stored data is not affected), then upgrade
> (namespace and Postgres pod names as in your install):
>
> ```bash
> kubectl -n nebulens scale statefulset nebulens --replicas=0
> kubectl -n nebulens wait --for=delete pod/nebulens-0 --timeout=120s
> kubectl -n nebulens exec -i nebulens-pg-0 -- sh -c 'psql -U "$POSTGRES_USER" -d "${POSTGRES_DB:-$POSTGRES_USER}"' <<'SQL'
> select pid, pg_terminate_backend(pid) from pg_stat_activity
> where datname = current_database() and pid <> pg_backend_pid() and backend_type = 'client backend';
> SQL
> git pull
> helm -n nebulens upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set-string image.tag=11.9.21
> kubectl -n nebulens scale statefulset nebulens --replicas=1
> kubectl -n nebulens rollout status statefulset/nebulens --timeout=10m
> ```
>
> Run that only if the database is used by NebuLens alone.
>
> **Known limits, to be fixed next:** the `metric_increase` alert signal is meant for OpenTelemetry Kubernetes metrics;
> on other counters whose series differ only in data-point labels (for example scraped Prometheus metrics) it overcounts.
> During a multi-replica upgrade on a large database an index build may be restarted once.
>
> **v11.9.20** — chart `0.4.29`. Fixes restarts on Postgres that could hang on database locks: startup now
> changes the schema only when something is missing, and waits at most 5 seconds for a lock before retrying.
> The chart adds a startup probe, so a slow start has 10 minutes before Kubernetes restarts it. Update the
> chart (`git pull`) as well as the image tag.
>
> **v11.9.19** — chart `0.4.28`. Pages no longer wait for a slow summary (such as Live Insights) just because
> its 20 second cache expired: the recent result is shown while a new one is computed in the background.
> Calculations slower than 2 seconds are logged as `slow view:`.
> **Behaviour change:** these summaries can be up to 2 minutes old on the first view after a quiet spell
> (`NEBULENS_CACHE_STALE`, seconds; set it to 0 for the previous behaviour).
>
> **v11.9.18** — chart `0.4.27`. Ask NebuLens without an AI key: lists namespaces and pods, says when it cannot
> answer a question, and reports pod restarts as running totals (11.9.17 wrongly described them as restarts in the
> selected window and counted at most 8 pods). Questions about logs of a pod show logs again.
>
> **v11.9.17** — chart `0.4.26`. Ask NebuLens (no AI key configured, rule-based mode) now understands
> pod/restart/Kubernetes questions instead of returning an unrelated generic overview, and says plainly on
> the answer itself that it is rule-based, not AI, when no key is set.
> No behaviour change for installs with an AI key configured.
>
> **v11.9.16** — chart `0.4.25`. A slow or high-cardinality question to Ask NebuLens (for example "which pods
> are restarting", which has no dedicated tool and falls back to a grouped metric query) could run with no
> time limit at all, instead of being stopped like every other view after `NEBULENS_QUERY_TIMEOUT` (25s by
> default). On a loaded install this could hold a database connection open until something upstream gave up,
> showing only as a bare timeout. AI tool calls are now bounded the same way, with a clear message.
> No behaviour change for a healthy install; a very slow query now fails fast with a reason instead of hanging.
>
> **v11.9.15** — chart `0.4.24`. A follow-up QA pass found one defect, now fixed:
> a `?q=` text filter on `/api/logs/groupby` was accepted but silently ignored (it returned every row).
> The web UI was unaffected; only direct API callers passing `q` instead of `q_` saw unfiltered results.
> No behaviour changes.
>
> **v11.9.14** — chart `0.4.23`. Closes the remaining QA findings.
> - Search treats `%` and `_` as ordinary characters again, not SQL wildcards.
> - Unknown query parameters are rejected (`400`) instead of being silently ignored.
> - The PromQL endpoints accept POST as well as GET (how Grafana sends large queries).
> - New `POST /api/alerts/from-template/{id}` creates a rule from a template, optionally scoped to a service.
> - Blank (whitespace-only) names are refused for environments, SLOs, synthetic checks and clusters.
> - Saving over an installed integration dashboard with your own panels now counts toward the Community dashboard limit.
> - Two clients saving a view with the same name no longer return `500`; the second gets `409`.
> - Read-only users now see an error message when an action they lack permission for fails, instead of nothing.
> - **Behaviour changes:** a request with a misspelled query parameter now fails fast with `400` rather than ignoring it;
>   editing an installed dashboard into your own counts against the Community limit of 10.
>
> **v11.9.13** — chart `0.4.22`. Monitoring fixes and corrected documentation.
> - Services that only consume from queues now show traffic, errors and latency, and their alerts work.
> - Spans that arrive late (up to 24 hours) are added to the service map without being counted twice.
> - A "traffic dropped to zero" alert with no service named now fires when any one steadily busy service goes silent.
> - Install guide, edition tables and website claims corrected. The unused systemd environment file was removed.
> - **Behaviour changes:** queue consumer spans now count as requests, so request rates can rise for services that consume
>   messages (new data only). The traffic-drop alert names silent services and, for one you retired on purpose, can stay
>   firing for up to a day.
>
> **v11.9.12** — chart `0.4.21`. **Security release: upgrade recommended.** Fixes from a QA pass on 11.9.11.
> - **Masking at ingest** now covers bearer tokens, common cloud, GitHub and AI key formats, and attributes named like
>   credentials (password, authorization, cookie, token). It applies to new data only; data already stored is unchanged.
> - Synthetic check addresses containing a password or query values are hidden from read-only callers and error text.
>   `user:password@` addresses now work (sent as Basic authentication).
> - With more than one replica, service-map calls can no longer be counted twice and the audit chain stays intact.
> - A rejected ingest request no longer leaves partial data behind on SQLite. The free daily AI allowance holds when many
>   questions arrive together.
> - **Behaviour changes:** an expired licence now drops to Community while the server is running (retention is not
>   shortened until a restart); log text beyond 256 KB in one value is cut off.
>
> **v11.9.11** — chart `0.4.20`. **Security release: upgrade recommended.**
> - Alert webhook URLs are now hidden from viewers, the read-only token and Ask NebuLens. If you gave anyone read-only
>   access, or used AI answers with webhook alerts configured, consider replacing those webhook URLs.
> - Ingest requests are limited to 64 MB, compressed or expanded (`NEBULENS_MAX_INGEST_MB`).
> - The connection to your AI model no longer follows redirects.
> - `/readyz` and `/api/stats` no longer show database errors or server file paths.
> - The release pipeline now runs the release gate, blocks fixable high or critical vulnerabilities and attaches an SBOM
>   and vulnerability report. Images 11.9.1 to 11.9.10 were signed but published without that scan or SBOM.
> - **Behaviour changes:** the API schema moved from `/openapi.json` to `/api/openapi.json` and needs the same sign-in as
>   the API; an AI endpoint that redirects must be entered with its final address; larger ingest batches get HTTP 413.
>
> **v11.9.10** — chart `0.4.19`. Accepts licence keys issued by the NebuLens online checkout (not yet open for sales).
> Install commands and platform values files now name this image.
>
> **v11.9.9** — chart `0.4.18`. Fixes from a QA pass.
> - **Alerting:** one malformed synthetic rule no longer stops all rules; metric rules no longer fire when there is no data.
> - **Data safety:** creating a dashboard can no longer replace one with the same name; uninstalling an integration keeps
>   dashboards and saved views you edited.
> - **Search and views:** finds more client span names, hex words and attributes; `key:` log views (such as Kubernetes
>   events) work; grouping by service works; service names containing `/` open.
> - **Other:** CSV export works when signed in with a token and no longer produces spreadsheet formulas; invalid input
>   returns a clear error; failed AI answers no longer count against the daily allowance.
> - **Behaviour changes:** a p95 latency alert for all services now judges the slowest service, so it may start firing;
>   an identical duplicate alert rule is refused (HTTP 409); an invalid PromQL query returns HTTP 400; attribute and
>   unindexed-name trace searches look at the newest 200,000 spans.
>
> **v11.9.8** — chart `0.4.17`. Choosing Claude in Settings fills in a low-cost model; you can change it.
>
> **v11.9.7** — chart `0.4.16`. Admins can connect an AI model for Ask NebuLens in Settings (provider, endpoint, model,
> key, with a test button). Helm values and environment variables still take precedence.
>
> **v11.9.6** — chart `0.4.15`. Installing an integration no longer overwrites your dashboard of the same name; the
> built-in one is added as "Name (2)".
>
> **v11.9.5** — chart `0.4.14`. Integration dashboards no longer count against the Community dashboard limit.
>
> **v11.9.4** — chart `0.4.13`. Integrations grow from 9 to 20, with more dashboards and alert templates, including LLM
> and GenAI, Go, .NET, host, Docker, MySQL, MongoDB and RabbitMQ. New burn-rate alerting and an SLO pack on Pro.
>
> **v11.9.3** — chart `0.4.12`. Container logs are grouped by container name instead of pod name.
>
> **v11.9.2** — chart `0.4.11`. Host metrics are shown per node instead of one "unknown" series; kubelet pods are no
> longer listed as services; browser error rate is corrected; query `limit` values are bounded.
> - **Behaviour changes:** the 14-day trial now ends without needing a restart. The chart's default AI secret name is now
>   `nebulens-ai`; if your secret is called `nebulens-anthropic`, set `ai.existingSecret=nebulens-anthropic`.
>
> **v11.9.1** — chart `0.4.10`. Alert rules show which pod or service triggered them; Kubernetes metrics are named by pod
> or deployment instead of "unknown"; adding an alert rule or template refreshes the list.
>
> **v11.9** — chart `0.4.9`. Rebuild the image. **Infra only, no functional changes:** the project moved from the
> maintainer's personal GitHub account to the `nebulens-dev` organization. Images now publish to
> `ghcr.io/nebulens-dev/nebulens` instead of `ghcr.io/syedammarsuhail/nebulens`; update `image.repository` if you pinned it.
> The old org path still resolves (GitHub redirects the repo), but new releases only publish under the new one.
>
> **v11.8** — chart `0.4.8`. Rebuild the image. **New plans and licensing.**
> - **Plans:** Community (free: 1 cluster up to 5 nodes, 10 dashboards, 15 alerts, 3 SLOs, 3 synthetic checks, 7-day retention,
>   30 AI answers a day; no service cap any more), Pro (unlimited, SSO and roles), Enterprise (adds per-environment access and
>   the SIEM audit export). See the pricing page.
> - **Signed licence keys** (`NBL1....`) carry the plan, node count and expiry, are checked offline and cannot be forged.
>   Helm: `license.existingSecret` (or `license.key`). New `/api/license` and a Settings → Plan panel with node usage; an
>   over-limit banner never stops data.
> - **Breaking:** `NEBULENS_TIER=pro` no longer unlocks Pro, and on the free build any non-signed key is ignored. Existing
>   installs keep the 14-day trial; ask for an `NBL1.` key to stay on Pro.
> - Per-environment access control and streaming the audit log to a SIEM are now Enterprise features.
>
> **v11.7** — chart `0.4.7`. Rebuild the image. The two minor items from the v11.6 end-to-end QA:
> - Logs page: the chart and sidebar counts are cached and kept warm (first load was ~5 s at 255k logs).
> - Ask NebuLens "any resource saturation?" is cached and kept warm (1.6 s on a cold cache).
> - The cache warmer resolves every argument and warms each view on its own (one failing view can no longer stop the
>   others); it warms the exact request the Logs page sends. A test runs every warmer job.
> - The Logs sidebar lists up to 500 services (was 40). Search lists each trace once, root span first.
> - The saturation answer names the pod for Kubernetes container metrics (was "unknown").
> - smoke.py retries the aggregate views for up to 60 s after a restart while caches warm.
> - Traces page text search: a word that matches no operation answers instantly (it scanned up to 1.5M spans and could
>   time out); key=value matches operation names first and otherwise reads only the newest 45 seconds; filtered lists use a
>   small candidate set.
> - Saturation answers skip free/available memory metrics. smoke.py reuses one service name (`nebulens-smoke`).
> - Home with a short range (15 minutes) reads the per-minute rollup (one chart point per minute) instead of scanning every
>   request: it hit the 25 s query limit (503) under load.
>
> **v11.6** — chart `0.4.6`. Rebuild the image. The four issues from the end-to-end QA sign-off of v11.5:
> - A service's Metrics tab shows its built-in metrics (requests, error rate, p95, error logs) even when the service only
>   sends traces (it looked empty).
> - Search (Ctrl+K) finds the built-in metrics.
> - Ask NebuLens "top error logs" groups the newest 15 minutes (was 3.8 s on a cold cache with tens of thousands of errors).
> - Deleting an alert rule also deletes its events (and events left behind by earlier deletes).
> - `/api/stats` (the live badge) is instant at any size: it took 25 s at 8M spans ("MAX(rowid)-MIN(rowid)" scanned the table).
> - A sender that hangs up mid-upload is counted (`ingest_disconnects` in /api/stats) instead of logging a crash trace.
> - Verified on EKS at 8.5M spans: smoke test 35/35 five times in a row, no crash traces, pages checked in the browser.
>
> **v11.5** — chart `0.4.5`. Rebuild the image. Verified end to end on EKS at 1.3M spans: all 121 API calls return in
>   under a second with no timeouts, and every page was opened in a browser without errors.
> - Metrics page no longer fails when a built-in metric is selected (it is the first one in the list).
> - Trace list text search uses the trace-id index or operation names (was 1.5-2 s and growing).
> - Errors page and log group-by are cached and read the newest 10k rows.
> - Clusters page reads per-cluster counts from the per-minute rollup.
>
> **v11.4** — chart `0.4.4`. Rebuild the image. Fixes every slow page found by a full latency audit on EKS (millions of spans).
> - **Built-in metrics from spans and logs** (like Dash0): `nebulens.span.requests`, `.errors`, `.error_rate`,
>   `.duration.avg|p50|p95|p99`, `nebulens.log.records`, `.errors`. In the Metrics explorer, dashboards and alerts; no setup.
> - Service map: node details no longer scan every span (60 s+ -> 0.05 s); clicking a service is instant.
> - Live badge no longer shows "offline": `/api/stats` estimates row counts instead of counting every row (60 s).
> - Operations tab, Ask NebuLens, opening a trace, "errors only" traces, search by trace id and SLOs read rollups or
>   indexes instead of scanning raw data (17-60 s -> fast). New `op_rollup` table, filled in the background on upgrade.
> - API reads stop after `NEBULENS_QUERY_TIMEOUT` (default 25 s) with a clear message instead of piling up.
> - The cache warmer also keeps the 24-hour views warm.
>
> **v11.3** — chart `0.4.3`. Rebuild the image.
> - **Integrations page no longer times out.** Detection read spans, logs and metrics once per integration (up to ~30 scans per
>   page load; slow on large or NFS-hosted databases). It now reads the small registries once per request: 3.3 s -> 0.05-0.1 s on EKS.
> - **Correct detection:** Java, Node.js and Python only show as active when that language reports (any language used to light up
>   all three); Kubernetes is detected from pods and nodes (resource attributes were never checked).
>
> **Chart 0.4.2** — **Tracing for every app with no code changes and no restarts (eBPF).** Same image (`nebulens_11_1`).
> - New `ebpf.enabled=true`: one OpenTelemetry eBPF Instrumentation (OBI v1.0) agent per node traces every application in every
>   namespace from the Linux kernel (HTTP, gRPC, SQL, Redis, Kafka and more; Java, .NET, Go, Python, Node.js, Ruby, Rust). Running pods
>   are picked up within seconds, calls between services are joined into one trace, and spans go through the NebuLens collector.
>   NebuLens' own namespace is never traced. Needs Linux 5.8+ (RHEL 8 works) and a privileged DaemonSet.
>   Turn on with `helm upgrade nebulens ./helm/nebulens -n observability --reset-then-reuse-values --set ebpf.enabled=true`.
> - Tested on EKS: apps with no OpenTelemetry code were traced across three services within a minute, without restarting them.
> - `scripts/eks.sh` creates the gp3 StorageClass that new EKS clusters lack.
> - `values-baremetal.yaml` now turns eBPF tracing on by default (set `ebpf.enabled=false` to opt out).
> - New `helm/nebulens/values-full.yaml`: everything on for a full test (collector keeping every trace, eBPF, the OpenTelemetry
>   Operator and automatic agent injection). Use it with your platform overlay; see GETTING-STARTED, "Everything at once".
>
> **v11.1** — **Pulse0 is now NebuLens.** Image tag `nebulens_11_1`, chart `nebulens` `0.4.1` (includes v10.23 and earlier below).
> v11.0 was published briefly under the name Oscilyx; v11.1 replaces it. Everything below that keeps Pulse0 installs working
> applies to Oscilyx installs too (`OSCILYX_*` settings, `oscilyx.db`, the `oscilyx` Postgres schema, `x-oscilyx-*` headers and
> `/sdk/oscilyx-rum.js`).
> - **New name everywhere you see it:** the UI, browser title, logo, the assistant ("Ask NebuLens"), docs, the Helm chart
>   (`helm/nebulens`), the VM files (`deploy/vm/nebulens.env.example`, `nebulens.service`) and the package
>   (`nebulens-onprem-v11_1.tar.gz`).
> - **New, more professional colour theme** (deep-space indigo with a violet nebula accent, in dark and light mode) and a new lens logo.
> - **Existing Pulse0 installs keep working without changes:**
>   - Settings: `NEBULENS_*` are the new names; every old `PULSE0_*` variable is still read (when both are set, `NEBULENS_*` wins).
>   - Data: an existing `pulse0.db` is used while no `nebulens.db` exists beside it; on Postgres the `pulse0` schema is used when the
>     database has no `nebulens` schema yet (unless `NEBULENS_PG_SCHEMA` / `postgres.schema` says otherwise).
>   - Ingest and API: the `x-pulse0-key` / `x-pulse0-project` headers are still accepted next to `x-nebulens-key` /
>     `x-nebulens-project`. The browser script is also served at its old URL `/sdk/pulse0-rum.js`, and `window.pulse0` still works.
>   - Kubernetes auto-instrumentation still honours the `pulse0.io/instrument` and `pulse0.io/language` labels.
>   - Users signed in with SSO sign in once more (the session cookie was renamed).
> - **Helm upgrade of an existing `pulse0` release** (keeps the same StatefulSet and volume):
>   `helm -n observability upgrade pulse0 ./helm/nebulens --reset-then-reuse-values --set nameOverride=pulse0 --set fullnameOverride=pulse0 --set-string image.tag=nebulens_11_1`.
>   Without the two overrides Kubernetes would create new resources with a new, empty volume. New installs need neither.
>
> **v10.23** — image tag `pulse_10_23`, chart `0.3.4` (includes v10.22 and earlier below). Security release; every change below
> was found by scanning (pip-audit, bandit, a manual review of SQL, outbound calls, the UI and the chart).
> - **Chart refuses placeholder admin tokens.** `values-baremetal.yaml` shipped `token: "change-me"` (and the EKS / OpenShift
>   overlays similar text): installing with one of them made a publicly known value the admin password. `helm install` now
>   stops with a message telling you to set `--set auth.token=$(openssl rand -hex 24)`.
> - **No token at all** now prints a loud warning in the server log and the Helm install notes (anyone who can reach the port is
>   an admin). Not blocked, so existing installs keep working.
> - **Synthetic checks and alert webhooks can no longer reach the cloud metadata service** (169.254.169.254 and other link-local
>   addresses, which hand out instance credentials), in every mode, and redirects are re-checked. Private addresses stay allowed
>   on self-hosted installs (checking internal services is what synthetics are for).
> - The AI endpoint (`NEBULENS_AI_BASE_URL`) must be http(s).
> - **New: remove an environment** (Environments page, *Remove* on each card): *Remove from list* (keeps the data; editors) or
>   *Remove and delete its data* (permanently deletes its spans, logs, metrics and summaries, in the background; admins only,
>   recorded in the audit log). API: `DELETE /api/environments/{slug}`, `POST /api/environments/{slug}/purge`.
> - **New: `scripts/release-check.sh`**, the release gate (tests, pip-audit, bandit, secrets, paid-code check, Helm, UI). Run it
>   before every release. **New: `.github/workflows/security.yml`**: the same gate plus Snyk (dependencies and code) and
>   SonarCloud with its quality gate; images are published only on a version tag and only after all of them pass.
> - Scan results for this release: 0 known vulnerabilities in the pinned dependencies; bandit 0 high, every medium reviewed and
>   documented in the code; no SQL injection (all interpolated SQL parts are fixed names or `?` placeholders); no secrets.
>
> **v10.22** — image tag `pulse_10_22`, chart `0.3.3` (includes v10.20 and earlier below). Adds the metrics and dashboard work from a
> parallel "v10.21" build (which was built on an older base and should not be installed: it lacks the v10.8-v10.20 fixes).
> - **Fix: metric charts grouped by `k8s.pod.name`, `k8s.container.name` or `k8s.node.name` showed one merged line.** Those
>   attributes are on the resource and grouping only looked at the data point; it now looks at both. Fixes by-pod / by-container /
>   by-node panels and the Metrics page "group by".
> - **New chart settings:** `collector.hostUtilization` (default true: host `system.cpu.utilization` / `system.memory.utilization`,
>   which the collector leaves off) and `collector.kubeletMetrics` (default: `k8s.pod.cpu.usage`,
>   `k8s.container.cpu_limit_utilization`, `k8s.container.memory_limit_utilization`). Upgrade with `--reset-then-reuse-values` so
>   the new defaults apply (`--reuse-values` ignores keys that are new in the chart).
> - **`scripts/create-dashboards.py`** creates a *Cluster - CPU & Memory* dashboard (10 panels) and reports which panels have data;
>   safe to run again (updates by name). Default address `http://localhost:4318`; pass `--url` and `--token` otherwise.
>   **`scripts/add-metrics.py`** enables the same extra metrics on a running cluster without a Helm upgrade.
> - Checked: the dashboard script against a running server (all 10 panels with data, per-pod and per-node series), a second run
>   updates instead of failing, building a dashboard in the UI (no console errors), and the Community limit (10 dashboards) answers
>   with the upgrade prompt while updating an existing dashboard still works.
>
> **v10.20** — image tag `pulse_10_20`. Same code as v10.19, plus documentation: **GETTING-STARTED.md**, a step-by-step guide for a
> first-time install (download, build, install, first login, data in, AI assistant, editions, upgrade, troubleshooting, security).
> ON-PREM.md: the Community service limit in Troubleshooting now says 10 (it said 5; the limit has been 10).
>
> **v10.19** — image tag `pulse_10_19` (includes v10.18 and earlier below).
> - **AI answers are Pro, with a free daily allowance on Community.** Community gets `NEBULENS_COMMUNITY_AI_DAILY` AI answers per day
>   (default 20, resets 00:00 UTC; `0` = Pro-only); then the panel offers Pro and keeps answering with the free rule-based analysis.
>   Pro and the trial are unlimited and show a `PRO` (or `PRO · trial`) tag. The panel shows "n of N free today", an "AI answers · PRO"
>   card on opening and the moment the last free answer is used, and Settings → AI assistant shows the plan and the allowance.
>   `/api/assistant/status` adds `pro`, `trial`, `quota`, `locked`.
> - **Service map:** the minimap (bottom right) is off by default; the new button under the zoom controls turns it on (remembered
>   per browser). New calls appear on the map immediately again on small installs and demos (the newest minutes are included
>   automatically while traffic is light, `NEBULENS_MAP_TAIL=auto`; under heavy load the map trails by about 2 minutes as in v10.12).
>
> **v10.18** — image tag `pulse_10_18` (includes v10.17 and earlier below).
> - **The AI assistant works with any LLM, not only Claude.** `NEBULENS_AI_PROVIDER=anthropic` (Claude, official SDK, unchanged) or
>   `NEBULENS_AI_PROVIDER=openai` for any OpenAI-compatible chat-completions endpoint: OpenAI, Azure OpenAI (`NEBULENS_AI_KEY_HEADER=api-key`),
>   Groq, Mistral, OpenRouter, Together, or a self-hosted model (Ollama, vLLM, LM Studio) so nothing leaves your network.
>   Settings: `NEBULENS_AI_BASE_URL`, `NEBULENS_AI_MODEL`, `NEBULENS_AI_API_KEY` (optional for local servers), `NEBULENS_AI_NAME` (UI label).
>   The model must support tool (function) calling. No new dependency: the OpenAI-compatible path uses the standard library.
> - **Existing installs keep working:** `ANTHROPIC_API_KEY` alone still means Claude. In Helm, `ai.provider` defaults to `anthropic`
>   and the old secret name still works; new values `ai.provider`, `ai.baseUrl`, `ai.model`, `ai.name`, `ai.keyHeader`.
> - UI text no longer assumes Claude: the assistant shows the configured model's name, and Settings → AI assistant shows ready-to-copy
>   setup for Claude, OpenAI-compatible providers and self-hosted models, plus why AI is off when it is.
> - `/api/assistant/status` and `/api/assistant` now report `mode: "llm"` (was `"claude"`) plus `provider` and `name`.
>
> **v10.17** — image tag `pulse_10_17` (includes v10.16 and earlier below).
> - **New logo:** the NebuLens mark is now a heartbeat (ECG) line on the brand gradient, in the header and as the browser-tab icon.
>
> **v10.16** — image tag `pulse_10_16` (includes v10.15 and earlier below).
> - **Fix: the "Get Pro" dialog was covered by the trial banner** (the banner sat above dialogs, drawers and the search palette), and
>   the dialog opened scrolled to its bottom. It now opens at the top, behind-the-dialog content is dimmed, and no dialog scrolls
>   away from its top to focus a field.
> - Measured on EKS: the Environments page (v10.15 change) went from 7.0 s to about 20-50 ms.
>
> **v10.15** — image tag `pulse_10_15` (includes v10.14 and earlier below).
> - **Environments page: 7.0 s -> fast.** The page also loads `/api/environments/discover` for the last 24 hours and waits for it;
>   that call scanned a whole day of spans and logs. It now reads the per-minute environment counts.
> - **Startup log says when the background fills are done.** Look for these lines in `kubectl -n observability logs nebulens-0`:
>   `rollups ready: span rollup`, `rollups ready: environment counts`, `rollups ready: Kubernetes resource registry`.
>   Until a line appears, the page it serves uses its older, slower query (never wrong numbers). On NFS this can take a while
>   the first time on a large database; later restarts are instant.
>
> **v10.14** — image tag `pulse_10_14` (includes v10.13 and earlier below).
> - **Services page: 36.5 s -> 0.1 s** (EKS + Postgres, 26 services, 3-hour window). It made two requests per service and each
>   health check scanned raw spans twice; one new call, `/api/services-summary`, returns every service's health score and trend
>   from the rollups (same scoring rules). Older servers and uncovered windows fall back to the per-service calls.
> - **Browser (RUM) is now "Website Monitoring"** ("Website" in the menu). With no website connected it explains the page and gives
>   both ways to connect one, with copy buttons: one line in the HTML, or injection at nginx / ingress with no code change.
> - **Fix:** the newest point on the Home and per-service charts read 0 during the first half of every minute.
>
> **v10.13** — image tag `pulse_10_13` (includes v10.12 and earlier below).
> - **Kubernetes, Environments and Traces pages are fast.** Measured on EKS + Postgres with 3.1M spans: Environments 27.9 s -> 9 ms,
>   Traces list 8.0 s -> 19 ms (errors-only 8.2 s -> 0.43 s), Kubernetes page 5.0 s -> 19 ms.
>   * Kubernetes reads a small registry of distinct resources (`resource_seen`, one row per service/namespace/pod/node/SDK), written at
>     ingest, instead of re-reading 20,000 rows of resource JSON per table on every call.
>   * Environments reads per-minute span and log counts per environment (`env_rollup`) and the registry for namespaces, instead of
>     four full scans of the window.
>   * The Traces list fetches the candidate traces' spans by index and aggregates them in code.
>   * Tables are created automatically. Existing data is filled in by background jobs on first start (the registry covers the last
>     24 h; the environment counts cover all history; about a minute at 3M spans). Until then each page uses its old query.
> - The Kubernetes namespace rows now say which signals are flowing (`spans · logs · metrics flowing`) instead of a capped row count.
>
> **v10.12** — image tag `pulse_10_12`. Complete package (adds the demo apps, load generator and EKS script) plus hardening.
> - **New: `DEMO.md`**: how to run, reset and remove a client demo (laptop, bare metal, AWS EKS). `demo/` (apps and a 22-service
>   simulated shop with deliberate faults, `demo/k8s-sim-platform.yaml`) and `scripts/eks.sh` are now in the package.
> - **Fixes found by a heavy-load test on EKS + Postgres (1.7M+ spans, 12 concurrent senders):**
>   * **Ingest deadlocks on Postgres.** Concurrent batches updated the same rollup rows in different orders and Postgres aborted one;
>     the 400 it returned made senders drop the batch. Rollup rows are now written in primary-key order, a transient database
>     error is retried, and persistent trouble returns a retryable **503** (bad payloads stay 400). SQLite was not affected.
>   * **Service map** no longer joins the newest minutes raw on every request (10 s+ at thousands of spans/s). It now trails live
>     traffic by about 2 minutes (`NEBULENS_EDGE_LAG_SECONDS`); set `NEBULENS_MAP_TAIL=1` for exact-to-the-second on small installs.
>   * **Insights** judges "went silent" from the rollup. Measured at ~1.7M spans, 8 concurrent clients, cache bypassed: map
>     9.9 s -> 0.09 s, insights 1.6 s -> 0.19 s, home 2.0 s -> 0.39 s, services ~0.09 s; rollup and raw spans reconcile exactly.
>   * Not yet improved: the Traces list (~1.5 s at that size).
> - **Security:** `scripts/eks.sh` no longer uses a shared default token; it generates one per cluster (kept in `.eks-token`, removed
>   by teardown) and prints it. The package contains no `enterprise/` (license/keygen) code and no credentials; `.gitignore` now excludes
>   local state files (`.eks-token`, `.eks-rds-state`, logs). VM install steps fixed (copy `integrations.py`; no paid module).
>
> **v10.11** — image tag `pulse_10_11`. **Upgrade from v10.8, v10.9 and v10.10.**
> - **Fixes `/api/services` not using the rollup** in v10.8–v10.10 (a patch hunk landed in the wrong place when the rollups were
>   ported onto v10.7, so the Services page, which also feeds Home totals, kept scanning raw spans). Home chart, Insights, Service
>   Map and the service timeseries were already on the rollups. New tests assert each fast path is the one taken.
>
> **v10.10** — image tag `pulse_10_10` (includes v10.9 and earlier below).
> - **Logs page redesigned for pod logs.** The volume bar is now at the bottom; the log entries get the space. Click a row
>   to expand it in place: full message with the exception line in red and stack frames dimmed, the trace, every attribute,
>   and where it ran (cluster / namespace / pod / container / node). Click a chip to filter to it. ERROR/FATAL rows have a
>   red stripe and tint; the pod name shows on the row. New buttons: *Errors only*, *Expand all*, *Collapse*. Open rows stay
>   open during live tail. *Details* still opens the side drawer.
> - `/api/logs` rows now include a small `k8s` object (the five keys above). The full resource blob is still not returned.
> - Tests: 166.
>
> **v10.9** — image tag `pulse_10_9` (includes v10.8 and earlier below).
> - SSO sessions now survive a restart: without `NEBULENS_SESSION_SECRET`, a generated secret is kept in a 0600 file beside the
>   SQLite database (`<db>.session-secret`). Set the env var explicitly when running more than one replica or on Postgres.
> - The command-palette search reads the `services_seen` / `metric_names_seen` registries and looks back 24h for traces,
>   instead of scanning whole tables.
> - Startup uses FastAPI lifespan (removes the `on_event` deprecation warning). Tests: 165.
>
> **v10.8** — image tag `pulse_10_8` (includes v10.7 and v10.6 below).
> - **Faster dashboards: per-minute rollups.** Services (RED + p50/p95/p99), the Home chart, Insights and the Service Map now
>   read small rollup tables (`span_rollup`, `edge_rollup`, `rollup_state`) instead of scanning every span in the window.
>   500k-span test: services 60m 3.4s -> 0.18s, home 33s -> 0.6s, insights 3.9s -> 0.3s, service map 4.2s -> ms.
>   Tables are created automatically. Existing spans are back-filled in the background (newest first, resumes after a
>   restart); until a window is covered, or for windows under 5 minutes, the old exact queries are used.
>   Percentiles are within ~3% of exact; short-window counts can be up to ~2% high (the first minute is included whole).
> - Map edges are added by the worker once spans are `NEBULENS_EDGE_LAG_SECONDS` (default 120) old so parents are stored.
> - `/api/promql/label/service|env/values` read the small `services_seen` registry; `/api/traces/{id}` is capped at 20,000 spans.
> - Chart: pod memory limit 1Gi -> 2Gi (request 1Gi). Large scans spill to disk when the working set exceeds memory.
> - Tests: 163 (SQLite). Postgres run not done: run with `NEBULENS_TEST_PG_URL` before deploying there.
>
> **v10.7** — image tag `pulse_10_7`, chart `0.3.1` (includes everything in v10.6 below).
> - **Logs page: room for the log lines.** Drag across the chart to zoom into a time window; the entries, patterns, groups,
>   service list, chart and CSV export all cover just that window. *Back* steps out one zoom, *Reset* returns to the page's
>   time range, and the window is kept in the URL. The chart can be hidden or made larger, the filter sidebar can be hidden,
>   and *Focus* hides the page header and banner. These choices are remembered in the browser.
> - **Logs page: problem services first.** The service list shows ERROR/FATAL counts in red next to the total and sorts by
>   errors (switchable to most records). Logs endpoints accept `start_ms` / `end_ms`.
> - Clusters has its own menu icon.
>
> **v10.6** — image tag `pulse_10_6`, chart `0.3.0`.
> - **New: one console for many clusters.** *Clusters* page (admin): add a cluster, get its own ingest token and the install
>   commands. Agent-only install: `helm upgrade --install nebulens-agent ./helm/nebulens -f helm/nebulens/values-agent.yaml`
>   (`server.enabled=false`, `collector.remote.*`). The console stores everything sent with a cluster's token under that
>   cluster, whatever the sender claims. The Kubernetes page has a cluster selector. New table `clusters` is created
>   automatically; no migration step.
> - **New: log and metric volume controls.** `NEBULENS_MIN_LOG_SEVERITY` / `NEBULENS_LOG_UNKNOWN_SEVERITY` (server),
>   `collector.logs.namespaces`, `collector.logs.minSeverity`, `collector.metrics.namespaces`, `collector.hostScrapers`
>   (chart). All default to the previous behaviour.
> - **New: `collector.clusterName`** stamps `k8s.cluster.name` on a cluster's telemetry (falls back to
>   `env.NEBULENS_CLUSTER_NAME`). The console also adds the cluster name to its own cluster's telemetry when it is missing.
> - **Fixes** the Kubernetes → Workloads tab (`parseHash is not defined`).
> - Upgrade: build and push `plasmacomputing/microai:pulse_10_7`, then
>   `helm -n observability upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set image.tag=pulse_10_7`.
>   If the upgrade fails with a webhook certificate error from the OpenTelemetry Operator, restart the operator deployment
>   after the upgrade, or run the upgrade with `--no-hooks`.
>
> **v10.4** = v10.3 + chart fix below (image tag stays `pulse_10_3`; v10.2 and earlier are superseded).
> **v10.3** — image tag `pulse_10_3`.
> - **Fixes** the Integrations / Kubernetes pages not scrolling (long Setup tab was clipped).
> - v10.2 contents below still apply.
>
> - **Fixes** `/api/metrics/names` timing out on large databases: now served from a small hourly registry
>   table (`metric_names_seen`, created automatically; no migration step, no wipe). 3M-row benchmark: 6.7s -> 9 ms.
>   Counts are per whole hour, so a 60-minute window spans the current and previous hour bucket. The table
>   fills as metrics arrive (about a minute with 60s scrapes); nothing is back-filled from the raw table.
> - **Includes** v10.1: Dockerfile copies `integrations.py` (pulse_10 crashed without it).
> - **Kubernetes wizard/integration corrected**: collector HTTP port is 4319 (4318 is NebuLens itself), removed an
>   invented namespace label, chart path is `./helm/nebulens`, per-workload instrumentation uses `scripts/instrument.sh`.
> - Tests: 136 SQLite / 135 Postgres 16 (+1 SQLite-only skipped).
>
> Upgrade: build `plasmacomputing/microai:pulse_10_3`, then
> `helm -n observability upgrade nebulens ./helm/nebulens --reset-then-reuse-values --set image.tag=pulse_10_3`
> then `kubectl -n observability delete pod nebulens-0` only if the rollout does not replace the pod by itself.
> The uid-1000 chown of `/data` is already done; nothing else to repeat.

# NebuLens v10 upgrade — Kubernetes monitoring, Dash0-style

**Deploy target:** `pulse_10` namespace `observability`.
No database wipe. No Helm value changes beyond the image tag.

## What's new in v10

**Kubernetes page gets Dash0's two superpowers:**

1. **Setup wizard with live progress.** The Kubernetes integration's Setup tab now shows four
   numbered steps (Install → Monitor a namespace → Instrument a workload → See traces).
   Each step goes green when NebuLens actually sees the telemetry it expects — no trust-me checkboxes,
   no "did you click yes?". The evidence line tells you what NebuLens saw ("3 nodes reporting",
   "2 instrumented workloads", "14 spans in the last hour").

2. **Namespaces tab.** Every namespace NebuLens has seen in the last hour, with:
   - service count
   - instrumented count + coverage %
   - signals flowing (spans / logs / metrics)
   - language chips (java, python, nodejs, etc.)
   - click → opens the Workloads tab filtered to that namespace.

3. **Workloads tab.** One row per `(service.name, k8s.namespace.name)`:
   - green dot = SDK/agent attached (telemetry.sdk.language present)
   - grey dot = sending data but not instrumented yet (the "what haven't I annotated?" list)
   - deployment name, pod count, node, SDK language + version
   - filter by namespace.

**New endpoints:**
- `GET /api/kubernetes/overview` — nodes, namespaces, workloads, instrumented count, language breakdown
- `GET /api/kubernetes/namespaces` — per-namespace coverage
- `GET /api/kubernetes/workloads?namespace=…` — per-workload status
- `GET /api/kubernetes/wizard` — the four onboarding step checks

**Nav:** A direct **Kubernetes** shortcut now sits under Explore (points at the integration).

## Design notes

Dash0 ships a Go operator with two CRDs (`Dash0OperatorConfiguration`, `Dash0Monitoring`). NebuLens
deliberately doesn't ship one — the existing `opentelemetry-operator` subchart already handles
annotation-driven agent injection, and writing a second operator would duplicate it. What NebuLens
adds instead is the **visibility layer**: you still use standard `instrumentation.opentelemetry.io/inject-*`
annotations, but NebuLens now reports back in real time which namespaces and workloads have been
reached and which haven't. That's the part Dash0 charges for.

## Deploy

On the build machine:

```bash
cd nebulens-v10
docker build -t plasmacomputing/microai:pulse_10 .
docker push plasmacomputing/microai:pulse_10
```

On a machine with cluster access:

```bash
# optional safety: snapshot values in case rollback is needed
helm -n observability get values nebulens > /tmp/nebulens.v9.values.yaml

helm -n observability upgrade nebulens ./nebulens-onprem \
  --reuse-values --set image.tag=pulse_10

kubectl -n observability rollout status sts/nebulens --timeout=120s
```

Verify in the UI: Kubernetes (sidebar) → Setup. Four steps, each green once the matching telemetry
arrives. If your Java agents have already been repointed at NebuLens's collector (from v5's advice),
you should see them show up under Workloads with `language: java`.

## Rollback

```bash
helm -n observability rollback nebulens
```

v10 adds no new tables and no new required env vars. The rollback restores pulse_5 cleanly.

## Tests

- 132 passed on SQLite
- 131 passed, 1 skipped on Postgres 16

## v10.4 addition — kubelet metrics on clusters where node names don't resolve
The collector scraped kubelets at `<node-name>:10250`; on bare metal where cluster DNS can't resolve node names
this failed every minute (`lookup <node>: no such host`) and no node/pod metrics arrived.
It now uses the node IP (`status.hostIP`, new env `K8S_NODE_IP`). Chart-only change (no image rebuild needed);
`helm upgrade` rolls the collector DaemonSet.
