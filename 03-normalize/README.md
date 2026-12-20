# 실습 3. 이벤트 스키마 설계와 로그 정규화

| | |
|---|---|
| **목표** | 공통 스키마를 정하고, 서비스마다 제각각인 로그를 한 형식으로 맞춘다 |
| **소요 시간** | 25분 |
| **끝나면** | 서비스가 달라도 **같은 쿼리**로 수준 · 주문 번호 · 트레이스 ID 를 찾을 수 있다 |

```
                    정규화 전                                         정규화 후
 order  : 2026-12-21 14:03:22.123 I [abc../def..] OrderController - order received orderId=ORD-1 method=card
 payment: {"@timestamp":"...Z","level":"INFO","message":"payment approved","orderId":"ORD-1","method":"card",...}
                         |
                         v   OpenTelemetry Collector 의 transform 프로세서
                         |
          본문            severity_text  trace_id  order_id  payment_method  elapsed_ms
 order  : order received ...   INFO       abc..     ORD-1     card
 payment: payment approved     INFO       abc..     ORD-1     card            38
```

로그를 표준화하는 방법은 두 가지이고, 이 실습에서 둘 다 해 봅니다.

| | 방법 | 언제 쓰나 |
|---|---|---|
| **A. 파이프라인에서 맞춘다** | Collector 가 로그를 읽어 공통 형식으로 바꾼다 (Step 3) | 앱을 고칠 수 없을 때 (옛 시스템, 외부 솔루션) |
| **B. 앱에서 처음부터 맞춘다** | 앱이 구조화(JSON) 로그를 출력한다 (Step 6) | 우리가 만드는 앱. 가장 확실한 방법 |

```bash
cd ~/eks-monitoring-guide/03-normalize
```

---

## Step 1. 지금 상태 확인하기 (정규화 전)

Grafana **Explore > Loki** 에서 실행해 봅니다. (입력창 오른쪽 **Code** 모드)

### 1-1. 수준별 로그 수

```logql
sum by (service_name, detected_level) (count_over_time({k8s_namespace_name="shop"}[1m]))
```

`payment` 는 `info` 인데 `order` 는 **`unknown`** 으로 나옵니다. `order` 가 수준을 `I`, `W`, `E` 한 글자로 찍기 때문입니다.

### 1-2. ERROR 로그만 보기

```logql
{k8s_namespace_name="shop"} | severity_text="ERROR"
```

**아무것도 나오지 않습니다.** 오류가 없어서가 아니라, 로그에 `severity_text` 라는 필드 자체가 없기 때문입니다.

### 1-3. 트레이스 ID 로 로그 찾기

```logql
{k8s_namespace_name="shop"} | trace_id != ""
```

역시 **아무것도 나오지 않습니다.** 트레이스 ID 가 글자 속에 묻혀 있을 뿐, 필드로 뽑혀 있지 않습니다.

> 지금 상태에서도 `|= "ORD-1a2b3c4d"` 처럼 **글자 검색**은 됩니다.
> 하지만 "0.5초 넘게 걸린 것만", "수준이 WARN 이상인 것만", "결제 수단별 건수" 같은 것은 필드가 있어야 할 수 있습니다.

---

## Step 2. 공통 스키마 정하기

코드를 고치기 전에 **약속**부터 정합니다. [`schema.md`](schema.md) 를 열어 훑어봅니다. 핵심만 옮기면:

| 분류 | 이름 | 규칙 |
|---|---|---|
| **서비스 식별자** | `service.name`, `service.version`, `deployment.environment.name` | 메트릭 · 로그 · 트레이스에 **똑같이** 붙인다. 이것이 달라지면 신호 사이를 오갈 수 없다 |
| **타임스탬프** | `time` | 저장은 항상 UTC. 시간대 표시가 없는 시각은 수집할 때 시간대를 붙여 변환한다 |
| **로그 수준** | `severity_text` | `TRACE` `DEBUG` `INFO` `WARN` `ERROR` 다섯 가지, 대문자 |
| **상관관계** | `trace_id`, `span_id` | 모든 요청 로그에 넣는다 |
| **업무 필드** | `order_id`, `payment_method`, `elapsed_ms` | 이름을 하나로 통일하고, 단위를 이름에 넣는다 (`_ms`) |

이름은 새로 짓지 않고 **OpenTelemetry 가 정해 둔 이름**을 따릅니다. 그래야 도구들이 알아서 이해합니다.
(예: Grafana 는 `severity_text` 를 보고 로그에 색을 입히고, `trace_id` 를 보고 트레이스 링크를 만듭니다)

---

## Step 3. Collector 에서 정규화하기 (방법 A)

```bash
./1-apply.sh
```

1분쯤 걸립니다. Collector 설정에 `transform/normalize` 프로세서가 추가되고, Collector 파드가 노드마다 차례로 다시 뜹니다.

### 무엇이 추가됐나

[`otel-collector-values.yaml`](otel-collector-values.yaml) 을 실습 2의 것과 비교하면 두 군데가 다릅니다.

① 프로세서 정의가 생겼고,

```yaml
processors:
  transform/normalize:
    error_mode: ignore
    log_statements:
      - context: log
        statements:
          # (나) 형식별 파싱
          - 'merge_maps(log.cache, ParseJSON(log.body), "upsert") where IsMatch(log.body, "^\\{")'
          - 'merge_maps(log.cache, ExtractPatterns(log.body, "^(?P<ts>...) (?P<level>[TDIWE]) \\[(?P<traceId>...)/(?P<spanId>...)\\] ..."), "upsert") where ...'
          # (다) 로그 레벨 통일
          - 'set(log.severity_text, "INFO") where log.cache["level"] == "I" or log.cache["level"] == "INFO"'
          # (라) 타임스탬프: 시간대를 붙여 변환
          - 'set(log.time, Time(log.cache["ts"], "%Y-%m-%d %H:%M:%S.%L", "Asia/Seoul")) where log.cache["ts"] != nil'
          # (마) 트레이스 연결
          - 'set(log.trace_id.string, log.cache["traceId"]) where ...'
          # (바) 업무 필드 이름 통일
          - 'set(log.attributes["order_id"], log.cache["orderId"]) where log.cache["orderId"] != nil'
          # (사) 본문은 메시지만
          - 'set(log.body, log.cache["message"]) where log.cache["message"] != nil'
          # (아) 쓰지 않는 필드는 지운다
          - 'delete_key(log.attributes, "log.file.path")'
```

② 로그 파이프라인에 그 프로세서가 끼워졌습니다.

```yaml
logs:
  processors: [memory_limiter, transform/normalize, batch]     # <- 가운데에 추가
```

이 문법을 **OTTL** (OpenTelemetry Transformation Language) 이라고 합니다. 한 줄이 `무엇을 한다 where 어떤 조건일 때` 의 모양입니다.

| 단계 | 하는 일 | 왜 필요한가 |
|---|---|---|
| (가) 서비스 식별자 | `service.name` 이 없으면 디플로이먼트 이름으로 채운다 | 어떤 로그든 "누가 보냈는지" 는 있어야 한다 |
| (나) 파싱 | JSON 이면 JSON 으로, 글자 로그면 정규식으로 쪼개 **같은 이름**의 임시 공간(`cache`)에 담는다 | 형식이 달라도 이후 단계는 하나로 처리하기 위해 |
| (다) 로그 레벨 | `I` 든 `INFO` 든 `INFO` 로 | 수준으로 걸러 내고 색을 입히려면 |
| (라) 타임스탬프 | `2026-12-21 14:03:22.123` 에 "이것은 한국 시간" 이라고 알려 주고 변환 | 시간대를 빠뜨리면 UTC 로 읽혀 **9시간 어긋난다.** 장애 시각을 맞춰 볼 수 없게 된다 |
| (마) 트레이스 연결 | 글자 속의 트레이스 ID 를 로그의 정식 필드 `trace_id` 로 | 로그에서 트레이스로 넘어가려면 (실습 4) |
| (바) 업무 필드 | `orderId` → `order_id`, `method` → `payment_method`, `elapsedMs` → `elapsed_ms`(숫자) | 서비스마다 다른 이름을 하나로 |
| (사) 본문 | 사람이 읽을 메시지만 남긴다 | 시각 · 수준 등은 이미 필드가 됐으므로 중복 |
| (아) 정리 | 수집기가 자동으로 붙인 `log.file.path`, `log.iostream`, `logtag`, `scope_name` 을 지운다 | 조회에 쓰지 않는 필드도 **저장하면 비용**이다. 파이프라인에서 걸러 낸다 |

> 스크립트 실행 직후 앱 로그에 `Failed to export ... spans` 라는 ERROR 가 한두 줄 보일 수 있습니다.
> Collector 가 다시 뜨는 몇 초 동안 앱이 트레이스를 보내지 못한 것으로, 정상입니다.
> **수집 파이프라인도 죽을 수 있고, 그동안의 데이터는 빈다**는 것을 기억해 두세요.

---

## Step 4. 달라진 것 확인하기 (정규화 후)

30초쯤 기다린 뒤 Grafana **Explore > Loki** 에서 Step 1 의 쿼리들을 다시 실행합니다.
(이미 저장된 예전 로그는 바뀌지 않습니다. **지금부터 들어온 로그**만 새 형식입니다)

### 4-1. 눈으로 보기

```logql
{k8s_namespace_name="shop"}
```

- `order` 의 로그에도 `INFO` 같은 **수준 표시**가 붙었습니다. (전에는 수준을 알 수 없어 표시가 없었습니다)
- `order` 의 본문에서 시각 · 수준 · ID 가 사라지고 **메시지만** 남았습니다.
- 줄 끝에 길게 붙어 있던 `log_file_path=...`, `scope_name=...` 이 사라지고 `order_id=...`, `payment_method=...` 같은 **업무 필드**가 붙었습니다.
- 로그 한 줄을 **클릭**해 펼치면 `severity_text`, `trace_id`, `span_id`, `order_id`, `payment_method`, `elapsed_ms` 가 **필드**로 보입니다.

### 4-2. 수준으로 걸러 내기

```logql
{k8s_namespace_name="shop"} | severity_text="WARN"
```

`invalid order request ... method=coupon` 이 나옵니다. loadgen 이 일부러 보낸 "쿠폰 결제"(지원하지 않는 결제 수단) 요청입니다.

### 4-3. 주문 번호 하나로 두 서비스의 로그 모으기

먼저 아무 주문 번호나 하나 고릅니다.

```logql
{service_name="order"} |= "order received"
```

로그를 펼쳐 `order_id` 값(예: `ORD-72aa0bb5`)을 복사한 뒤, 아래 쿼리의 주문 번호를 바꿔서 실행합니다.

```logql
{k8s_namespace_name="shop"} | order_id="ORD-72aa0bb5"
```

`order` 의 `order received`, `payment` 의 `payment approved`, `order` 의 `order completed` **세 줄이 함께** 나옵니다.
원래는 `orderId=ORD-...` 와 `"orderId":"ORD-..."` 로 모양이 달랐던 것들입니다.

### 4-4. 숫자로 비교하기

```logql
{k8s_namespace_name="shop"} | elapsed_ms > 60
```

60ms 넘게 걸린 요청의 로그만 나옵니다. 글자 속에 묻혀 있던 `elapsedMs=61` 이 **숫자 필드**가 되었기 때문에 가능합니다.

### 4-5. 필드로 집계하기

결제 수단별 1분당 결제 건수:

```logql
sum by (payment_method) (count_over_time({service_name="payment"} | payment_method != "" [1m]))
```

### 4-6. 레이블과 필드의 차이

쿼리를 다시 보면 두 가지 자리가 있습니다.

```
{service_name="order"}  |  order_id="ORD-72aa0bb5"
└──── 레이블 ─────┘      └────── 필드 ──────┘
 (색인됨. 먼저 고른다)     (색인 안 됨. 고른 것 안에서 거른다)
```

| | 레이블 | 필드 (구조화 메타데이터) |
|---|---|---|
| 예 | `service_name`, `k8s_namespace_name`, `k8s_pod_name` | `order_id`, `trace_id`, `elapsed_ms`, `severity_text` |
| 값의 종류 | 적고 정해져 있다 | 많거나 끝없이 늘어난다 |

**주문 번호를 레이블로 만들면 안 됩니다.** 레이블 값의 조합마다 저장 단위(스트림)가 하나씩 생기는데, 주문은 끝없이 늘어나기 때문입니다.
실습 1에서 본 Prometheus 의 카디널리티 문제와 같은 이야기입니다.

---

## Step 5. Java 앱의 로그 설정 ① 로그 레벨 바꾸기

이제 앱 쪽 설정을 만져 봅니다. 먼저 로그 레벨입니다.

이번에 적용할 설정의 `logging` 부분:

```bash
tail -6 shop-config-debug.yaml
```

```yaml
    logging:
      level:
        # 패키지(로거 이름)별로 "이 수준 이상만 출력" 을 정한다.
        #   TRACE < DEBUG < INFO < WARN < ERROR
        # shop 은 우리 앱의 패키지다. 스프링 등 다른 라이브러리는 기본값(INFO) 그대로다.
        shop: DEBUG
```

적용합니다. (ConfigMap 변경 → 앱 재시작, 1~2분)

```bash
./2-app-logging.sh debug
```

Grafana **Explore > Loki** 에서 확인합니다.

```logql
{k8s_namespace_name="shop"} | severity_text="DEBUG"
```

`calling payment service ...`, `pg request sent` 같은 DEBUG 로그가 새로 보입니다.

수준별 로그 양도 다시 봅니다.

```logql
sum by (service_name, detected_level) (count_over_time({k8s_namespace_name="shop"}[1m]))
```

로그 양이 **1.5배 넘게** 늘었습니다. 운영 환경에서 DEBUG 를 켜 두면 저장 비용이 그만큼 늘고, 정작 중요한 로그는 묻힙니다.
그래서 **평소에는 INFO, 문제를 조사할 때만 잠깐 DEBUG** 가 원칙입니다.

> 설정 파일 대신 환경 변수로도 바꿀 수 있습니다. Spring Boot 는 `logging.level.shop` 을 환경 변수 `LOGGING_LEVEL_SHOP` 으로도 읽습니다.
> `kubectl -n shop set env deploy/order LOGGING_LEVEL_SHOP=DEBUG` 처럼 서비스 하나만 잠깐 바꿀 때 편합니다.

---

## Step 6. Java 앱의 로그 설정 ② 구조화(JSON) 로그로 바꾸기 (방법 B)

Step 3 에서는 `order` 의 글자 로그를 **정규식으로 쪼갰습니다.** 동작은 하지만 약점이 있습니다.

- 누군가 로그 문구를 조금만 바꿔도 정규식이 맞지 않게 된다.
- 예외의 스택 트레이스처럼 **여러 줄**로 찍히는 로그는 줄마다 따로 저장된다.

우리가 만드는 앱이라면 **처음부터 JSON 으로 찍는 것**이 가장 확실합니다. Spring Boot 는 설정 한 줄이면 됩니다.

```bash
tail -11 shop-config-json.yaml
```

```yaml
    logging:
      level:
        shop: INFO
      structured:
        format:
          # 콘솔(표준 출력) 로그를 한 줄짜리 JSON 으로 내보낸다. 스프링 부트 3.4 부터 설정 한 줄로 된다.
          ...
          console: logstash
```

적용합니다. 로그 레벨도 함께 INFO 로 되돌아갑니다. (1~2분)

```bash
./2-app-logging.sh json
```

스크립트 끝에 `order` 의 최근 로그가 출력됩니다. 글자 로그가 JSON 으로 바뀌었습니다.

```json
{"@timestamp":"2026-12-21T05:10:28.765Z","@version":"1","message":"order received orderId=ORD-bca5bf06 item=coffee amount=9000 method=bank","logger_name":"shop.OrderController","thread_name":"http-nio-8080-exec-8","level":"INFO","level_value":20000,"traceId":"0a4fd1caade6d0ca38e1d587a6fa81c3","spanId":"..."}
```

트레이스 ID 는 코드를 고치지 않았는데도 `traceId` 필드로 들어가 있습니다. Spring Boot 가 MDC 에 넣어 둔 값을 JSON 필드로 자동으로 옮겨 주기 때문입니다.

Grafana 에서 Step 4 의 쿼리를 다시 실행해 봅니다.

```logql
{service_name="order"} | order_id != ""
```

**앱의 로그 형식이 완전히 바뀌었는데도 쿼리는 그대로 동작합니다.** Collector 가 어떤 형식이든 같은 스키마로 맞춰 주기 때문입니다.
스키마를 먼저 정해 두면, 앱을 하나씩 고쳐 나가는 동안에도 대시보드와 알람은 깨지지 않습니다.

> **더 나아가려면**: `order` 는 아직 주문 번호를 문장 속에 `orderId=...` 로 넣고 있어 Collector 가 꺼내 주고 있습니다.
> `payment` 처럼 코드에서 `log.atInfo().addKeyValue("orderId", id).log("order received")` 로 찍으면 처음부터 별도 필드가 됩니다.
> ([`PaymentController.java`](../app/src/main/java/shop/PaymentController.java) 참고)

---

## 정리

- **스키마가 먼저**다. 서비스 식별자 · 타임스탬프 · 로그 수준 · 트레이스 ID · 업무 필드의 이름과 규칙을 정한다. 이름은 OpenTelemetry 표준을 따른다.
- 표준화는 **파이프라인(Collector)** 에서도, **앱**에서도 할 수 있다. 고칠 수 없는 앱은 파이프라인에서, 고칠 수 있는 앱은 구조화 로그로.
- 값의 종류가 끝없이 늘어나는 것(주문 번호, 트레이스 ID)은 **레이블이 아니라 필드**로 넣는다.
- 타임스탬프는 **시간대**까지 맞춰야 한다. 9시간 어긋난 로그는 장애 때 쓸모가 없다.
- 이제 모든 로그에 `trace_id` 가 필드로 들어 있다. → 실습 4에서 클릭으로 연결한다

다음: [실습 4. 메트릭 · 로그 · 트레이스 연결](../04-correlate/README.md)

---

## 문제 해결

| 증상 | 확인할 것 |
|---|---|
| `./1-apply.sh` 뒤에도 로그가 예전 모양이다 | 시간 범위를 `Last 5 minutes` 로 줄이고 다시 조회. 이미 저장된 로그는 바뀌지 않는다 |
| `[주의] Collector 로그에 오류가 ...` 가 나왔다 | `kubectl -n monitoring logs daemonset/otel-collector-agent --tail=50` 의 내용을 강사에게 보여 주세요 |
| 실습 2 상태로 되돌리고 싶다 | Collector 는 `../02-logs-traces/1-install.sh`, 앱 로그는 `./2-app-logging.sh text` (둘 다 `03-normalize` 폴더에서 실행) |
| `detected_level="unknown"` 인 로그가 조금 남아 있다 | 글자 로그 시절의 스택 트레이스 줄들입니다. 정규식에 맞지 않아 쪼개지지 않은 것으로, Step 6 에서 말한 약점의 실제 사례입니다 |
