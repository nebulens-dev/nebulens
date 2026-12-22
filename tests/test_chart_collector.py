"""The bundled collector writes telemetry, so it must carry the ingest token (never the admin token) and mount the node's
/var/log only when it reads container logs. Renders the chart with `helm template`; skipped where helm is missing.

    python -m pytest tests/test_chart_collector.py -q
"""
import pathlib, shutil, subprocess
import pytest
yaml = pytest.importorskip("yaml")

CHART = pathlib.Path(__file__).resolve().parent.parent / "helm" / "nebulens"
pytestmark = pytest.mark.skipif(not shutil.which("helm"), reason="helm not installed")
ADMIN, INGEST = "admin-token-" + "a" * 32, "ingest-token-" + "b" * 32


def render(*sets):
    cmd = ["helm", "template", "nb", str(CHART), "-n", "observability"]
    for s in sets:
        cmd += ["--set", s]
    out = subprocess.run(cmd, capture_output=True, text=True)
    assert out.returncode == 0, out.stderr
    return [d for d in yaml.safe_load_all(out.stdout) if d]


def pick(docs, kind, suffix):
    return next(d for d in docs if d["kind"] == kind and d["metadata"]["name"].endswith(suffix))


def token_ref(workload):
    env = {e["name"]: e for e in workload["spec"]["template"]["spec"]["containers"][0].get("env", [])}
    return env["NEBULENS_TOKEN"]["valueFrom"]["secretKeyRef"]


def secret_values(docs):
    return pick(docs, "Secret", "-auth")["stringData"]


def both(docs):
    return (pick(docs, "DaemonSet", "-collector"), pick(docs, "Deployment", "-cluster-collector"))


def test_collector_uses_the_ingest_token_when_there_is_one():
    docs = render(f"auth.token={ADMIN}", f"auth.ingestToken={INGEST}")
    for w in both(docs):
        ref = token_ref(w)
        assert ref["key"] == "ingestToken" and ref["name"].endswith("-auth"), ref
    assert secret_values(docs)["token"] == ADMIN and secret_values(docs)["ingestToken"] == INGEST


def test_collector_falls_back_to_the_admin_token_only_when_asked_to():
    docs = render(f"auth.token={ADMIN}", "auth.generateIngestToken=false")
    for w in both(docs):
        assert token_ref(w)["key"] == "token"
    assert "ingestToken" not in secret_values(docs)


def server_env(docs):
    sts = pick(docs, "StatefulSet", "nebulens")
    return {e["name"]: e for e in sts["spec"]["template"]["spec"]["containers"][0].get("env", [])}


def test_an_ingest_only_token_is_made_when_none_is_given():
    """With only auth.token the collectors used to hold the admin token. Now the chart makes an ingest-only token."""
    docs = render(f"auth.token={ADMIN}")
    sec = secret_values(docs)
    assert sec["token"] == ADMIN and len(sec["ingestToken"]) >= 32 and sec["ingestToken"] != ADMIN
    for w in both(docs):
        ref = token_ref(w)
        assert ref["key"] == "ingestToken" and ref["name"].endswith("-auth"), ref
        assert ADMIN not in yaml.safe_dump(w)
    ref = server_env(docs)["NEBULENS_INGEST_TOKEN"]["valueFrom"]["secretKeyRef"]       # the server accepts it on /v1/*
    assert ref["key"] == "ingestToken" and ref["name"].endswith("-auth")


def test_a_given_ingest_token_is_used_as_it_is():
    docs = render(f"auth.token={ADMIN}", f"auth.ingestToken={INGEST}")
    assert secret_values(docs)["ingestToken"] == INGEST


def test_an_existing_secret_install_is_left_alone():
    docs = render("auth.existingSecret=my-tokens")
    assert not [d for d in docs if d["kind"] == "Secret" and d["metadata"]["name"].endswith("-auth")]
    for w in both(docs):
        assert token_ref(w) == {"name": "my-tokens", "key": "token"}
    assert server_env(docs)["NEBULENS_INGEST_TOKEN"]["valueFrom"]["secretKeyRef"]["name"] == "my-tokens"


def test_no_ingest_token_is_made_without_any_auth():
    docs = render("auth.allowNoAuth=true")
    assert not [d for d in docs if d["kind"] == "Secret" and d["metadata"]["name"].endswith("-auth")]
    assert "NEBULENS_INGEST_TOKEN" not in server_env(docs)


def test_the_kubelet_receiver_collects_volume_metrics():
    """Without the volume group there is no k8s.volume.available/capacity/inodes*, and Capacity > Storage stays empty."""
    cfg = yaml.safe_load(pick(render(f"auth.token={ADMIN}"), "ConfigMap", "-collector")["data"]["config.yaml"])
    assert cfg["receivers"]["kubeletstats"]["metric_groups"] == ["container", "pod", "node", "volume"]
    off = yaml.safe_load(pick(render(f"auth.token={ADMIN}", "collector.volumeMetrics=false"), "ConfigMap", "-collector")["data"]["config.yaml"])
    assert "metric_groups" not in off["receivers"]["kubeletstats"]


def test_ingest_token_alone_is_enough_to_send():
    docs = render(f"auth.ingestToken={INGEST}", "auth.allowNoAuth=true")
    for w in both(docs):
        assert token_ref(w)["key"] == "ingestToken"
    cm = yaml.safe_load(pick(docs, "ConfigMap", "-collector")["data"]["config.yaml"])
    assert cm["exporters"]["otlphttp/nebulens"]["headers"]["Authorization"] == "Bearer ${env:NEBULENS_TOKEN}"


def test_existing_secret_uses_its_ingest_key_when_told_it_has_one():
    plain = render("auth.existingSecret=my-tokens")
    for w in both(plain):
        assert token_ref(w) == {"name": "my-tokens", "key": "token"}          # nothing says the ingest key exists: unchanged
    ingest = render("auth.existingSecret=my-tokens", "auth.existingSecretHasIngestKey=true", "auth.existingSecretIngestKey=ing")
    for w in both(ingest):
        assert token_ref(w) == {"name": "my-tokens", "key": "ing"}
    cm = yaml.safe_load(pick(ingest, "ConfigMap", "-collector")["data"]["config.yaml"])
    assert "headers" in cm["exporters"]["otlphttp/nebulens"]                 # the header used to be left out for an existingSecret


def test_the_admin_token_value_never_reaches_a_collector_object():
    docs = render(f"auth.token={ADMIN}", f"auth.ingestToken={INGEST}")
    for d in docs:
        if d["metadata"]["name"].endswith("collector") or d["metadata"]["name"].endswith("cluster-collector"):
            assert ADMIN not in yaml.safe_dump(d)


def host_paths(ds):
    return [v for v in ds["spec"]["template"]["spec"].get("volumes", []) if "hostPath" in v]


def test_var_log_is_mounted_by_default_because_logs_are_collected():
    docs = render(f"auth.token={ADMIN}")
    ds = pick(docs, "DaemonSet", "-collector")
    assert [v["hostPath"]["path"] for v in host_paths(ds)] == ["/var/log"]
    cfg = yaml.safe_load(pick(docs, "ConfigMap", "-collector")["data"]["config.yaml"])
    assert "filelog" in cfg["receivers"] and "filelog" in cfg["service"]["pipelines"]["logs"]["receivers"]


def test_no_host_mount_when_container_logs_are_off():
    docs = render(f"auth.token={ADMIN}", "collector.logs.enabled=false")
    ds = pick(docs, "DaemonSet", "-collector")
    assert not host_paths(ds)
    c = ds["spec"]["template"]["spec"]["containers"][0]
    assert all(m["name"] != "varlog" for m in c["volumeMounts"])
    cfg = yaml.safe_load(pick(docs, "ConfigMap", "-collector")["data"]["config.yaml"])
    assert "filelog" not in cfg["receivers"] and cfg["service"]["pipelines"]["logs"]["receivers"] == ["otlp"]
    assert "otlp" in cfg["service"]["pipelines"]["traces"]["receivers"]       # everything else is untouched


@pytest.mark.parametrize("overlay", sorted(p.name for p in CHART.glob("values-*.yaml")))
def test_every_overlay_still_renders(overlay):
    out = subprocess.run(["helm", "template", "nb", str(CHART), "-n", "observability", "-f", str(CHART / overlay),
                          "--set", f"auth.token={ADMIN}"], capture_output=True, text=True)
    assert out.returncode == 0, out.stderr


def host_scrapers(*sets):
    docs = render(f"auth.token={ADMIN}", *sets)
    cfg = yaml.safe_load(pick(docs, "ConfigMap", "-collector")["data"]["config.yaml"])
    return cfg["receivers"]["hostmetrics"]["scrapers"]


def test_host_filesystem_utilization_is_collected_so_the_host_dashboard_and_disk_alert_get_data():
    fs = host_scrapers()["filesystem"]
    assert fs["metrics"]["system.filesystem.utilization"] == {"enabled": True}
    assert host_scrapers("collector.hostUtilization=false")["filesystem"] == {}      # the documented way to save the series


def test_agent_only_mode_does_not_point_at_a_secret_it_does_not_render():
    docs = render(f"auth.token={ADMIN}", "server.enabled=false")
    assert not [d for d in docs if d["kind"] == "Secret" and d["metadata"]["name"].endswith("-auth")]
    for w in both(docs):
        assert token_ref(w)["key"] != "ingestToken"


# ---- 11.9.67: fixes from the Pro GKE QA run -------------------------------------------------------------------------

def instrumentation_logs_exporter(*sets):
    docs = render(f"auth.token={ADMIN}", "opentelemetry-operator.enabled=true", *sets)
    env = pick(docs, "Instrumentation", "nebulens")["spec"]["env"]
    return next(e["value"] for e in env if e["name"] == "OTEL_LOGS_EXPORTER")


def test_injected_apps_do_not_send_logs_over_otlp_while_the_collector_already_reads_the_log_files():
    assert instrumentation_logs_exporter() == "none"                                  # file logs on: one copy only
    assert instrumentation_logs_exporter("collector.logs.enabled=false") == "otlp"    # no file reader: OTLP is the only path
    assert instrumentation_logs_exporter("collector.enabled=false") == "otlp"
    assert instrumentation_logs_exporter("autoInstrumentation.logsExporter=otlp") == "otlp"   # explicit choice wins


def server_policy(*sets):
    docs = render(f"auth.token={ADMIN}", "networkPolicy.enabled=true", *sets)
    return next(d for d in docs if d["kind"] == "NetworkPolicy" and not d["metadata"]["name"].endswith("-collector"))


def test_allow_external_opens_only_the_server_policy_for_a_load_balancer():
    assert not any("ipBlock" in p for p in server_policy()["spec"]["ingress"][0]["from"])
    assert {"ipBlock": {"cidr": "0.0.0.0/0"}} in server_policy("networkPolicy.allowExternal=true")["spec"]["ingress"][0]["from"]
    docs = render(f"auth.token={ADMIN}", "networkPolicy.enabled=true", "networkPolicy.collector=true",
                  "networkPolicy.allowExternal=true")
    coll = next(d for d in docs if d["kind"] == "NetworkPolicy" and d["metadata"]["name"].endswith("-collector"))
    assert not any("ipBlock" in p for p in coll["spec"]["ingress"][0]["from"])        # in-cluster senders stay restricted


def test_server_pod_priority_class_is_opt_in():
    docs = render(f"auth.token={ADMIN}")
    assert not [d for d in docs if d["kind"] == "PriorityClass"]
    assert "priorityClassName" not in pick(docs, "StatefulSet", "nebulens")["spec"]["template"]["spec"]
    docs = render(f"auth.token={ADMIN}", "priorityClass.create=true")
    pc = next(d for d in docs if d["kind"] == "PriorityClass")
    assert pick(docs, "StatefulSet", "nebulens")["spec"]["template"]["spec"]["priorityClassName"] == pc["metadata"]["name"]
    docs = render(f"auth.token={ADMIN}", "priorityClass.create=true", "priorityClassName=my-class")   # an existing class wins
    assert not [d for d in docs if d["kind"] == "PriorityClass"]
    assert pick(docs, "StatefulSet", "nebulens")["spec"]["template"]["spec"]["priorityClassName"] == "my-class"


def test_priority_class_survives_values_from_an_older_release_that_lack_the_new_keys():
    # `helm upgrade --reuse-values` keeps the old release's values, which have no priorityClass map at all
    docs = render(f"auth.token={ADMIN}", "priorityClass=null")
    assert "priorityClassName" not in pick(docs, "StatefulSet", "nebulens")["spec"]["template"]["spec"]
    docs = render(f"auth.token={ADMIN}", "priorityClass.create=true", "priorityClass.value=null")
    assert next(d for d in docs if d["kind"] == "PriorityClass")["value"] == 100000   # not 0, which would change nothing
