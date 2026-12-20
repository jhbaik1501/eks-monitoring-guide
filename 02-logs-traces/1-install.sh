#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 2-1. 로그·트레이스 수집 파이프라인 설치 (1~2분 소요)
#
#   1) Loki   : 로그 저장소
#   2) Tempo  : 트레이스 저장소
#   3) OpenTelemetry Collector : 로그 파일과 트레이스를 모아 Loki / Tempo 로 전달
#   4) Grafana 에 Loki, Tempo 데이터소스 등록
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster
add_helm_repos

step "Loki $LOKI_CHART_VERSION 을 설치합니다. (1분)"
helm upgrade --install loki grafana-community/loki \
  --version "$LOKI_CHART_VERSION" \
  --namespace monitoring \
  -f loki-values.yaml \
  --wait --timeout 10m >/dev/null

step "Tempo $TEMPO_CHART_VERSION 을 설치합니다. (30초)"
helm upgrade --install tempo grafana-community/tempo \
  --version "$TEMPO_CHART_VERSION" \
  --namespace monitoring \
  -f tempo-values.yaml \
  --wait --timeout 10m >/dev/null

step "OpenTelemetry Collector $OTELCOL_CHART_VERSION 을 설치합니다. (30초)"
helm upgrade --install otel-collector open-telemetry/opentelemetry-collector \
  --version "$OTELCOL_CHART_VERSION" \
  --namespace monitoring \
  -f otel-collector-values.yaml \
  --wait --timeout 10m >/dev/null

step "Grafana 에 Loki, Tempo 데이터소스를 등록합니다."
kubectl apply -f grafana-datasources.yaml

step "파드 상태"
kubectl -n monitoring get pods -l 'app.kubernetes.io/name in (loki,tempo,opentelemetry-collector)' -o wide

ok "설치 완료. Grafana 의 Connections > Data sources 에 Loki 와 Tempo 가 보이면 됩니다. (반영까지 최대 1분)"
