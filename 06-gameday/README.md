# 실습 6. 게임데이: 장애 원인 찾기

| | |
|---|---|
| **목표** | 지금까지 만든 관측 도구**만으로** 장애의 원인을 찾고, 타임라인을 재구성한다 |
| **소요 시간** | 25분 (조사 15분 + 풀이 10분) |
| **끝나면** | "알람 → 메트릭 → 트레이스 → 로그" 순서로 좁혀 가는 조사를 혼자 해 볼 수 있다 |

## 상황

> 결제 팀이 방금 **payment v1.1 을 배포**했습니다. 배포는 문제없이 끝났다고 합니다.
> 몇 분 뒤, 당신의 SLO 알람이 울리기 시작합니다.
> 무엇이, 언제부터, 어디에서, 왜 잘못됐는지 찾아야 합니다.

## 규칙

- 답은 **Grafana 와 Prometheus 에서만** 찾습니다.
- `kubectl describe`, `kubectl get -o yaml`, 스크립트 파일 열어 보기는 **반칙**입니다. (운영 환경에서는 "무엇이 바뀌었는지" 를 아무도 알려 주지 않습니다)
- 추측이 아니라 **근거**(그래프, 트레이스, 로그)를 대야 합니다.

```bash
cd ~/eks-monitoring-guide/06-gameday
```

---

## Step 0. 시작 전 확인

지금 상태가 정상이어야 무엇이 달라졌는지 알 수 있습니다.

- Prometheus **Alerts** 화면: 검색창에 `ShopOrder` 를 입력했을 때 알람 두 개가 모두 초록색 `Inactive`
- Grafana **Shop / SLO** 대시보드: **울리고 있는 SLO 알람 수** 가 `0`

실습 5의 알람이 아직 켜져 있으면 2~3분 기다립니다.

> **오류 예산 잔량**은 실습 5에서 일부러 낸 장애 때문에 이미 낮거나 `0%` 일 수 있습니다. 정상입니다.
> 오류 예산은 "최근 1시간" 을 기준으로 계산하므로, 방금 쓴 예산은 1시간이 지나야 돌아옵니다.

---

## Step 1. 새 버전 배포하기 (결함 주입)

강사의 신호에 맞춰 실행합니다. 세 가지 결함 가운데 하나가 **무작위로** 들어갑니다.

```bash
./inject.sh
```

```
==> payment v1.1 을 배포합니다. (1분)

    payment v1.1 배포가 끝났습니다.  (14:05:12 KST)
```

**배포가 끝난 시각을 적어 둡니다.** 타임라인의 첫 줄입니다.

> 강사가 시나리오를 지정하면 `./inject.sh a` 처럼 뒤에 `a`, `b`, `c` 를 붙입니다.

---

## Step 2. 조사하기 (15분)

[`timeline-template.md`](timeline-template.md) 를 열어 두고, 본 것을 적어 가며 진행합니다.
알람이 울리기까지 **3~5분** 걸립니다. 기다리는 동안 대시보드를 먼저 살펴봐도 좋습니다.

아래 다섯 질문에 차례로 답합니다. 먼저 스스로 해 보고, 막히면 힌트를 펼치세요.

### 질문 1. 무엇이 나빠졌나

오류가 늘었나, 느려졌나? 어느 SLO 가 깨지고 있나?

<details>
<summary>힌트</summary>

- Prometheus `http://<노드 IP>:30001` → **Alerts**: 어느 알람이 `Pending` / `Firing` 인가
  - `ShopOrderAvailabilityBurnRateHigh` → 오류가 늘었다
  - `ShopOrderLatencyBurnRateHigh` → 느려졌다
- Grafana **Dashboards > Shop / SLO**: 가용성과 지연 가운데 어느 쪽의 소진 속도(burn rate)가 치솟았나

</details>

### 질문 2. 언제부터인가

배포 시각과 맞아떨어지나?

<details>
<summary>힌트</summary>

Grafana **Dashboards > Shop / RED** 의 세 그래프(Rate / Errors / Duration)에서 꺾인 시각을 읽습니다.

모든 메트릭에는 `version` 레이블이 붙어 있습니다. **Explore > Prometheus** 에서 버전이 바뀐 시각을 볼 수 있습니다.

```promql
sum by (version) (rate(http_server_requests_seconds_count{job="payment"}[1m]))
```

`1.0` 의 선이 내려가고 `1.1` 의 선이 올라온 시각이 배포 시각입니다. 문제가 시작된 시각과 비교합니다.

</details>

### 질문 3. 어디에서인가

`order` 인가 `payment` 인가, 그 안의 어느 구간인가?

<details>
<summary>힌트</summary>

**방법 1.** **Shop / RED** 의 **Duration : 응답 시간 p95** 패널에서 위쪽에 찍힌 점(◆)을 클릭 → **Trace**

**방법 2.** **Explore > Tempo** → Query type `TraceQL`

느린 주문:

```traceql
{resource.service.name="order" && name="http post /api/orders" && duration > 500ms}
```

실패한 주문:

```traceql
{resource.service.name="order" && span.status="502"}
```

트레이스를 열어 **어느 막대가 긴지 / 어느 스팬에 오류 표시(빨간 느낌표)가 있는지** 봅니다.
트레이스를 **두세 개** 열어 같은 모양인지 확인합니다.

특히 이것을 구분하세요.

- `pg.approve` 스팬이 길다 → payment 가 부른 **외부 PG** 가 느리다
- `pg.approve` 는 짧은데 그 위의 `shop/payment` 스팬이 길다 → **payment 자신**이 느리다

</details>

### 질문 4. 모든 요청인가, 일부인가

특정 조건의 요청만 그런가?

<details>
<summary>힌트</summary>

결제 수단별로 나눠 봅니다. **Shop / RED** 의 **payment : 결제 수단별 PG 호출 결과** 패널, 또는:

```promql
sum by (payment_method, error) (rate(pg_approve_seconds_count[1m]))
```

`error="none"` 은 성공, 그 밖의 값은 실패입니다. 한 결제 수단만 다르게 움직이는지 봅니다.

로그로도 셀 수 있습니다. (**Explore > Loki**)

```logql
sum by (payment_method, severity_text) (count_over_time({service_name="payment"} | payment_method != "" [1m]))
```

</details>

### 질문 5. 왜인가

로그에는 뭐라고 남았나? 자원은 충분했나?

<details>
<summary>힌트</summary>

**로그.** 트레이스에서 스팬을 펼쳐 **Related logs** 를 누르거나, **Explore > Loki** 에서:

```logql
{k8s_namespace_name="shop"} | severity_text=~"WARN|ERROR"
```

로그를 펼쳐 `pg_code`, `pg_elapsed_ms`, `payment_method` 같은 필드를 봅니다.

**자원.** **Shop / RED** 아래쪽 **USE** 줄의 세 패널을 봅니다.

- **파드 CPU 사용량**: payment 파드가 평소보다 많이 쓰나
- **파드 CPU 스로틀링 비율**: 배포 직후 1분쯤 튀는 것은 정상(앱이 시작할 때 CPU 를 많이 씁니다). **계속 높게 유지되면** CPU 한도에 걸린 것입니다

로그에 아무것도 없다면, 그것도 중요한 단서입니다.

</details>

---

## Step 3. 답 확인하기

조사를 마치고 보고서의 **4. 원인** 까지 적었으면 답을 확인합니다.

```bash
./answer.sh
```

자신이 찾은 것과 비교합니다. 놓친 신호가 있었다면 그 화면을 지금 다시 열어 확인해 봅니다.

---

## Step 4. 롤백하고 복구 확인하기

```bash
./reset.sh
```

payment 를 v1.0 으로 되돌립니다. **롤백한 시각**과, 아래 두 가지가 정상으로 돌아온 시각을 타임라인에 적습니다.

- **Shop / RED** 의 그래프가 평소 수준으로 돌아왔는가 (롤백이 끝나고 1분쯤 뒤)
- Prometheus **Alerts** 의 알람이 `Inactive` 로 돌아왔는가 (롤백이 끝나고 1~2분 뒤)

> 롤백이 끝났는데 왜 바로 꺼지지 않을까요? 그래프도 알람도 **최근 1분**의 평균을 보기 때문입니다.
> 복구된 뒤에도 1분 동안은 그 창 안에 장애 때의 요청이 남아 있습니다.
> 반대로 5분 창은 한참 더 높게 남지만, 알람은 두 창을 `and` 로 묶었으므로 1분 창이 내려오는 순간 꺼집니다. (실습 5에서 본 그대로입니다)

---

## Step 5. 돌아보기

보고서의 **5. 돌아보기** 를 채우고 옆 사람과 비교합니다.

- 가장 먼저 본 화면은 무엇이었나? 그것이 맞는 출발점이었나?
- 메트릭 · 로그 · 트레이스 가운데 **결정적이었던 신호**는 무엇이었나?
- 그 신호가 없었다면 원인을 찾을 수 있었을까?

시간이 남으면 다른 시나리오도 해 봅니다. (알람이 꺼진 것을 확인한 뒤에 실행하세요)

```bash
./inject.sh b
```

---

## 정리: 조사의 순서

| 순서 | 질문 | 신호 | 도구 |
|---|---|---|---|
| 1 | 무엇이 나빠졌나 | 알람, SLO | Prometheus Alerts, Shop / SLO |
| 2 | 언제부터인가 | 메트릭 (RED) | Shop / RED, `version` 레이블 |
| 3 | 어디에서인가 | 트레이스 | exemplar → Tempo, TraceQL |
| 4 | 전부인가 일부인가 | 메트릭 · 로그를 **나눠서** 보기 | `sum by (payment_method)` |
| 5 | 왜인가 | 로그, 자원 지표 (USE) | Related logs, Loki, USE 패널 |

- 메트릭은 **넓게**(전체에서 언제 · 얼마나), 트레이스는 **좁게**(이 요청의 어디), 로그는 **깊게**(거기서 무슨 일) 봅니다.
- 평균은 일부의 고통을 가립니다. **나눠서**(결제 수단별, 버전별, 파드별) 봐야 보입니다.
- 원인이 로그에 남지 않는 장애도 있습니다. 한 가지 신호만으로는 부족합니다.

다음: [정리. 만든 리소스 모두 삭제하기](../99-cleanup/README.md) — **실습이 끝나면 반드시 진행합니다.** 지우지 않으면 요금이 계속 나옵니다.

---

## 문제 해결

| 증상 | 확인할 것 |
|---|---|
| 5분이 지나도 알람이 안 울린다 | `kubectl -n shop get pods` 로 payment 가 `Running` 인지, `kubectl -n shop get deploy loadgen` 이 `1/1` 인지 확인. 그래도 안 되면 `./reset.sh` 후 `./inject.sh a` 로 다시 시도 |
| `./inject.sh` 가 멈춰 있다 | payment 파드가 뜨는 중입니다. 1분쯤 걸립니다 |
| 어떤 결함이 들어갔는지 잊었다 | `./answer.sh` |
| 원래대로 돌리고 싶다 | `./reset.sh` (몇 번을 실행해도 괜찮습니다) |
