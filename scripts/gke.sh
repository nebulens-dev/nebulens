#!/usr/bin/env bash
# NebuLens GKE pipeline: build with Cloud Build, push to Artifact Registry, deploy to a temporary
# GKE cluster, smoke-test, tear down.
#
#   scripts/gke.sh deploy      build image, create cluster if missing, helm install
#   scripts/gke.sh test        run scripts/smoke.py against the deployment
#   scripts/gke.sh all         deploy + test
#   scripts/gke.sh teardown    delete the cluster and the GCP build/db resources (the VPC peering range is kept)
#
# Needs: gcloud, kubectl, helm, python. No local Docker (images are built in Cloud Build).
# Required env: GCP_PROJECT   the project to use (billing must be enabled)
# The UI is private by default (kubectl port-forward). PUBLIC_LB=1 puts it on a public load balancer over plain HTTP,
# which sends the API token unencrypted: use it for a throwaway test only.
# Optional env: GCP_REGION (us-central1)  GCP_ZONE (us-central1-a)  CLUSTER_NAME (nebulens-test)
#               IMAGE_TAG (git short sha)  NEBULENS_TOKEN  CLOUDSQL_IN_VPC (1 to provision private Cloud SQL Postgres)
set -euo pipefail

: "${GCP_PROJECT:?set GCP_PROJECT to the GCP project to use}"
REGION="${GCP_REGION:-us-central1}"
ZONE="${GCP_ZONE:-us-central1-a}"
NAME="${CLUSTER_NAME:-nebulens-test}"
NS=observability
REPO_NAME=nebulens
NETWORK=default
REGISTRY="$REGION-docker.pkg.dev/$GCP_PROJECT/$REPO_NAME"
REPO="$REGISTRY/nebulens"
# API token: use NEBULENS_TOKEN if given, else a random one that is generated once and kept in .gke-token (gitignored,
# removed by teardown) so `test` and later `deploy` runs reuse it. There is no shared default token.
if [ -n "${NEBULENS_TOKEN:-}" ]; then TOKEN="$NEBULENS_TOKEN"
elif [ -f .gke-token ]; then TOKEN="$(cat .gke-token)"
else TOKEN="$(python -c 'import secrets;print(secrets.token_hex(16))' 2>/dev/null || python3 -c 'import secrets;print(secrets.token_hex(16))')"; (umask 077; printf '%s' "$TOKEN" > .gke-token); fi
TAG="${IMAGE_TAG:-11.9.56}"   # a published ghcr.io/nebulens-dev/nebulens tag; the image is built upstream, not from local source
PY=""
for c in python3 python; do
  if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys' >/dev/null 2>&1; then PY="$c"; break; fi
done
[ -n "$PY" ] || { echo "missing tool: a working python" >&2; exit 1; }
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

say() { printf '\n=== %s ===\n' "$*"; }
need() { command -v "$1" >/dev/null || { echo "missing tool: $1" >&2; exit 1; }; }

lb_ip() { kubectl -n "$NS" get svc nebulens -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true; }

build_image() {
  say "Artifact Registry repository"
  gcloud artifacts repositories describe "$REPO_NAME" --location="$REGION" --project="$GCP_PROJECT" >/dev/null 2>&1 ||
    gcloud artifacts repositories create "$REPO_NAME" --repository-format=docker --location="$REGION" \
      --project="$GCP_PROJECT" >/dev/null

  say "Mirroring ghcr.io/nebulens-dev/nebulens:$TAG into Artifact Registry with Cloud Build (3-5 min)"
  local mtmp=".gke-mirror"; rm -rf "$mtmp"; mkdir -p "$mtmp"
  printf 'FROM ghcr.io/nebulens-dev/nebulens:%s\n' "$TAG" > "$mtmp/Dockerfile"
  gcloud builds submit "$mtmp" --tag "$REPO:$TAG" --project="$GCP_PROJECT" --region="$REGION"
  rm -rf "$mtmp"

  say "Building demo image"
  gcloud builds submit ./demo --tag "$REPO:demo" --project="$GCP_PROJECT" --region="$REGION"

  if [ -d test-apps/shop ] && [ "${SKIP_SHOP:-0}" != "1" ]; then
    say "Building shop demo images"
    bash test-apps/shop/build.sh
  fi
}

ensure_cluster() {
  say "GKE cluster $NAME (8-12 min if new)"
  if gcloud container clusters describe "$NAME" --zone "$ZONE" --project "$GCP_PROJECT" >/dev/null 2>&1; then
    echo "cluster exists, reusing"
  else
    gcloud container clusters create "$NAME" --project "$GCP_PROJECT" --zone "$ZONE" \
      --network "$NETWORK" --num-nodes 2 --machine-type e2-medium --disk-size 30 \
      --enable-ip-alias --no-enable-autorepair --release-channel regular >/dev/null
  fi
  # never operate on any cluster other than the one this pipeline owns
  # always refetch credentials: an old cluster with the same name leaves a stale kubeconfig entry behind
  gcloud container clusters get-credentials "$NAME" --zone "$ZONE" --project "$GCP_PROJECT" >/dev/null
  local i
  for i in $(seq 1 30); do kubectl get nodes >/dev/null 2>&1 && break; echo "  waiting for the GKE API endpoint to resolve ($i/30)"; sleep 10; done
  kubectl get nodes
}

# Create a Cloud SQL Postgres instance reachable only over the cluster's VPC (private IP) and
# export SUPABASE_DB_URL so deploy_app wires NebuLens to it. The one-time VPC peering range for
# Google-managed services is created if missing and left in place on teardown (shared, no extra cost).
SQL_STATE="$ROOT/.gke-sql-state"
ensure_cloudsql() {
  need gcloud; need python
  say "Private services access (VPC peering for Cloud SQL)"
  gcloud services enable servicenetworking.googleapis.com --project "$GCP_PROJECT" >/dev/null
  if ! gcloud compute addresses describe google-managed-services-default --global --project "$GCP_PROJECT" >/dev/null 2>&1; then
    gcloud compute addresses create google-managed-services-default --global --purpose=VPC_PEERING \
      --prefix-length=16 --network="$NETWORK" --project "$GCP_PROJECT" >/dev/null
  fi
  gcloud services vpc-peerings connect --service=servicenetworking.googleapis.com \
    --ranges=google-managed-services-default --network="$NETWORK" --project "$GCP_PROJECT" >/dev/null 2>&1 || true

  say "Cloud SQL Postgres (${SQL_TIER:-db-f1-micro}, private IP)"
  local rid pw
  rid="$NAME-db"
  if gcloud sql instances describe "$rid" --project "$GCP_PROJECT" >/dev/null 2>&1; then
    echo "  reusing existing $rid — need its password"
    : "${SQL_PASSWORD:?existing Cloud SQL instance found; set SQL_PASSWORD to reuse it, or teardown first}"
    pw="$SQL_PASSWORD"
  else
    pw="$("$PY" -c 'import secrets,string;print("".join(secrets.choice(string.ascii_letters+string.digits) for _ in range(24)))')"
    gcloud sql instances create "$rid" --project "$GCP_PROJECT" --database-version=POSTGRES_15 \
      --tier="${SQL_TIER:-db-f1-micro}" --region="$REGION" --network="$NETWORK" --no-assign-ip \
      --storage-size=20 --storage-auto-increase --availability-type=zonal >/dev/null
    gcloud sql users set-password postgres --instance="$rid" --password="$pw" --project "$GCP_PROJECT" >/dev/null
  fi
  { echo "SQL_ID=$rid"; echo "SQL_PASSWORD=$pw"; } > "$SQL_STATE"
  local ip
  ip="$(gcloud sql instances describe "$rid" --project "$GCP_PROJECT" --format='value(ipAddresses[0].ipAddress)')"
  export SUPABASE_DB_URL="postgresql://postgres:${pw}@${ip}:5432/postgres"
  echo "  Cloud SQL ready (private) at $ip on network $NETWORK"
}

teardown_cloudsql() {
  [ -f "$SQL_STATE" ] || return 0
  # shellcheck disable=SC1090
  source "$SQL_STATE"
  say "Deleting Cloud SQL ${SQL_ID:-}"
  gcloud sql instances delete "$SQL_ID" --project "$GCP_PROJECT" --quiet >/dev/null 2>&1 || true
  rm -f "$SQL_STATE"
}

deploy_app() {
  local dbargs
  if [ -n "${SUPABASE_DB_URL:-}" ]; then
    say "Database secret (Postgres backend)"
    kubectl create namespace "$NS" >/dev/null 2>&1 || true
    kubectl -n "$NS" delete secret nebulens-db >/dev/null 2>&1 || true
    kubectl -n "$NS" create secret generic nebulens-db --from-literal=database-url="$SUPABASE_DB_URL" >/dev/null
    dbargs="--set postgres.enabled=true --set postgres.existingSecret=nebulens-db --set persistence.enabled=false"
  else
    say "SQLite-on-PD backend (no Postgres URL given)"
    dbargs="--set postgres.enabled=false --set persistence.enabled=true"
  fi

  say "Helm deploy"
  helm lint ./helm/nebulens
  helm upgrade --install nebulens ./helm/nebulens -n "$NS" --create-namespace \
    -f ./helm/nebulens/values-gke.yaml \
    --set image.repository="$REPO" --set-string image.tag="$TAG" --set image.pullPolicy=Always \
    $dbargs \
    --set service.type="$([ "${PUBLIC_LB:-0}" = 1 ] && echo LoadBalancer || echo ClusterIP)" \
    --set ingress.enabled=false \
    --set auth.token="$TOKEN" \
    --set-string env.NEBULENS_CACHE_TTL=45 \
    --set-string env.NEBULENS_RETENTION_HOURS="${RETENTION_HOURS:-6}" \
    --wait --timeout 8m
  kubectl -n "$NS" rollout status statefulset/nebulens --timeout=300s

  say "Demo apps"
  sed -e "s#nebulens-demo:local#$REPO:demo#" -e 's#IfNotPresent#Always#' ./demo/k8s-demo.yaml | kubectl apply -f -
  for d in backend frontend loadgen; do kubectl -n demo rollout status "deploy/$d" --timeout=300s; done
  [ -d ./test-apps/shop/k8s ] && kubectl apply -f ./test-apps/shop/k8s/ >/dev/null 2>&1 || true

  if [ "${PUBLIC_LB:-0}" != 1 ]; then
    echo "Open the UI:  kubectl -n $NS port-forward pod/nebulens-0 4318:4318   then http://localhost:4318"
    echo "API token is in .gke-token (or the NEBULENS_TOKEN you supplied)."
    return 0
  fi
  say "Waiting for load balancer"
  local lb=""
  for _ in $(seq 1 60); do lb="$(lb_ip)"; [ -n "$lb" ] && break; sleep 10; done
  [ -n "$lb" ] || { echo "load balancer never appeared" >&2; exit 1; }
  echo "UI (LB IP): http://$lb:4318"
  echo "API token: $TOKEN   ($( [ -f .gke-token ] && echo 'also saved in .gke-token' || echo 'as you supplied it' ); send it as  Authorization: Bearer <token>)"
}

run_tests() {
  need kubectl
  gcloud container clusters get-credentials "$NAME" --zone "$ZONE" --project "$GCP_PROJECT" >/dev/null
  local url lb
  if [ "${PUBLIC_LB:-0}" = 1 ]; then
    lb="$(lb_ip)"
    [ -n "$lb" ] || { echo "no load balancer found for $NAME; run deploy first" >&2; exit 1; }
    url="http://$lb:4318"
  else
    kubectl -n "$NS" port-forward pod/nebulens-0 14318:4318 >/dev/null 2>&1 &
    PF_PID=$!
    trap 'kill "$PF_PID" 2>/dev/null || true' EXIT
    url="http://127.0.0.1:14318"
  fi
  say "Waiting for $url to answer"
  for _ in $(seq 1 60); do
    curl -fsS -m 5 "$url/healthz" >/dev/null 2>&1 && break
    sleep 10
  done
  say "Smoke test"
  "$PY" scripts/smoke.py "$url" --token "$TOKEN"
}

teardown() {
  teardown_cloudsql
  say "Removing load balancer service"
  if gcloud container clusters get-credentials "$NAME" --zone "$ZONE" --project "$GCP_PROJECT" >/dev/null 2>&1; then
    kubectl -n "$NS" delete svc nebulens --ignore-not-found --timeout=180s || true
  fi
  say "Deleting GKE cluster $NAME (3-5 min)"
  gcloud container clusters delete "$NAME" --zone "$ZONE" --project "$GCP_PROJECT" --quiet || true
  say "Deleting Artifact Registry repo $REPO_NAME"
  gcloud artifacts repositories delete "$REPO_NAME" --location="$REGION" --project="$GCP_PROJECT" --quiet >/dev/null 2>&1 || true
  rm -f .gke-token
  echo "Torn down. The VPC peering range for Cloud SQL (if created) was left in place — shared, no extra cost."
}

for t in gcloud "$PY"; do need "$t"; done
case "${1:-}" in
  deploy)   for t in kubectl helm; do need "$t"; done; [ "${SKIP_BUILD:-0}" = 1 ] || build_image; ensure_cluster; [ "${CLOUDSQL_IN_VPC:-0}" = 1 ] && ensure_cloudsql; deploy_app ;;
  test)     run_tests ;;
  all)      for t in kubectl helm; do need "$t"; done; [ "${SKIP_BUILD:-0}" = 1 ] || build_image; ensure_cluster; [ "${CLOUDSQL_IN_VPC:-0}" = 1 ] && ensure_cloudsql; deploy_app; run_tests ;;
  sql)      need kubectl; ensure_cloudsql; echo "SUPABASE_DB_URL set for this shell only" ;;
  teardown) teardown ;;
  *) echo "usage: $0 {deploy|test|all|sql|teardown}  (set CLOUDSQL_IN_VPC=1 for a private Cloud SQL backend)" >&2; exit 2 ;;
esac
