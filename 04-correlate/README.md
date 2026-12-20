# 실습 4. 메트릭 · 로그 · 트레이스 연결하기

| | |
|---|---|
| **목표** | 세 신호 사이를 **클릭 한 번**으로 오가도록 Grafana 를 설정한다 |
| **소요 시간** | 15분 |
| **끝나면** | 대시보드의 이상한 점 → 그 순간의 요청(트레이스) → 그 요청의 로그까지 복사 · 붙여넣기 없이 따라갈 수 있다 |

```
                    ① 그래프 위의 점(exemplar)
      [메트릭]  ───────────────────────────────►  [트레이스]
   "언제부터, 얼마나"  ◄───────────────────────────  "어느 구간에서"
                    ④ 스팬 → 그 서비스의 그래프        │  ▲
                                                 ② │  │ ③
                                         스팬 →   ▼  │  로그 → Trace 버튼
                                         Related logs
                                                  [로그]
                                                "무슨 일이"
```

세 신호를 잇는 열쇠는 실습 3에서 맞춰 둔 **공통 필드**입니다.

| 연결 | 무엇으로 잇나 |
|---|---|
| 메트릭 → 트레이스 | 메트릭에 함께 저장된 **`trace_id`** (exemplar) |
| 트레이스 ↔ 로그 | 로그의 **`trace_id`** 필드 |
| 트레이스 → 메트릭 | 트레이스의 `service.name` = 메트릭의 **`job`** |

```bash
cd ~/eks-monitoring-guide/04-correlate
```

---

## Step 1. 연결 설정 적용하기

```bash
./1-apply.sh
```

10초쯤 걸립니다. 끝나면 **Grafana 화면을 새로 고침(F5)** 합니다.

스크립트는 `kubectl apply -f grafana-datasources.yaml` 한 줄을 실행합니다. 실습 2에서 만든 데이터 소스에 연결 설정을 덧붙인 것입니다.

```yaml
- name: Loki
  jsonData:
    derivedFields:                        # [로그 → 트레이스]
      - name: trace_id
        matcherType: label                #   로그의 trace_id 필드를 찾아서
        matcherRegex: trace_id
        datasourceUid: tempo              #   Tempo 로 가는 링크를 만든다
        urlDisplayLabel: Trace

- name: Tempo
  jsonData:
    tracesToLogsV2:                       # [트레이스 → 로그]
      datasourceUid: loki
      query: '{k8s_namespace_name="shop"} | trace_id="${__trace.traceId}"'
    tracesToMetrics:                      # [트레이스 → 메트릭]
      datasourceUid: prometheus
      tags: [{ key: service.name, value: job }]      # 트레이스의 service.name 을 메트릭의 job 으로
      queries:
        - name: 요청 수 (상태 코드별)
          query: 'sum by (status) (rate(http_server_requests_seconds_count{$__tags}[1m]))'
```

> **메트릭 → 트레이스** 설정은 어디 있나요? 실습 1에서 미리 넣어 두었습니다.
> [`01-metrics/prometheus-values.yaml`](../01-metrics/prometheus-values.yaml) 의 `enableFeatures: [exemplar-storage]` (Prometheus 가 exemplar 를 저장)와
> `exemplarTraceIdDestinations` (Grafana 가 exemplar 의 `trace_id` 를 Tempo 링크로 표시)입니다.

---

## Step 2. 메트릭 → 트레이스 (exemplar)

1. Grafana **Dashboards > Shop / RED** 를 엽니다.
2. **Duration : 응답 시간 p95** 패널을 봅니다. 선 주위에 작은 **마름모(◆) 점**들이 찍혀 있습니다.
3. 다른 점들보다 **위쪽에 떨어져 있는 점** 하나에 마우스를 올립니다. 그 요청의 정보가 나옵니다.

```
Exemplar                 2026-12-21 01:37:33
Value                    0.427                 <- 이 요청은 0.427초 걸렸다
job                      order
uri                      /api/orders
trace_id                 b248274efb0594f4e4a58f7e24eb88da
─────────────────────────────────────────────
🔗 Trace
```

4. 점을 **클릭**해서 창을 고정한 뒤, 맨 아래 **Trace** 를 누릅니다.
5. **Explore > Tempo** 로 넘어가며 그 요청의 트레이스가 열립니다. 어느 구간이 길었는지 막대로 확인합니다.

**exemplar** 는 "이 숫자를 만든 요청들 가운데 하나" 를 메트릭에 붙여 둔 표본입니다.
p95 가 올랐다는 **요약**에서, 실제로 느렸던 **요청 하나**로 곧바로 내려갈 수 있습니다.

> 점이 안 보이면 패널 제목에 마우스를 올리고 키보드 `v` 를 눌러 크게 봅니다. (`Esc` 로 돌아옵니다)

---

## Step 3. 트레이스 → 로그

Step 2 에서 연 트레이스 화면에서 이어서 합니다.

1. 스팬 목록에서 **`shop/order  http post /api/orders`** 줄을 클릭해 펼칩니다.
2. 펼쳐진 영역 오른쪽 위의 **Related logs** 버튼을 누릅니다.
3. 화면이 둘로 나뉘며 오른쪽에 **Loki** 가 열립니다. 쿼리는 자동으로 채워져 있습니다.

```logql
{k8s_namespace_name="shop"} | trace_id="b248274efb0594f4e4a58f7e24eb88da"
```

4. 그 요청 하나가 남긴 로그 **세 줄**이 나옵니다. 서비스 두 개의 로그가 한 화면에 모였습니다.

```
order completed  orderId=ORD-f037e104 paymentId=PAY-0baf88a8 elapsedMs=424      <- order
payment approved                                                                 <- payment
order received   orderId=ORD-f037e104 item=coffee amount=4500 method=card        <- order
```

실습 2의 Step 6 에서 손으로 복사해 붙여 넣던 일을 버튼 하나가 대신합니다.

> 오른쪽 창은 위쪽의 `⋮` → **Close** 로 닫습니다.

---

## Step 4. 로그 → 트레이스

이번에는 반대 방향입니다. **로그에서 출발**합니다.

1. **Explore** → 데이터 소스 **Loki** 에서 실행합니다.

```logql
{k8s_namespace_name="shop"} | severity_text="WARN"
```

2. `invalid order request ... method=coupon` 로그 한 줄을 **클릭**해 펼칩니다.
3. 펼쳐진 영역 오른쪽 위에 **Trace** 버튼이 생겼습니다. 누릅니다.
4. 오른쪽에 그 요청의 트레이스가 열립니다.

여기서 트레이스를 보면 **스팬이 2개뿐**입니다. (`loadgen` → `order`)
`order` 가 "쿠폰은 지원하지 않는 결제 수단" 이라고 판단해 **payment 를 부르지 않고** 바로 400 을 돌려줬다는 것을 알 수 있습니다.
로그 한 줄만 봐서는 알 수 없던 사실입니다.

---

## Step 5. 트레이스 → 메트릭

"이 요청만 그랬나, 그 시각에 다들 그랬나?" 를 확인할 차례입니다.

1. 트레이스 화면에서 **`shop/order  http post /api/orders`** 스팬을 펼칩니다.
2. **Related logs** 옆의 **요청 수 (상태 코드별)** 버튼을 누릅니다.
3. 오른쪽에 **Prometheus** 가 열리고, 그 스팬 시각 앞뒤 10분의 그래프가 그려집니다.

```promql
sum by (status) (rate(http_server_requests_seconds_count{job="order"}[1m]))
```

트레이스의 `service.name="order"` 가 메트릭의 `job="order"` 로 바뀌어 들어갔습니다.
**서비스 식별자를 세 신호에서 같은 값으로 맞춰 두었기 때문에** 가능한 일입니다. (실습 3의 스키마)

---

## Step 6. 연습: 404 는 왜 나고 있을까

배운 것을 이어서 써 봅니다. 대시보드 **Shop / RED** 의 **order : 상태 코드별 요청 수** 패널을 보면 `404` 가 꾸준히 조금씩 나고 있습니다.

> **질문**: 404 는 어떤 요청에서, 왜 나고 있는가? 장애인가?

막히면 아래 순서를 따라가 보세요.

<details>
<summary>풀이 보기</summary>

1. **Explore > Tempo** → Query type `TraceQL` 로 404 로 끝난 스팬을 찾습니다.

```traceql
{resource.service.name="order" && span.status="404"}
```

2. 트레이스 하나를 엽니다. 스팬 이름이 `http get /api/orders/{id}` 입니다. **주문 조회** 요청입니다.
3. `shop/order` 스팬을 펼쳐 **Span attributes** 의 `http.url` 을 봅니다. `/api/orders/ORD-unknown` 입니다.
4. **요청 수 (상태 코드별)** 버튼으로 그래프를 봅니다. 404 는 늘지도 줄지도 않고 **일정**합니다.

**결론**: `loadgen` 이 존재하지 않는 주문 번호(`ORD-unknown`)를 일정 비율로 조회하고 있습니다. 사용자의 잘못된 요청(4xx)이지 서비스 장애가 아닙니다.
그래서 **Shop / RED** 대시보드의 `Errors : 5xx 오류 비율` 패널은 **5xx 만** 셉니다. 4xx 까지 오류로 세면 사용자가 주소를 잘못 칠 때마다 알람이 울립니다.

</details>

---

## 알아 두면 좋은 것: 시간으로 잇기

`trace_id` 가 없는 데이터(노드 CPU, 쿠버네티스 이벤트, 배포 기록)는 **시각**으로 맞춰 봅니다.

- 대시보드 그래프에서 이상한 구간을 **마우스로 끌어서 선택**하면 모든 패널이 그 구간으로 좁혀집니다.
- 패널 제목 옆 `⋮` → **Explore** 를 누르면 그 패널의 쿼리와 **시간 범위를 그대로 들고** Explore 로 갑니다.
- Explore 의 **Split** 으로 화면을 나누고 시간 선택기 옆 **🔗** 를 켜면, 두 창의 시간 범위가 함께 움직입니다. (왼쪽 메트릭, 오른쪽 로그)

그래서 실습 3에서 **타임스탬프의 시간대**를 맞추는 일이 중요했습니다. 9시간 어긋난 로그는 옆에 놓아도 맞춰 볼 수 없습니다.

---

## 정리

- 연결은 **공통 필드**가 있어야 된다. `trace_id` (요청 하나), `service.name` (서비스), 시각.
- 메트릭의 exemplar → 트레이스 → 로그 순으로 내려가면 **"언제부터 → 어느 구간에서 → 무슨 일이"** 가 이어진다.
- 연결 설정은 Grafana 데이터 소스의 `derivedFields`, `tracesToLogsV2`, `tracesToMetrics`, `exemplarTraceIdDestinations` 네 가지다.
- 도구가 달라도(Datadog, CloudWatch, Elastic ...) 원리는 같다. **같은 ID 를 세 신호에 넣는다.**

다음: [실습 5. SLO 와 오류 예산 알람](../05-slo/README.md) (그 전에 SRE 이론 시간이 있습니다)

---

## 문제 해결

| 증상 | 확인할 것 |
|---|---|
| 로그를 펼쳐도 **Trace** 버튼이 없다 | Grafana 화면을 새로 고침(F5). 그래도 없으면 그 로그에 `trace_id` 필드가 있는지 확인 (앱 시작 로그처럼 요청과 무관한 로그에는 없다) |
| 스팬을 펼쳐도 **Related logs** 가 없다 | 새로 고침(F5) 후 트레이스를 다시 연다. `kubectl -n monitoring get configmap lab-datasources -o yaml \| grep tracesToLogsV2` 로 설정이 들어갔는지 확인 |
| **Related logs** 결과가 비어 있다 | 실습 3의 `./1-apply.sh` 를 실행하기 **전의** 트레이스일 수 있다. 최근 5분 안의 트레이스로 다시 해 본다 |
| 그래프에 마름모 점이 없다 | 실습 2의 `./2-enable-tracing.sh` 를 실행했는지 확인. 트레이스를 켠 뒤의 요청에만 점이 찍힌다 |
| **Trace** 를 눌렀는데 `Trace not found` | 방금 찍힌 요청이면 10초쯤 뒤에 다시 시도. (선택 실습에서 샘플링을 10% 로 낮췄다면 `02-logs-traces/2-enable-tracing.sh` 로 되돌린다) |
