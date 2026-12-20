#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 3. 로그 정규화 설정을 OpenTelemetry Collector 에 적용한다. (1분 소요)
#
#   otel-collector-values.yaml (transform/normalize 프로세서 추가) 로 Helm 릴리스를 갱신한다.
#   설정이 바뀌면 Collector 파드가 노드마다 하나씩 차례로 다시 뜬다.
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster
add_helm_repos

step "정규화 설정을 적용합니다."
helm upgrade --install otel-collector open-telemetry/opentelemetry-collector \
  --version "$OTELCOL_CHART_VERSION" \
  --namespace monitoring \
  -f otel-collector-values.yaml \
  --wait --timeout 10m >/dev/null
ok "Helm 릴리스 otel-collector 를 갱신했습니다."

wait_rollout monitoring daemonset/otel-collector-agent
kubectl -n monitoring get pods -l app.kubernetes.io/name=opentelemetry-collector

step "Collector 가 새 설정으로 문제없이 떴는지 확인합니다."
sleep 10
# Collector 의 로그는 "시각<탭>수준<탭>..." 형식이다. 수준이 error 인 줄만 센다.
ERRORS=$( (kubectl -n monitoring logs daemonset/otel-collector-agent --tail=300 2>/dev/null || true) | awk -F'\t' '$2 == "error"' | wc -l)
if [ "$ERRORS" -gt 0 ]; then
  echo "    [주의] Collector 로그에 오류가 $ERRORS 줄 있습니다. 아래 명령으로 확인하세요."
  echo "           kubectl -n monitoring logs daemonset/otel-collector-agent --tail=50"
else
  ok "오류 없음"
fi

ok "적용 완료. 지금부터 들어오는 로그가 공통 스키마로 저장됩니다. (이미 저장된 로그는 바뀌지 않습니다)"
