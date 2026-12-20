# shop 서비스의 공통 이벤트 스키마

메트릭 · 로그 · 트레이스가 **같은 것을 같은 이름으로** 부르도록 정한 약속입니다.
이름은 가능한 한 [OpenTelemetry 시맨틱 컨벤션](https://opentelemetry.io/docs/specs/semconv/)을 따릅니다. 새로 지어내지 않는 것이 원칙입니다.

## 1. 누가 보냈는가 (식별자)

세 신호 모두에 **반드시** 있어야 합니다. 이것이 같아야 신호 사이를 오갈 수 있습니다.

| 뜻 | 표준 이름 | 메트릭 (Prometheus) | 로그 (Loki) | 트레이스 (Tempo) | 예 |
|---|---|---|---|---|---|
| 서비스 이름 | `service.name` | `job` | `service_name` | `resource.service.name` | `order` |
| 서비스 버전 | `service.version` | `version` | `service_version` | `resource.service.version` | `1.0` |
| 배포 환경 | `deployment.environment.name` | (클러스터가 하나라 생략) | `deployment_environment_name` | `resource.deployment.environment.name` | `lab` |
| 네임스페이스 | `k8s.namespace.name` | `namespace` | `k8s_namespace_name` | `resource.k8s.namespace.name` | `shop` |
| 파드 | `k8s.pod.name` | `pod` | `k8s_pod_name` | `resource.k8s.pod.name` | `order-6d86...` |

> Loki 와 Prometheus 는 이름에 점(`.`)을 쓸 수 없어 밑줄(`_`)로 바뀝니다. `service.name` → `service_name`

## 2. 언제, 얼마나 심각한가

| 뜻 | 표준 이름 | 규칙 |
|---|---|---|
| 발생 시각 | `time` | 저장할 때는 **항상 UTC**. 시간대가 없는 시각 문자열은 수집 단계에서 시간대를 붙여 변환한다. 화면에 보여 줄 때만 한국 시간으로 바꾼다 |
| 로그 수준 | `severity_text` | `TRACE` `DEBUG` `INFO` `WARN` `ERROR` 다섯 가지만 쓴다. 대문자. `I`, `warning`, `Err` 같은 표기는 수집 단계에서 통일한다 |
| 로그 수준(숫자) | `severity_number` | 1~24. 크기 비교용 (`INFO` = 9, `WARN` = 13, `ERROR` = 17) |

### 로그 수준을 고르는 기준

| 수준 | 언제 쓰나 | 운영 환경 |
|---|---|---|
| `ERROR` | 요청을 처리하지 못했다. 누군가 확인해야 한다 | 항상 남긴다 |
| `WARN` | 처리는 했지만 정상은 아니다 (잘못된 입력, 느린 응답, 재시도) | 항상 남긴다 |
| `INFO` | 업무상 의미 있는 일이 일어났다 (주문 접수, 결제 승인) | 항상 남긴다 |
| `DEBUG` | 개발자가 흐름을 따라가기 위한 상세 정보 | 평소에는 끈다. 문제를 조사할 때만 잠깐 켠다 |

## 3. 어떤 요청이었는가 (상관관계)

| 뜻 | 표준 이름 | 메트릭 | 로그 | 트레이스 |
|---|---|---|---|---|
| 트레이스 ID | `trace_id` | exemplar 의 `trace_id` | `trace_id` | 트레이스 ID |
| 스팬 ID | `span_id` | exemplar 의 `span_id` | `span_id` | 스팬 ID |

- 32글자(트레이스) / 16글자(스팬)의 16진수 소문자.
- 로그에 트레이스 ID 가 없으면 **그 로그가 어느 요청의 것인지 알 수 없습니다.** 모든 요청 로그에 반드시 넣습니다.

## 4. 업무 필드

| 뜻 | 통일한 이름 | 메트릭 | 로그 | 트레이스 | 비고 |
|---|---|---|---|---|---|
| 결제 수단 | `payment_method` | `payment_method` 레이블 | `payment_method` | `span.payment.method` | 값의 종류가 3개뿐이라 메트릭 레이블로 써도 된다 |
| 주문 번호 | `order_id` | **넣지 않는다** | `order_id` | (넣지 않았음) | 값이 끝없이 늘어난다 → 메트릭 레이블 금지 |
| 처리 시간 | `elapsed_ms` | `http_server_requests_seconds` (히스토그램) | `elapsed_ms` (정수, 밀리초) | 스팬의 `duration` | 단위를 이름에 넣는다 |
| PG 오류 코드 | `pg_code` | — | `pg_code` | — | |
| PG 응답 시간 | `pg_elapsed_ms` | `pg_approve_seconds` (히스토그램) | `pg_elapsed_ms` | `pg.approve` 스팬의 `duration` | |
| 로거 이름 | `logger` | — | `logger` | — | 어느 클래스가 찍은 로그인가 |

## 5. 어디에 넣을 것인가: 레이블 vs 필드

| | 색인되는 **레이블** | 색인되지 않는 **필드** (Loki 의 구조화 메타데이터, 트레이스의 속성) |
|---|---|---|
| 넣는 것 | 값의 종류가 **적고 정해진** 것 | 값의 종류가 **많거나 끝없이 늘어나는** 것 |
| 예 | `service_name`, `k8s_namespace_name`, `payment_method`(메트릭) | `order_id`, `trace_id`, `elapsed_ms` |
| 조회 방법 (LogQL) | `{service_name="order"}` | `{...} \| order_id="ORD-..."` |
| 잘못 넣으면 | — | 레이블에 주문 번호를 넣으면 시계열(스트림)이 주문 수만큼 생겨 저장소가 감당하지 못한다 |

## 6. 원래 형식 → 공통 스키마 대응표

| 공통 스키마 | `order` (글자 로그) | `payment`, `loadgen` (JSON 로그) |
|---|---|---|
| `time` | 맨 앞 `2026-12-21 14:03:22.123` (한국 시간, 시간대 표시 없음) | 컨테이너 런타임이 기록한 시각 (UTC) |
| `severity_text` | `I` `W` `E` `D` 한 글자 | `"level":"INFO"` |
| `trace_id` / `span_id` | `[트레이스ID/스팬ID]` | `"traceId"`, `"spanId"` |
| `logger` | `OrderController` | `"logger_name":"shop.PaymentController"` |
| 본문 | `-` 뒤의 문장 | `"message"` |
| `order_id` | 문장 속 `orderId=ORD-...` | `"orderId"` |
| `payment_method` | 문장 속 `method=card` | `"method"` |
| `elapsed_ms` | 문장 속 `elapsedMs=58` | `"elapsedMs"` |

이 대응표를 Collector 설정으로 옮긴 것이 [`otel-collector-values.yaml`](otel-collector-values.yaml) 의 `transform/normalize` 입니다.
