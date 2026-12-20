#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 1-3. 샘플 앱을 클러스터에 배포하고 Prometheus 가 지표를 긁어 가게 한다. (1~2분 소요)
#
#   1) shop.yaml 의 이미지 자리표시(__IMAGE__)를 내 ECR 주소로 바꿔 적용
#      - 네임스페이스 shop, 설정(ConfigMap), order / payment / loadgen, ServiceMonitor
#   2) Grafana 에 RED 대시보드 등록
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster

IMAGE=$(app_image)

# 앱 설정(ConfigMap shop-config)은 실습 2, 3에서 바뀐다.
# 이 스크립트를 나중에 다시 실행해도 그 설정이 실습 1 상태로 되돌아가지 않도록, 이미 있으면 건드리지 않는다.
KEEP=""
if kubectl -n shop get configmap shop-config >/dev/null 2>&1; then
  KEEP=",app.kubernetes.io/component!=config"
  ok "앱 설정(shop-config)이 이미 있어 그대로 둡니다."
fi

step "order, payment 를 배포합니다. (이미지: $IMAGE)"
# 부하 발생기(loadgen)는 두 서비스가 준비된 뒤에 띄운다. 먼저 띄우면 준비가 덜 된 서비스로 요청이 가서 오류가 기록된다.
sed "s#__IMAGE__#$IMAGE#g" shop.yaml | kubectl apply -l "app.kubernetes.io/name!=loadgen$KEEP" -f -

step "파드가 준비될 때까지 기다립니다. (Java 앱이라 1분쯤 걸립니다)"
wait_rollout shop deploy/payment
wait_rollout shop deploy/order

step "부하 발생기 loadgen 을 배포합니다."
sed "s#__IMAGE__#$IMAGE#g" shop.yaml | kubectl apply -l "app.kubernetes.io/name=loadgen" -f -
wait_rollout shop deploy/loadgen
kubectl -n shop get pods -o wide

step "Grafana 에 'Shop / RED' 대시보드를 등록합니다."
kubectl apply -f dashboard-red.yaml

ok "배포 완료. 30초쯤 뒤부터 Prometheus 에 shop 지표가 보입니다."
