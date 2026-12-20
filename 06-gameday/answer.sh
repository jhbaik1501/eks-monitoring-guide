#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 6. 방금 주입된 결함이 무엇이었는지 알려 준다. (조사를 마친 뒤에 실행)
# ---------------------------------------------------------------------------
FILE="$HOME/.gameday-scenario"
if [ ! -f "$FILE" ]; then
  echo "주입된 결함이 없습니다. 먼저 ./inject.sh 를 실행하세요."
  exit 0
fi

case "$(cat "$FILE")" in
  a)
    cat <<'EOF'
[시나리오 A] 외부 PG 응답 지연
  - 결함 : payment 가 호출하는 PG 가 요청의 절반에서 1.5초씩 늦게 응답한다.
  - 알람 : ShopOrderLatencyBurnRateHigh (지연 SLO)
  - 메트릭: 응답 시간 p95 가 0.1초 -> 1.8초로 상승. 오류 비율은 그대로. CPU 도 그대로.
  - 트레이스: 느린 트레이스를 열면 시간이 payment 의 "pg.approve" 스팬 안에서 쓰였다.
  - 범위 : 결제 수단과 무관하게 모든 결제 수단에서 느리다.
  - 로그 : payment 에 WARN "pg response slow" 가 찍힌다 (pg_elapsed_ms=1500).
  - 결론 : payment 자체가 아니라 그 뒤의 외부 의존성(PG)이 느려졌다.
EOF
    ;;
  b)
    cat <<'EOF'
[시나리오 B] 특정 결제 수단만 실패
  - 결함 : 결제 수단이 bank(계좌 이체)인 요청이 전부 실패한다 (PG 오류 코드 PG-5003).
  - 알람 : ShopOrderAvailabilityBurnRateHigh (가용성 SLO)
  - 메트릭: order 의 502 가 전체 요청의 15~20%. 응답 시간은 그대로. CPU 도 그대로.
  - 범위 : pg_approve_seconds_count 를 payment_method 로 나눠 보면 bank 만 error="PgException".
           card 와 point 는 모두 정상이다.
  - 트레이스: 오류 트레이스의 pg.approve 스팬에 payment.method=bank, 예외 PgException.
  - 로그 : payment 에 ERROR "payment failed" (payment_method=bank, pg_code=PG-5003),
           order 에 ERROR "payment failed ... upstreamStatus=500".
  - 결론 : 전체 장애가 아니라 계좌 이체 경로만 깨졌다. 평균(성공률 80% 이상)만 보면 놓치기 쉽다.
EOF
    ;;
  c)
    cat <<'EOF'
[시나리오 C] payment 의 CPU 부족
  - 결함 : 결제 전 위험 거래 검사가 요청의 40% 에서 CPU 를 0.8초씩 쓴다.
           payment 의 CPU 한도(0.5 코어)에 걸려 스로틀링이 발생한다.
  - 알람 : ShopOrderLatencyBurnRateHigh (지연 SLO)
  - 메트릭: 응답 시간 p95 가 0.1초 -> 0.9초로 상승. 오류 비율은 그대로.
            payment 파드의 CPU 사용량이 평소의 10배 이상(0.03 -> 0.4 코어), 스로틀링 비율이 70~80% 로 계속 높다.
  - 트레이스: 느린 트레이스에서 pg.approve 스팬은 짧은데(수십 ms) 그 위의 payment 서버 스팬만 길다.
              즉 PG 를 부르기 전, payment 자신의 코드에서 시간이 쓰였다.
  - 범위 : 결제 수단과 무관하다.
  - 로그 : 오류도 경고도 없다. 로그만 봐서는 원인을 알 수 없다.
  - 결론 : 원인이 로그에 남지 않는 장애. 자원 지표(USE)와 트레이스를 함께 봐야 보인다.
EOF
    ;;
esac
