# 강사용 진행 안내

수강생에게 보여 줄 필요는 없는 문서입니다. 게임데이의 **정답**이 들어 있습니다.

## 수업 전 확인

- **vCPU 한도**: 수강생 계정의 EC2 vCPU 한도가 6 이상이어야 합니다. 상향 신청은 하루 이상 걸릴 수 있습니다. (bastion 에서 `lab-check` 로 확인)
- **강의장 네트워크**: 브라우저가 노드의 **30001, 30002 포트**로 접속합니다. 막혀 있으면 테더링을 쓰거나, [`prometheus-values.yaml`](01-metrics/prometheus-values.yaml) 의 `nodePort` 와 [`1-install-prometheus.sh`](01-metrics/1-install-prometheus.sh) 의 `--port 30001-30002` 를 함께 바꿉니다.
- **접속 허용 범위**: 기본은 `0.0.0.0/0` 이고 Prometheus 에는 인증이 없습니다. 좁히려면 처음부터 `./1-install-prometheus.sh 203.0.113.0/24` 처럼 실행합니다.
- **리허설**: 전날 강사 계정에서 실습 0~6 을 한 번 끝까지 실행하고(약 1시간), 그 환경을 오프닝 데모에 씁니다.

## 오프닝 데모

시작 5분 전에 장애를 넣어 두면 수업을 시작할 때 알람이 울리고 있습니다.

```bash
cd ~/eks-monitoring-guide/06-gameday && ./inject.sh b
```

Prometheus **Alerts** → **Shop / SLO** → **Shop / RED** 의 결제 수단별 패널 → Tempo 에서 `{resource.service.name="order" && span.status="502"}` → 스팬의 **Related logs** 순서로 보여 주고, 끝나면 `./reset.sh` 로 되돌립니다.

## 소요 시간 (실제로 잰 값)

| 구간 | 시간 |
|---|---|
| 클러스터 생성 (`create-cluster.sh`) | 15~16분 |
| 실습 1~5 의 스크립트 | 각각 1분 30초 이내, 전부 합쳐 8분쯤 |
| 장애를 넣고 알람이 `Firing` 이 되기까지 | 3~4분 |
| 정리 (`cleanup.sh`) | 12~13분 |

게임데이를 하려면 실습 2의 `./2-enable-tracing.sh`, 실습 3 · 4 · 5의 `./1-apply.sh` 가 반드시 실행되어 있어야 합니다. 나머지는 시간이 밀리면 줄여도 됩니다.

## 게임데이 정답

`./inject.sh` 는 무작위로, `./inject.sh a` 처럼 쓰면 지정한 시나리오가 들어갑니다. 답은 `./answer.sh`, 되돌리기는 `./reset.sh` 입니다.

| | A. 외부 PG 지연 | B. 특정 결제 수단 실패 | C. payment 의 CPU 부족 |
|---|---|---|---|
| 알람 | `ShopOrderLatencyBurnRateHigh` | `ShopOrderAvailabilityBurnRateHigh` | `ShopOrderLatencyBurnRateHigh` |
| 메트릭 | p95 0.1초 → 1.8초 | 502 가 요청의 15~20% | p95 0.1초 → 0.9초, CPU 스로틀링 70~80% |
| 트레이스 | `pg.approve` 스팬이 1.5초 | `pg.approve` 스팬에 오류, `payment.method=bank` | `pg.approve` 는 짧고 그 위의 payment 스팬만 길다 |
| 로그 | WARN `pg response slow` | ERROR `payment failed` (`pg_code=PG-5003`) | 없다 |

- A 와 C 는 같은 알람이 울립니다. 느린 트레이스에서 `pg.approve` 스팬이 길면 A, 짧으면 C 입니다.
- 어느 시나리오든 배포 직후 1분쯤은 payment 의 CPU 스로틀링이 40~60% 까지 튑니다. JVM 이 시작하며 생기는 정상 현상이고, C 에서만 계속 높게 유지됩니다.

## 뒤처진 수강생 따라잡기

클러스터가 만들어져 있다면, 아래를 위에서부터 필요한 줄까지 실행해 해당 실습까지 따라옵니다. (실습 1 / 2 / 3 / 4 · 5 순서)

```bash
cd ~/eks-monitoring-guide/01-metrics && ./1-install-prometheus.sh && ./2-build-app.sh && ./3-deploy-app.sh
cd ~/eks-monitoring-guide/02-logs-traces && ./1-install.sh && ./2-enable-tracing.sh
cd ~/eks-monitoring-guide/03-normalize && ./1-apply.sh && ./2-app-logging.sh json
cd ~/eks-monitoring-guide/04-correlate && ./1-apply.sh && cd ../05-slo && ./1-apply.sh
```

## 끝난 뒤

수강생 전원이 `~/eks-monitoring-guide/99-cleanup/cleanup.sh` 를 실행했는지 확인합니다. 클러스터 삭제가 끝난 뒤(12~13분) [99-cleanup/README.md](99-cleanup/README.md) 의 2단계(CloudFormation 스택, S3 버킷 등)를 진행하게 합니다. 강사의 데모 환경도 지웁니다.
