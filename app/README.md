# 샘플 앱 : shop

실습에서 관측 대상으로 쓰는 작은 Spring Boot 프로그램입니다.
**JAR 파일 하나**를 역할(프로필)만 바꿔 세 개의 서비스로 띄웁니다.

```
 [loadgen]  --- POST /api/orders ------>  [order]  --- POST /api/payments --->  [payment] --- (가상의 외부 PG)
 가짜 손님       GET  /api/orders/{id}     주문 API                              결제 API
 (초당 5건)      GET  /api/items
```

| 서비스 | 프로필 (`SPRING_PROFILES_ACTIVE`) | 하는 일 |
|---|---|---|
| `loadgen` | `loadgen` | 1초에 5번 요청을 보낸다. 70% 주문, 20% 주문 조회, 10% 상품 목록. 잘못된 결제 수단(400)과 없는 주문 조회(404)도 조금 섞는다 |
| `order` | `order` | 주문을 받아 `payment` 를 호출한다. 결제가 실패하면 502, 응답이 없으면 504 를 돌려준다 |
| `payment` | `payment` | 위험 거래 검사(`riskCheck`) 후 PG 승인(`pg.approve`)을 흉내 낸다 |

---

## 관측과 관련된 코드

| 파일 | 볼 만한 부분 |
|---|---|
| [`pom.xml`](pom.xml) | 관측 관련 의존성 세 가지 (아래 표) |
| [`application.yaml`](src/main/resources/application.yaml) | 지표 공개 주소, 히스토그램 버킷, 서비스별 로그 형식 |
| [`ShopApplication.java`](src/main/java/shop/ShopApplication.java) | 헬스 체크 요청(`/actuator/...`)은 트레이스로 남기지 않도록 거르는 설정 |
| [`OrderController.java`](src/main/java/shop/OrderController.java) | 커스텀 지표 `shop_orders_total`, 글자 형식 로그 |
| [`PaymentController.java`](src/main/java/shop/PaymentController.java) | 키-값을 붙인 구조화 로그 (`log.atInfo().addKeyValue(...)`) |
| [`PgSimulator.java`](src/main/java/shop/PgSimulator.java) | 직접 만든 스팬과 지표 `pg.approve` (`Observation` API), 결함 주입 스위치 |

### 의존성

| 의존성 | 넣으면 생기는 것 |
|---|---|
| `spring-boot-starter-actuator` | `/actuator/health`, `/actuator/prometheus` 같은 운영용 주소 |
| `micrometer-registry-prometheus` | Prometheus 형식의 지표 페이지. HTTP 요청 수 · 응답 시간, JVM 메모리 등이 자동으로 측정된다 |
| `spring-boot-starter-opentelemetry` | 트레이스 생성과 전파(W3C `traceparent` 헤더), OTLP 로 내보내기, 로그에 트레이스 ID 넣기(MDC) |

코드에 트레이스를 위한 내용은 거의 없습니다. HTTP 요청을 받을 때와 다른 서비스를 호출할 때의 스팬은
Spring Boot 가 자동으로 만들고, 서비스 사이에 트레이스 ID 를 넘기는 것도 자동입니다.
직접 만든 스팬은 `pg.approve` 하나뿐입니다.

### 로그 형식이 서비스마다 다른 이유

일부러 그렇게 만들었습니다. 실습 3에서 이것을 한 형식으로 맞춥니다.

| 서비스 | 형식 | 예 |
|---|---|---|
| `order` | 옛날식 글자 로그. 한국 시간, 레벨은 한 글자 | `2026-12-21 14:03:22.123 I [트레이스ID/스팬ID] OrderController - order received orderId=ORD-1a2b3c4d ...` |
| `payment`, `loadgen` | JSON 구조화 로그. UTC, 레벨은 단어 | `{"@timestamp":"2026-12-21T05:03:22.2Z","level":"INFO","message":"payment approved","traceId":"...","orderId":"ORD-1a2b3c4d",...}` |

---

## 설정 바꾸는 방법

Spring Boot 는 실행 위치의 `config/application.yaml` 을 JAR 안의 설정보다 우선해서 읽습니다.
쿠버네티스에서는 ConfigMap `shop-config` 를 `/app/config/application.yaml` 로 마운트해 두었으므로,
**ConfigMap 을 바꾸고 파드를 다시 시작하면** 설정이 바뀝니다. 실습 2, 3에서 이 방법으로 트레이스와 로그 설정을 바꿉니다.

### 결함 주입 스위치 (payment)

실습 5, 6에서 장애를 흉내 낼 때 쓰는 환경 변수입니다. 기본값은 모두 "결함 없음" 입니다.

| 환경 변수 | 뜻 |
|---|---|
| `FAULT_LATENCY_MS`, `FAULT_LATENCY_RATE` | PG 응답을 지정한 비율의 요청에서 지정한 시간(ms)만큼 늦춘다 |
| `FAULT_ERROR_RATE`, `FAULT_ERROR_METHOD` | 지정한 비율의 요청을 실패시킨다. 결제 수단을 지정하면 그 수단만 실패한다 |
| `FAULT_CPU_MS`, `FAULT_CPU_RATE` | 위험 거래 검사에서 지정한 비율의 요청이 지정한 시간(ms)만큼 CPU 를 쓴다 |

---

## 직접 빌드하기

실습에서는 미리 빌드해 둔 [`dist/shop-app.jar`](dist) 를 그대로 씁니다. 소스를 고쳐 다시 빌드하려면 JDK 17 이상과 Maven 이 필요합니다.

```bash
mvn -DskipTests package
```

```bash
cp target/shop-app.jar dist/shop-app.jar
```

내 PC 에서 실행해 보기 (터미널 두 개):

```bash
SPRING_PROFILES_ACTIVE=payment SERVER_PORT=8081 java -jar dist/shop-app.jar
```

```bash
SPRING_PROFILES_ACTIVE=order PAYMENT_URL=http://localhost:8081 java -jar dist/shop-app.jar
```

```bash
curl -X POST localhost:8080/api/orders -H "Content-Type: application/json" -d '{"item":"coffee","amount":4500,"method":"card"}'
```

```bash
curl -s localhost:8080/actuator/prometheus | grep http_server_requests
```
