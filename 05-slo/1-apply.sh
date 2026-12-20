#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 5. SLO 규칙과 대시보드를 등록한다. (1분 소요)
#
#   1) slo-rules.yaml     : SLI 기록 규칙 + 소진 속도 알람 (PrometheusRule)
#   2) dashboard-slo.yaml : Grafana 'Shop / SLO' 대시보드
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster

step "SLO 규칙을 등록합니다."
kubectl apply -f slo-rules.yaml

step "SLO 대시보드를 등록합니다."
kubectl apply -f dashboard-slo.yaml

step "Prometheus 가 규칙을 읽을 때까지 기다립니다. (최대 2분)"
RULES_URL="/api/v1/namespaces/monitoring/services/prometheus-stack-kube-prom-prometheus:9090/proxy/api/v1/rules?type=alert"
COUNT=0
for i in $(seq 1 24); do
  COUNT=$( (kubectl get --raw "$RULES_URL" 2>/dev/null || true) | (grep -o "ShopOrder[A-Za-z]*BurnRateHigh" || true) | sort -u | wc -l)
  [ "$COUNT" -ge 2 ] && break
  sleep 5
done
if [ "$COUNT" -ge 2 ]; then
  ok "알람 규칙 2개가 등록되었습니다."
else
  echo "    [주의] 아직 규칙이 보이지 않습니다. 1분 뒤 Prometheus 의 Alerts 화면을 새로 고침해 보세요."
fi

ok "완료. Prometheus 의 Alerts 화면과 Grafana 의 'Shop / SLO' 대시보드를 확인하세요."
