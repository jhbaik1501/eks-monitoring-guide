#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 6. payment 서비스의 "새 버전(v1.1)" 을 배포한다. 이 버전에는 결함이 하나 들어 있다.
#
#   사용법:  ./inject.sh          결함 세 가지 가운데 하나를 무작위로 고른다
#            ./inject.sh a|b|c    (강사용) 결함을 직접 지정한다
#
#   ※ 이 파일의 아래쪽을 읽으면 답이 보입니다. 실습이 끝날 때까지 읽지 마세요.
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
need_cluster

SCENARIO="${1:-}"
if [ -z "$SCENARIO" ]; then
  SCENARIO=$(printf 'a\nb\nc\n' | shuf -n 1)
fi

case "$SCENARIO" in
  a) FAULT="FAULT_LATENCY_MS=1500 FAULT_LATENCY_RATE=0.5" ;;
  b) FAULT="FAULT_ERROR_RATE=1.0 FAULT_ERROR_METHOD=bank" ;;
  c) FAULT="FAULT_CPU_MS=800 FAULT_CPU_RATE=0.4" ;;
  *) fail "시나리오는 a, b, c 중 하나여야 합니다." ;;
esac

step "payment v1.1 을 배포합니다. (1분)"
# 이전에 넣은 결함은 지우고, 고른 결함 하나만 넣는다.
# shellcheck disable=SC2086
deploy_payment 1.1 $FAULT

echo "$SCENARIO" > "$HOME/.gameday-scenario"

echo
echo "    payment v1.1 배포가 끝났습니다.  ($(TZ=Asia/Seoul date '+%H:%M:%S') KST)"
echo
echo "    이제 관측 도구만으로 다음을 찾아 보세요."
echo "      1) 무엇이 나빠졌는가        (알람, SLO 대시보드)"
echo "      2) 언제부터인가             (메트릭)"
echo "      3) 어디에서인가             (트레이스)"
echo "      4) 모든 요청인가, 일부인가  (결제 수단별로 나눠 보기)"
echo "      5) 왜인가                   (로그, 자원 지표)"
echo
echo "    규칙: kubectl describe / get -o yaml 로 배포 설정을 들여다보지 않습니다."
echo "    다 찾았으면 ./answer.sh 로 답을 확인하고 ./reset.sh 로 되돌립니다."
