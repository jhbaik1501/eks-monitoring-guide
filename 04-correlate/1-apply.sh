#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 4. Grafana 데이터소스에 연결 설정을 넣는다. (10~20초 소요)
#
#   grafana-datasources.yaml 을 적용하면 Grafana 의 사이드카가 변경을 감지해
#   Loki / Tempo 데이터소스 설정을 다시 읽는다. Grafana 를 재시작하지 않는다.
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster

step "데이터소스 연결 설정을 적용합니다."
kubectl apply -f grafana-datasources.yaml

step "Grafana 가 설정을 다시 읽을 때까지 기다립니다. (최대 1분)"
for i in $(seq 1 12); do
  if kubectl -n monitoring logs deploy/prometheus-stack-grafana -c grafana-sc-datasources --since=90s 2>/dev/null \
       | grep "lab-datasources" >/dev/null; then
    break
  fi
  sleep 5
done
sleep 5

ok "적용 완료. Grafana 화면을 새로 고침(F5)한 뒤 실습을 진행하세요."
