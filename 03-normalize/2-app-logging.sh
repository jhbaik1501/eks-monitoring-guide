#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 3. 앱(Spring Boot)의 로그 설정을 바꾼다. (1~2분 소요)
#
#   사용법:  ./2-app-logging.sh debug   로그 레벨을 DEBUG 로 낮춘다        (shop-config-debug.yaml)
#            ./2-app-logging.sh json    INFO 로 되돌리고 JSON 로그로 통일한다 (shop-config-json.yaml)
#            ./2-app-logging.sh text    실습 2 상태로 되돌린다              (../02-logs-traces/shop-config.yaml)
#
#   설정 파일(ConfigMap)을 바꾼 뒤 앱을 다시 시작한다.
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster

case "${1:-}" in
  debug) FILE=shop-config-debug.yaml;             DESC="로그 레벨 DEBUG" ;;
  json)  FILE=shop-config-json.yaml;              DESC="로그 레벨 INFO + 모든 서비스가 JSON 로그" ;;
  text)  FILE=../02-logs-traces/shop-config.yaml; DESC="로그 레벨 INFO + order 는 글자 형식 로그 (실습 2 상태)" ;;
  *)     fail "사용법: ./2-app-logging.sh debug | json | text" ;;
esac

step "앱 설정을 바꿉니다: $DESC"
kubectl apply -f "$FILE"

step "바뀐 설정을 읽도록 앱을 다시 시작합니다."
kubectl -n shop rollout restart deploy/payment deploy/order deploy/loadgen
wait_rollout shop deploy/payment
wait_rollout shop deploy/order
wait_rollout shop deploy/loadgen

step "order 가 지금 출력하는 로그 (최근 3줄)"
kubectl -n shop logs deploy/order --tail=3

ok "완료: $DESC"
