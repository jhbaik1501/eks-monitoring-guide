#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 2-2. 앱의 트레이스 전송을 켠다. (1분 소요)
#
#   1) shop-config.yaml 적용 : 샘플링 비율 100%, 전송 주소 = OpenTelemetry Collector
#   2) 앱 재시작 (Spring Boot 는 시작할 때 설정 파일을 읽는다)
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster

step "앱 설정(ConfigMap shop-config)을 바꿉니다."
kubectl apply -f shop-config.yaml

step "바뀐 설정을 읽도록 앱을 다시 시작합니다."
kubectl -n shop rollout restart deploy/payment deploy/order deploy/loadgen
wait_rollout shop deploy/payment
wait_rollout shop deploy/order
wait_rollout shop deploy/loadgen
kubectl -n shop get pods

ok "완료. 1분쯤 뒤 Grafana > Explore > Tempo 에서 트레이스를 검색해 보세요."
