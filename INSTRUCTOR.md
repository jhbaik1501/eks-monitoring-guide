# 강사용 진행 안내

수강생에게 보여 줄 필요는 없는 문서입니다. 게임데이의 **정답**이 들어 있습니다.

- [1. 사전 준비](#1-사전-준비)
- [2. 시간표와 구간별 진행 요령](#2-시간표와-구간별-진행-요령)
- [3. 오프닝 데모 대본](#3-오프닝-데모-대본-10분)
- [4. 실습별 체크포인트와 소요 시간](#4-실습별-체크포인트와-소요-시간)
- [5. 게임데이 운영 (정답 포함)](#5-게임데이-운영-정답-포함)
- [6. 뒤처진 수강생 따라잡기](#6-뒤처진-수강생-따라잡기)
- [7. 자주 나오는 문제](#7-자주-나오는-문제)
- [8. 끝난 뒤](#8-끝난-뒤)

---

## 1. 사전 준비

### 일주일 전: 수강생에게 안내할 것

| 항목 | 내용 |
|---|---|
| AWS 계정 | 개인별 계정. 관리자 권한(AdministratorAccess)이 있는 IAM 사용자 또는 역할로 콘솔에 로그인할 수 있어야 한다 |
| vCPU 한도 | **Service Quotas > Amazon EC2 > Running On-Demand Standard (A, C, D, H, I, M, R, T, Z) instances** 가 **6 이상**. 새 계정은 5 이하일 수 있다. 상향 신청은 하루 이상 걸릴 수 있으므로 미리 확인시킨다 |
| 리전 | 아시아 태평양(서울) `ap-northeast-2`. 이 리전에 이미 VPC 가 5개 있으면 한도에 걸린다 (기본 한도 5) |
| PC | 브라우저만 있으면 된다. 설치할 것은 없다 |
| 비용 | 4시간 기준 1달러 안팎. **끝나고 반드시 삭제** |

### 강의장 네트워크 확인 (중요)

수강생은 브라우저로 **노드의 공인 IP 의 30001, 30002 포트**에 접속합니다.
회사 · 교육장 네트워크는 80/443 이외의 포트를 막는 경우가 많습니다. **강의장에서 미리 한 번 열어 보세요.**

막혀 있다면:

- 휴대폰 테더링 등 다른 네트워크를 쓰거나,
- 포트를 바꿔 설치합니다. 두 곳을 **함께** 고쳐야 합니다: [`01-metrics/prometheus-values.yaml`](01-metrics/prometheus-values.yaml) 의 `nodePort` 두 개와, [`01-metrics/1-install-prometheus.sh`](01-metrics/1-install-prometheus.sh) 에서 보안 그룹을 여는 `--port 30001-30002`.
  `nodePort` 는 30000~32767 범위만 가능하므로, 그 범위가 전부 막힌 환경에서는 이 실습을 그대로 진행할 수 없습니다.

접속 허용 범위는 기본이 `0.0.0.0/0` (전체)입니다. Grafana 는 비밀번호로 보호되지만 **Prometheus 는 인증이 없습니다.**
강의장의 공인 IP 가 고정이라면 **처음 실행할 때부터** `./1-install-prometheus.sh 203.0.113.0/24` 처럼 범위를 주고 실행하게 하세요.
(스크립트는 규칙을 추가만 합니다. 이미 `0.0.0.0/0` 으로 열었다면 EC2 콘솔의 보안 그룹에서 그 규칙을 직접 지워야 합니다)

### 하루 전: 강사 리허설

1. 강사 계정에서 실습 0 ~ 6 을 한 번 끝까지 실행한다. (약 1시간)
2. **오프닝 데모용 환경**으로 쓸 것이므로 지우지 않고 둔다. (하룻밤에 5달러 정도)
3. Helm 차트 저장소, ECR Public, GitHub 에 접속되는지도 이때 함께 확인된다.

### 검증한 환경

| 항목 | 버전 |
|---|---|
| 검증일 | 2026-12-21 |
| EKS | 1.36 (eksctl 0.234.0, kubectl 1.36.8, Helm 3.22.2) |
| 노드 | t3a.medium × 2, Amazon Linux 2023 |
| kube-prometheus-stack | 차트 96.9.1 (Grafana 13.4.0) |
| Loki | 차트 `grafana-community/loki` 22.6.0 |
| Tempo | 차트 `grafana-community/tempo` 3.2.2 (Tempo 3.1.2) |
| OpenTelemetry Collector | 차트 0.185.0 (contrib 0.167.0) |
| 샘플 앱 | Spring Boot 4.2.1 (Java 17 로 컴파일, Java 21 이미지에서 실행) |

차트 버전은 [`lib.sh`](lib.sh) 에 고정되어 있어 시간이 지나도 같은 버전이 설치됩니다.
화면 설명(메뉴 이름, 버튼 위치)은 **Grafana 13.4** 기준입니다.

---

## 2. 시간표와 구간별 진행 요령

| 시간 | 구분 | 진행 요령 |
|---|---|---|
| 00:00 ~ 00:10 | 오프닝 | 강사 환경으로 장애 데모 ([3절](#3-오프닝-데모-대본-10분)). "오늘 끝나면 여러분이 이걸 직접 합니다" |
| 00:10 ~ 00:25 | 실습 0 | **가장 중요한 15분.** 모두가 `./00-setup/create-cluster.sh` 를 실행한 것을 확인하고 다음으로 넘어간다. 클러스터 생성은 15분쯤 걸린다 |
| 00:25 ~ 00:45 | 이론 ① | 클러스터가 만들어지는 동안 진행. 세 가지 신호의 역할, Pull 과 Push, OpenTelemetry 가 무엇인지 |
| 00:45 ~ 01:15 | 실습 1 | Step 1 ~ 3 (설치, 접속)까지는 함께 진행. PromQL 은 `rate` 와 `sum by` 두 가지만 확실히 |
| 01:15 ~ 01:25 | 휴식 | |
| 01:25 ~ 01:55 | 실습 2 | Step 4 (Java 트레이스 설정)에 시간을 쓴다. Step 7 (CloudWatch)은 강사 화면으로 시연 |
| 01:55 ~ 02:20 | 실습 3 | Step 1 의 "안 된다" 를 반드시 눈으로 보게 한 뒤 Step 3 으로. before / after 가 이 실습의 전부다 |
| 02:20 ~ 02:30 | 휴식 | |
| 02:30 ~ 02:45 | 실습 4 | 클릭 실습이라 빠르다. Step 6 (404 연습)은 시간이 남는 사람만 |
| 02:45 ~ 03:05 | 이론 ② | SLI / SLO / 오류 예산 / burn rate. 실습 5의 숫자(99.5%, 14.4)를 여기서 설명해 둔다 |
| 03:05 ~ 03:20 | 실습 5 | 장애를 넣고 **알람이 울릴 때까지 3~4분**이 걸린다. 기다리는 동안 burn rate 그래프를 함께 본다 |
| 03:20 ~ 03:45 | 실습 6 | 게임데이 ([5절](#5-게임데이-운영-정답-포함)) |
| 03:45 ~ 04:00 | 마무리 | 정리 스크립트를 **실행시켜 놓고** 질의응답. 삭제에 12~13분 걸린다 |

시간이 밀릴 때 줄일 수 있는 곳:

- 실습 1의 선택 실습 (Grafana 알람) → 건너뛴다
- 실습 2의 Step 7 (CloudWatch), 선택 실습 (샘플링) → 강사 설명으로 대체
- 실습 3의 Step 5 (DEBUG 레벨) → 건너뛰고 Step 6 으로. Step 6 도 급하면 건너뛸 수 있다 (실습 4 이후는 Step 3 만 되어 있으면 된다)
- 실습 4의 Step 6

**줄이면 안 되는 곳**: 실습 0 (전원 완료 확인), 실습 2의 `./2-enable-tracing.sh`, 실습 3의 `./1-apply.sh`, 실습 4 · 5의 `./1-apply.sh`. 이것들이 빠지면 게임데이를 할 수 없습니다.

---

## 3. 오프닝 데모 대본 (10분)

전날 리허설로 만들어 둔 강사 환경을 씁니다. 화면에는 Grafana 의 **Shop / SLO** 대시보드를 띄워 둡니다.

**시작 5분 전**에 장애를 넣어 둡니다. (알람이 울리기까지 4분쯤 걸립니다)

```bash
cd ~/eks-monitoring-guide/06-gameday && ./inject.sh b
```

| 분 | 화면 | 할 말 |
|---|---|---|
| 0 | Prometheus **Alerts** : `ShopOrderAvailabilityBurnRateHigh` 가 Firing | "새벽 2시에 이 알람이 왔습니다. 주문이 실패하고 있답니다. 어디부터 보시겠어요?" (대답을 들어 본다) |
| 2 | **Shop / SLO** : 가용성 소진 속도 급등 | "오류 예산을 평소의 30배 속도로 쓰고 있습니다. 급한 일이 맞습니다" |
| 3 | **Shop / RED** : Errors 패널, 결제 수단별 패널 | "전부 실패하는 건 아닙니다. 계좌 이체(bank)만 100% 실패하고 있습니다" |
| 5 | **Explore > Tempo** 에서 `{resource.service.name="order" && span.status="502"}` → 트레이스 하나 클릭 | "실패한 요청 하나를 열어 봅니다. order 는 받은 오류를 전달했을 뿐이고, 맨 아래 payment 의 `pg.approve` 에서 오류가 시작됐습니다" |
| 7 | 스팬 → **Related logs** | "그 요청의 로그입니다. `pg_code=PG-5003`. 외부 PG 사의 계좌 이체 시스템 오류입니다" |
| 9 | 정리 | "알람에서 원인까지 3분, 클릭 다섯 번이었습니다. 오늘 이 환경을 처음부터 직접 만들고, 마지막 시간에 여러분이 직접 원인을 찾습니다" |

데모가 끝나면 되돌립니다.

```bash
./reset.sh
```

> TraceQL 쿼리는 미리 Explore 탭에 붙여 넣어 두면 데모가 매끄럽습니다.

---

## 4. 실습별 체크포인트와 소요 시간

스크립트 실행 시간은 실제로 잰 값입니다.

| 실습 | 스크립트 | 걸리는 시간 | "다 됐다" 의 기준 |
|---|---|---|---|
| 0 | CloudFormation 스택 생성 | 3~4분 | 스택 상태 `CREATE_COMPLETE` |
| 0 | `lab-check` | 즉시 | `[초기 설치] 완료`, 실습 파일 `준비됨`, vCPU 한도 6 이상 |
| 0 | `./00-setup/create-cluster.sh` | **15~16분** | `kubectl get nodes` 에 `Ready` 2대 |
| 1 | `./1-install-prometheus.sh` | 1분 30초 | 접속 주소와 비밀번호가 출력된다 |
| 1 | `./2-build-app.sh` | 30초 | ECR 에 `shop-app:1.0` |
| 1 | `./3-deploy-app.sh` | 1분 | `kubectl -n shop get pods` 3개 `Running`. Prometheus **Target health** 에 `shop` 3개 UP |
| 2 | `./1-install.sh` | 1분 30초 | Grafana 데이터 소스에 Loki, Tempo |
| 2 | `./2-enable-tracing.sh` | 40초 | Explore > Tempo 에서 검색하면 트레이스가 나온다 |
| 3 | `./1-apply.sh` | 40초 | `{k8s_namespace_name="shop"} \| severity_text="WARN"` 결과가 나온다 |
| 3 | `./2-app-logging.sh debug` / `json` | 각 40초 | 스크립트 끝에 출력되는 order 로그: `debug` 뒤에는 `DEBUG` 줄이 섞여 있고, `json` 뒤에는 한 줄짜리 JSON 이다 |
| 4 | `./1-apply.sh` | 10초 | 로그를 펼치면 **Trace** 버튼이 있다 |
| 5 | `./1-apply.sh` | 1분 (다시 실행하면 10초) | Prometheus **Alerts** 에 `ShopOrder...` 규칙 2개 |
| 5 | 장애 주입 → 알람 | Pending 까지 2분 30초, **Firing 까지 3분 30초** | |
| 5 | 장애 제거 → 알람 해제 | 1분 30초 ~ 2분 | |
| 정리 | `~/eks-monitoring-guide/99-cleanup/cleanup.sh` | 12~13분 | `eksctl get cluster` 에 아무것도 없다 |

모든 스크립트는 **여러 번 실행해도 안전**합니다. 중간에 실패하면 원인을 고치고 같은 스크립트를 다시 실행하면 됩니다.

---

## 5. 게임데이 운영 (정답 포함)

### 진행 방법

1. 2~3명씩 조를 짠다. 한 명은 화면을 조작하고 한 명은 [`timeline-template.md`](06-gameday/timeline-template.md) 에 기록한다.
2. 실습 5의 알람이 꺼졌는지 확인시킨다. (Prometheus **Alerts** 에서 `ShopOrder` 로 검색해 두 알람이 초록색 `Inactive`)
   - 기본으로 들어 있는 알람 `CPUThrottlingHigh` 가 payment 를 다시 띄운 직후 몇 분 동안 `Pending` 으로 보일 수 있다. JVM 이 시작하며 CPU 를 몰아 쓰기 때문이고, 곧 사라진다.
   - 시나리오 C 를 15분 넘게 두면 이 알람이 실제로 `Firing` 이 된다. 정상이며, 오히려 좋은 단서다.
3. 강사의 신호에 맞춰 모두 `./inject.sh` 를 실행한다. 조마다 다른 시나리오가 무작위로 들어간다.
   - 전원이 같은 문제를 풀게 하려면 `./inject.sh a` 처럼 지정한다.
4. 15분 동안 조사한다. 강사는 돌아다니며 **질문만** 던진다. ("그건 어디서 보셨어요?", "모든 요청이 그런가요?")
5. `./answer.sh` 로 답을 확인하고, 한두 조가 화면을 공유해 **어떤 순서로 찾았는지** 발표한다.
6. `./reset.sh` 로 되돌린다.

### 시나리오와 정답

| | A. 외부 PG 지연 | B. 특정 결제 수단 실패 | C. payment 의 CPU 부족 |
|---|---|---|---|
| 넣는 결함 | PG 응답이 절반의 요청에서 1.5초 늦어진다 | `bank` 결제가 전부 실패한다 (PG-5003) | payment 가 40% 의 요청에서 CPU 를 0.8초씩 쓴다. CPU 한도(0.5 코어)에 걸린다 |
| 울리는 알람 | `ShopOrderLatencyBurnRateHigh` | `ShopOrderAvailabilityBurnRateHigh` | `ShopOrderLatencyBurnRateHigh` |
| 알람까지 (주입 완료 후) | Pending 2분 20초, Firing 3분 30초 | Pending 2분 40초, Firing 3분 50초 | Pending 2분 50초, Firing 3분 50초 |
| 메트릭 | p95 0.1초 → 1.8초. 오류 없음. CPU 변화 없음 | 502 가 요청의 15~20%. 응답 시간 변화 없음 | p95 0.1초 → 0.9초. 오류 없음. payment CPU 0.03 → 0.4 코어, **스로틀링 70~80%** |
| 트레이스 | `pg.approve` 스팬이 1.5초 | `pg.approve` 스팬에 오류, `payment.method=bank` | `pg.approve` 는 수십 ms 로 정상인데 **그 위의 payment 스팬만** 길다 |
| 로그 | payment: WARN `pg response slow` (`pg_elapsed_ms=1500`) | payment: ERROR `payment failed` (`pg_code=PG-5003`, `payment_method=bank`) | **아무것도 없다** |
| 결정적 신호 | 트레이스 | 메트릭을 결제 수단별로 **나눠 본 것** | 자원 지표(CPU 스로틀링) + 트레이스 |
| 교훈 | 내 서비스가 느린 것과 내가 부른 곳이 느린 것은 트레이스로 구분한다 | 평균(성공률 80% 이상)은 일부 사용자의 100% 실패를 가린다 | 원인이 로그에 남지 않는 장애가 있다. 한 가지 신호만으로는 부족하다 |

### A 와 C 를 헷갈리는 조에게

둘 다 지연 알람이 울립니다. 구분하는 질문은 하나입니다. **"느린 트레이스에서 `pg.approve` 스팬이 긴가요, 짧은가요?"**

- 길다 → 밖(PG)이 느리다 → A
- 짧다 → payment 안에서 시간을 썼다 → C. 그러면 "payment 의 CPU 는 어떤가요?" 로 이어 간다

### 배포 직후의 CPU 스로틀링에 대해

어느 시나리오든 `./inject.sh` 직후 1분쯤은 payment 의 **CPU 스로틀링 비율이 40~60% 까지 튑니다.**
JVM 이 시작하면서 CPU 를 많이 쓰기 때문이고, 결함과는 무관합니다. A · B 에서는 1~2분 뒤 0 근처로 내려가고, C 에서만 **계속 높게** 유지됩니다.
"배포 직후에 튀는 건 정상이고, 계속 높은지를 보세요" 라고 미리 알려 주면 혼란이 줄어듭니다.

### 오류 예산이 이미 0% 인 것에 대해

실습 5에서 4분쯤 장애를 냈기 때문에, 게임데이를 시작할 때 **오류 예산 잔량은 이미 0%** 입니다. (최근 1시간 기준, 예산은 전체 요청의 0.5%)
"4분의 장애로 1시간 치 예산을 다 썼다" 는 것 자체가 좋은 이야깃거리입니다. 운영에서는 28일 · 30일 창을 쓰며, 그때의 예산은 약 3.6시간입니다.

---

## 6. 뒤처진 수강생 따라잡기

앞 실습을 끝내지 못한 수강생은 아래를 **순서대로** 실행하면 그 지점까지 따라옵니다. (클러스터는 만들어져 있어야 합니다)

실습 1까지:

```bash
cd ~/eks-monitoring-guide/01-metrics && ./1-install-prometheus.sh && ./2-build-app.sh && ./3-deploy-app.sh
```

실습 2까지:

```bash
cd ~/eks-monitoring-guide/02-logs-traces && ./1-install.sh && ./2-enable-tracing.sh
```

실습 3까지:

```bash
cd ~/eks-monitoring-guide/03-normalize && ./1-apply.sh && ./2-app-logging.sh json
```

실습 4, 5까지:

```bash
cd ~/eks-monitoring-guide/04-correlate && ./1-apply.sh && cd ../05-slo && ./1-apply.sh
```

처음부터 실습 5까지 전부 실행하면 10분쯤 걸립니다.

**클러스터 생성에 실패한 수강생**은 다시 만들 시간(15분 이상)이 없으면 옆 사람과 함께 진행하게 합니다.
원인의 대부분은 vCPU 한도 부족 또는 VPC 한도 초과이며, `lab-check` 와 `~/create-cluster.log` 로 확인합니다.

---

## 7. 자주 나오는 문제

| 증상 | 원인과 대처 |
|---|---|
| 브라우저에서 Grafana / Prometheus 가 열리지 않는다 | ① 주소가 `http://` 인지 (`https://` 아님) ② 강의장 네트워크가 30001 / 30002 포트를 막는지 ③ `~/eks-monitoring-guide/01-metrics/info.sh` 로 주소를 다시 확인 (노드가 교체되면 IP 가 바뀐다) |
| 터미널(EC2 Instance Connect)이 끊겼다 | 다시 접속하면 된다. 클러스터 생성 · 삭제는 백그라운드에서 계속된다. 같은 스크립트를 다시 실행하면 진행 상황에 다시 붙는다 |
| `create-cluster.sh` 가 실패했다 | `tail -50 ~/create-cluster.log` 로 원인 확인. 대부분 vCPU 한도 부족(`vCPU limit` 문구)이다. 한도를 올린 뒤 [00-setup/README.md 의 "클러스터 생성이 실패했을 때"](00-setup/README.md#클러스터-생성이-실패했을-때) 대로 `eksctl delete cluster` 로 실패한 스택을 지우고 `create-cluster.sh` 를 다시 실행 |
| 파드가 `Pending` | `kubectl describe pod` 의 Events 확인. 노드 한 대에 파드 17개까지만 올라간다. 수강생이 다른 것을 더 띄우지 않았는지 확인 |
| Grafana 에 데이터 소스 / 대시보드가 안 보인다 | 1분 기다린 뒤 새로 고침. 사이드카가 ConfigMap 을 읽어 가는 데 시간이 걸린다 |
| Loki 쿼리 결과가 비어 있다 | 시간 범위 확인. 정규화 **이전**의 로그에는 `severity_text`, `trace_id` 같은 필드가 없다 |
| 실습 3 직후 앱 로그에 `Failed to export spans` | Collector 가 재시작하는 몇 초 동안의 일시적 오류. 정상 |
| 실습 5에서 5분이 지나도 알람이 안 울린다 | `kubectl -n shop get deploy payment -o jsonpath='{.spec.template.spec.containers[0].env}'` 에 `FAULT_ERROR_RATE` 가 있는지, loadgen 이 떠 있는지 확인 |
| Grafana 비밀번호를 잊었다 | `~/eks-monitoring-guide/01-metrics/info.sh` |

---

## 8. 끝난 뒤

- 수강생 전원이 `~/eks-monitoring-guide/99-cleanup/cleanup.sh` 를 **실행했는지** 확인한다. 화면을 지켜볼 필요는 없다. (터미널을 닫아도 서버에서 계속된다)
- 삭제가 끝난 뒤(12~13분) CloudFormation 스택과 S3 버킷 등은 콘솔에서 직접 지워야 한다. **클러스터 삭제가 끝나기 전에 CloudFormation 스택을 지우면 안 된다.** [99-cleanup/README.md](99-cleanup/README.md) 의 체크리스트를 화면에 띄워 둔다.
- 다음 날 **Billing > Bills** 에서 EKS / EC2 요금이 더 나오지 않는지 확인하라고 안내한다.
- 강사의 데모 환경도 잊지 말고 지운다.
