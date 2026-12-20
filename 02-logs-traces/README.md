# 실습 2. 로그 · 트레이스 수집 (Loki · OpenTelemetry · Tempo)

| | |
|---|---|
| **목표** | 로그와 트레이스를 모으는 파이프라인을 만들고, Java 앱이 트레이스를 내보내도록 설정한다 |
| **소요 시간** | 30분 |
| **끝나면** | 요청 한 건이 `loadgen → order → payment` 를 지나간 경로와 구간별 시간을 볼 수 있다 |

```
  [order] [payment] [loadgen]
     |  로그: 표준 출력(stdout)에 쓰면 노드의 파일(/var/log/pods/...)로 저장된다
     |  트레이스: OTLP 라는 표준 규격으로 직접 보낸다
     v
  [OpenTelemetry Collector]   노드마다 1개 (DaemonSet)
     |    - 로그 파일을 읽고 (file_log)
     |    - 어느 파드의 것인지 꼬리표를 붙이고 (k8s_attributes)
     |    - 저장소로 넘긴다 (OTLP)
     +----------- 로그 --------->  [Loki]
     +----------- 트레이스 ----->  [Tempo]
                                      \
                                       +--->  [Grafana]
```

| 구성 요소 | 역할 |
|---|---|
| **Loki** | 로그 저장소. "로그용 Prometheus". 레이블로 로그를 고르고 LogQL 로 검색한다 |
| **Tempo** | 트레이스 저장소. TraceQL 로 검색한다 |
| **OpenTelemetry Collector** | 수집기. 여러 곳에서 신호를 받아(receiver) 가공하고(processor) 여러 곳으로 보낸다(exporter) |
| **OTLP** | OpenTelemetry 가 정한 전송 규격. 메트릭 · 로그 · 트레이스를 같은 방식으로 주고받는다 |

```bash
cd ~/eks-monitoring-guide/02-logs-traces
```

---

## Step 1. 수집 파이프라인 설치하기

```bash
./1-install.sh
```

1~2분 걸립니다. Loki → Tempo → OpenTelemetry Collector 순서로 설치하고, Grafana 에 데이터 소스 두 개를 등록합니다.

스크립트가 대신 실행하는 명령:

```
helm upgrade --install loki  grafana-community/loki  --version 22.6.0  -n monitoring -f loki-values.yaml
helm upgrade --install tempo grafana-community/tempo --version 3.2.2   -n monitoring -f tempo-values.yaml
helm upgrade --install otel-collector open-telemetry/opentelemetry-collector --version 0.185.0 -n monitoring -f otel-collector-values.yaml
kubectl apply -f grafana-datasources.yaml
```

마지막에 파드 4개가 `Running` 으로 보이면 성공입니다.

```
NAME                         READY   STATUS    RESTARTS   AGE
loki-0                       2/2     Running   0          90s
otel-collector-agent-xxxxx   1/1     Running   0          10s      <- 노드마다 1개씩, 모두 2개
otel-collector-agent-yyyyy   1/1     Running   0          10s
tempo-0                      1/1     Running   0          40s
```

### Collector 설정 읽어 보기

[`otel-collector-values.yaml`](otel-collector-values.yaml) 의 핵심은 맨 아래 **파이프라인**입니다. "어디서 받아서 → 어떻게 가공해 → 어디로 보낸다" 를 신호별로 적습니다.

```yaml
service:
  pipelines:
    logs:
      receivers:  [otlp]                      # + file_log   (노드의 로그 파일 읽기)
      processors: [memory_limiter, batch]     # + k8s_attributes (파드 정보 붙이기)
      exporters:  [otlp_http/loki]            # Loki 로 보낸다
    traces:
      receivers:  [otlp]                      # 앱이 OTLP 로 보낸 트레이스
      processors: [memory_limiter, batch]
      exporters:  [otlp_grpc/tempo]           # Tempo 로 보낸다
```

`+` 로 적은 것은 차트의 **프리셋**(`presets.logsCollection`, `presets.kubernetesAttributes`)이 자동으로 넣어 주는 부분입니다.

> **Promtail 은 어디 갔나요?** Loki 의 전용 수집기였던 Promtail 은 2026년 3월에 지원이 끝났습니다.
> 지금은 OpenTelemetry Collector(또는 Grafana Alloy)로 수집하는 것이 표준입니다.
> Collector 하나로 로그와 트레이스를 함께 처리할 수 있다는 것도 장점입니다.

---

## Step 2. Grafana 에서 데이터 소스 확인하기

Grafana 왼쪽 메뉴 **Connections > Data sources** 로 들어갑니다. (화면을 한 번 새로 고침합니다)
`Prometheus` 옆에 `Loki` 와 `Tempo` 가 생겼으면 됩니다.

데이터 소스는 [`grafana-datasources.yaml`](grafana-datasources.yaml) 로 등록했습니다.
`grafana_datasource: "1"` 레이블이 붙은 ConfigMap 을 만들면 Grafana 가 알아서 읽어 갑니다.
화면에서 손으로 등록하는 것보다 **파일로 남겨 두는 편이 다시 만들기도, 검토하기도 쉽습니다.**

---

## Step 3. 로그 조회하기 (LogQL)

Grafana 왼쪽 메뉴 **Explore** → 위쪽 데이터 소스를 **Loki** 로 바꿉니다.
쿼리 입력창 오른쪽의 **Code** 를 누르고 아래 쿼리를 붙여 넣은 뒤 **Run query** (또는 `Shift + Enter`).

### 3-1. shop 네임스페이스의 모든 로그

```logql
{k8s_namespace_name="shop"}
```

- 중괄호 안은 Prometheus 와 똑같은 **레이블 선택**입니다. Loki 는 로그 내용이 아니라 **레이블만 색인**하므로 저렴합니다.
- 로그 한 줄을 **클릭**해 펼치면 그 로그에 붙은 정보(`k8s_pod_name`, `service_name` ...)가 보입니다.
  이것들은 앱이 넣은 것이 아니라 **Collector 의 `k8s_attributes` 가 붙여 준 것**입니다.
- 줄 끝에 `log_file_path=/var/log/pods/... log_iostream=stdout logtag=F scope_name=...` 이 붙어 보입니다.
  이것도 Collector 가 붙인 것으로, 조회에는 쓸모가 없습니다. 실습 3에서 지웁니다.

### 3-2. 서비스별로 보기

```logql
{service_name="order"}
```

```logql
{service_name="payment"}
```

두 서비스의 로그 **모양이 다르다**는 것을 눈여겨보세요.

`order` (글자 형식, 한국 시간, 레벨은 한 글자):

```
2026-12-21 14:03:22.123 I [5ead7f526d5cab10ed6978492b26baba/7e4e9913292d2310] OrderController - order received orderId=ORD-59d316f7 item=coffee amount=4500 method=card
```

`payment` (JSON, UTC, 레벨은 단어):

```json
{"@timestamp":"2026-12-21T05:03:22.337670677Z","@version":"1","message":"payment approved","logger_name":"shop.PaymentController","level":"INFO","traceId":"5ead7f526d5cab10ed6978492b26baba","spanId":"0ce712bf69e17356","orderId":"ORD-59d316f7","method":"card","amount":4500,"elapsedMs":50}
```

### 3-3. 글자로 걸러 내기

```logql
{k8s_namespace_name="shop"} |= "order received"
```

`|=` 는 "이 글자가 들어 있는 줄만". 리눅스의 `grep` 과 같습니다. (`!=` 는 반대)

### 3-4. 로그를 숫자로 바꾸기

서비스별 1분당 로그 줄 수:

```logql
sum by (service_name) (count_over_time({k8s_namespace_name="shop"}[1m]))
```

로그도 세면 메트릭이 됩니다. `rate()`, `sum by` 등 PromQL 에서 쓰던 것을 그대로 씁니다.

### 3-5. 지금 상태의 문제점 (실습 3에서 해결)

아래 쿼리는 "ERROR 수준의 로그만" 보려는 것입니다. 실행해 보세요.

```logql
{k8s_namespace_name="shop"} | detected_level="error"
```

결과가 맞는지 믿기 어렵습니다. 로그를 펼쳐 `detected_level` 값을 보면 `payment` 는 `info` 인데 `order` 는 전부 **`unknown`** 입니다.
Loki 가 `order` 의 한 글자짜리 레벨(`I`, `W`, `E`)을 알아보지 못하기 때문입니다.

| 하고 싶은 것 | 지금은 |
|---|---|
| 모든 서비스의 ERROR 로그만 보기 | 서비스마다 레벨 표기가 달라 한 번에 안 된다 |
| 주문 번호 하나로 두 서비스의 로그 모으기 | `orderId=ORD-...` (order) 와 `"orderId":"ORD-..."` (payment) 로 모양이 다르다 |
| 응답이 느렸던 요청의 로그만 보기 | `elapsedMs` 가 글자 속에 묻혀 있어 숫자로 비교할 수 없다 |

---

## Step 4. Java 앱의 트레이스 설정하기

로그는 앱을 건드리지 않고도 모을 수 있었습니다. **트레이스는 앱이 직접 만들어서 보내야 합니다.**

### 4-1. 앱에 이미 들어 있는 것

샘플 앱의 [`pom.xml`](../app/pom.xml) 에는 이 의존성이 들어 있습니다.

```xml
<dependency>
  <groupId>org.springframework.boot</groupId>
  <artifactId>spring-boot-starter-opentelemetry</artifactId>
</dependency>
```

이것 하나로 Spring Boot 가 다음을 자동으로 해 줍니다. **코드를 고칠 필요가 없습니다.**

| 자동으로 되는 일 | 설명 |
|---|---|
| 스팬 만들기 | HTTP 요청을 받을 때, 다른 서비스를 호출할 때마다 **스팬**(구간 기록)을 만든다 |
| 트레이스 ID 전파 | 다른 서비스를 호출할 때 `traceparent` 라는 HTTP 헤더에 트레이스 ID 를 실어 보낸다. 받은 쪽은 그 ID 를 이어서 쓴다 |
| 로그에 ID 넣기 | 로그를 찍을 때 쓸 수 있도록 현재의 트레이스 ID · 스팬 ID 를 MDC 에 넣어 둔다 |

그래서 지금도 `order` 의 로그에는 `[트레이스ID/스팬ID]` 가 찍히고 있습니다. 다만 **어디로 보낼지 알려 주지 않아서** 트레이스가 밖으로 나가지 않을 뿐입니다.

### 4-2. 지금 설정 확인하기

앱의 설정 파일은 ConfigMap `shop-config` 로 관리합니다. (파드 안의 `/app/config/application.yaml` 로 들어갑니다)

```bash
kubectl -n shop get configmap shop-config -o jsonpath='{.data.application\.yaml}'
```

```yaml
# 실습 1 단계: 트레이스는 아직 밖으로 내보내지 않는다. (실습 2에서 켠다)
logging:
  level:
    shop: INFO
```

### 4-3. 트레이스 설정 넣기

이번에 적용할 설정 파일을 봅니다.

```bash
cat shop-config.yaml
```

핵심은 이 부분입니다. (설명을 위해 주석을 번호로 바꿔 적었습니다)

```yaml
management:
  tracing:
    sampling:
      probability: 1.0        # ① 전체 요청 가운데 몇 % 를 기록할 것인가 (1.0 = 100%)
  opentelemetry:
    resource-attributes:      # ② 이 서비스가 보내는 모든 트레이스에 붙는 꼬리표
      "[deployment.environment.name]": lab
      "[service.version]": ${APP_VERSION:1.0}
    tracing:
      export:
        otlp:                 # ③ 어디로 보낼 것인가: OpenTelemetry Collector
          endpoint: http://otel-collector.monitoring.svc.cluster.local:4318/v1/traces
```

| 설정 | 설명 |
|---|---|
| ① `management.tracing.sampling.probability` | **샘플링 비율.** Spring Boot 의 기본값은 `0.1` (10%)입니다. 모든 요청을 기록하면 비용이 크기 때문입니다. 실습에서는 전부 보려고 `1.0` 으로 둡니다 |
| ② `management.opentelemetry.resource-attributes` | **리소스 속성.** "누가 보냈는가" 를 나타냅니다. 서비스 이름(`service.name`)은 `spring.application.name` 에서 자동으로 채워집니다 |
| ③ `management.opentelemetry.tracing.export.otlp.endpoint` | **보낼 곳.** 이 값이 없으면 트레이스를 만들기만 하고 버립니다 |

적용합니다. ConfigMap 을 바꾸고 앱 세 개를 다시 시작합니다. (1~2분)

```bash
./2-enable-tracing.sh
```

> Spring Boot 는 **시작할 때** 설정 파일을 읽습니다. 그래서 ConfigMap 만 바꿔서는 반영되지 않고 파드를 다시 띄워야 합니다.
> 스크립트는 `kubectl -n shop rollout restart` 로 새 파드가 준비된 뒤에 옛 파드를 내리므로 서비스는 끊기지 않습니다.

---

## Step 5. 트레이스 조회하기 (TraceQL)

1분쯤 기다린 뒤, Grafana **Explore** → 데이터 소스를 **Tempo** 로 바꿉니다.

### 5-1. 검색해서 열어 보기

**Query type** 을 `Search` 로 두고 **Service Name** 에서 `order` 를 고른 뒤 **Run query**.
목록에서 Trace ID 하나를 클릭하면 오른쪽에 트레이스가 펼쳐집니다.

```
shop/loadgen  http post                               |████████████████████████████| 41 ms
   shop/order  http post /api/orders                    |██████████████████████████|  37 ms
      shop/order  http post        (payment 호출)         |███████████████████████|   33 ms
         shop/payment  http post /api/payments              |███████████████████|     28 ms
            shop/payment  pg.approve                          |████████████████|      25 ms
```

- 왼쪽의 `shop/order` 는 **네임스페이스/서비스 이름**, 그 옆이 **스팬 이름**입니다.
- 막대 하나가 **스팬**입니다. 막대의 길이가 그 구간에서 걸린 시간입니다.
- 서비스 세 개를 지나갔지만 **트레이스 ID 는 하나**입니다. `traceparent` 헤더로 이어졌기 때문입니다.
- 스팬을 클릭해 **Span Attributes** 를 펼치면 `method`, `uri`, `status` 가, **Resource Attributes** 를 펼치면 `service.name`, `service.version`, `k8s.pod.name` 등이 보입니다.
- 맨 아래 `pg.approve` 는 자동으로 만들어진 것이 아니라 [앱 코드에서 직접 만든 스팬](../app/src/main/java/shop/PgSimulator.java)입니다. `payment.method` 속성이 붙어 있습니다.

### 5-2. TraceQL 로 찾기

**Query type** 을 `TraceQL` 로 바꾸고 아래 쿼리를 넣어 봅니다.

order 서비스를 지나간 트레이스:

```traceql
{resource.service.name="order"}
```

100ms 넘게 걸린 주문:

```traceql
{resource.service.name="order" && name="http post /api/orders" && duration > 100ms}
```

오류로 끝난 스팬이 있는 트레이스 (loadgen 이 일부러 보낸 잘못된 요청들입니다):

```traceql
{status=error}
```

포인트로 결제한 요청:

```traceql
{span.payment.method="point"}
```

| TraceQL 문법 | 뜻 |
|---|---|
| `resource.xxx` | 리소스 속성 (누가 보냈나): `resource.service.name`, `resource.k8s.pod.name` |
| `span.xxx` | 스팬 속성 (무슨 일이었나): `span.uri`, `span.status`, `span.payment.method` |
| `name`, `duration`, `status` | 스팬의 이름, 걸린 시간, 성공/실패 |

> **메트릭과 무엇이 다른가요?** 실습 1의 `histogram_quantile` 은 "p95 가 0.09초" 라는 **요약**만 알려 줍니다.
> 트레이스는 "**이** 요청이 **이** 구간에서 0.4초 걸렸다" 는 **개별 사실**을 알려 줍니다.

---

## Step 6. 로그와 트레이스를 손으로 이어 보기

트레이스를 켠 뒤로는 같은 요청의 로그와 트레이스가 **같은 트레이스 ID** 를 갖습니다.

1. **Explore > Loki** 에서 `{service_name="order"} |= "order received"` 를 실행하고, 로그 한 줄에서 대괄호 안의 32글자(트레이스 ID)를 복사합니다.

```
2026-12-21 14:03:22.123 I [5ead7f526d5cab10ed6978492b26baba/7e4e9913292d2310] OrderController - order received ...
                           └──────────── 이 부분 ───────────┘
```

2. **Explore > Tempo** 로 가서 **Query type** 을 `TraceQL` 로 두고, 입력창에 복사한 ID 만 붙여 넣은 뒤 **Run query**.
3. 그 요청의 트레이스가 열립니다.

됩니다. 하지만 **복사해서 붙여 넣는 것은 번거롭습니다.** 장애 대응 중에는 이런 일을 수십 번 해야 합니다.
실습 4에서 클릭 한 번으로 넘어가게 만듭니다.

---

## Step 7. CloudWatch Logs 살펴보기 (강사 시연 / 선택)

지금까지는 클러스터 **안**에 직접 설치한 도구를 썼습니다. AWS 가 관리해 주는 **CloudWatch Logs** 도 같은 역할을 합니다.
EKS 에서 가장 손쉽게 볼 수 있는 것은 **컨트롤 플레인 로그**(API 서버, 감사 로그)입니다. 이 로그는 우리가 만든 노드에 없으므로 Collector 로는 모을 수 없고, CloudWatch 로만 볼 수 있습니다.

### 7-1. 컨트롤 플레인 로그 켜기

```bash
eksctl utils update-cluster-logging --cluster eks-monitoring-test-prod-cluster --region ap-northeast-2 --enable-types api,audit --approve
```

30초쯤 걸립니다. CloudWatch 에 로그 그룹 `/aws/eks/eks-monitoring-test-prod-cluster/cluster` 가 생깁니다.
로그는 **켠 뒤에 일어난 일부터** 기록됩니다. 기록될 거리를 하나 만듭니다.

```bash
kubectl -n shop rollout restart deploy/loadgen
```

### 7-2. Logs Insights 로 조회하기

1~2분 기다린 뒤 조회합니다.

1. AWS 콘솔 → **CloudWatch** → 왼쪽 메뉴 **로그 > Logs Insights**
2. 로그 그룹에서 `/aws/eks/eks-monitoring-test-prod-cluster/cluster` 선택
3. 아래 쿼리를 넣고 **쿼리 실행**

"shop 네임스페이스에서 **사람이** 최근에 무엇을 바꿨는가" (감사 로그):

```
fields @timestamp, user.username, verb, objectRef.resource, objectRef.name
| filter @logStream like /kube-apiserver-audit/
| filter objectRef.namespace = "shop" and verb in ["create", "update", "patch", "delete"]
| filter user.username not like /^system:/
| sort @timestamp desc
| limit 20
```

| user.username | verb | objectRef.resource | objectRef.name |
|---|---|---|---|
| `arn:aws:sts::123456789012:assumed-role/...bastion.../i-0abc...` | patch | deployments | loadgen |

방금 실행한 `rollout restart` 가 "bastion 의 역할이 `loadgen` 디플로이먼트를 `patch` 했다" 로 기록되어 있습니다.
**"장애 직전에 누가 무엇을 배포했는가"** 를 확인할 때 쓰는 로그입니다.

- `filter user.username not like /^system:/` 줄을 지우고 다시 실행해 보세요. 쿠버네티스 자신(컨트롤러, 노드)이 한 일까지 전부 나옵니다. 사람이 한 번 `patch` 하면 시스템이 그 뒤로 수십 가지 일을 합니다.

### 7-3. Loki 와 CloudWatch Logs 비교

| | Loki | CloudWatch Logs |
|---|---|---|
| 운영 | 직접 설치 · 운영 | AWS 가 관리 (설치할 것 없음) |
| 비용 | 저장소(S3) 비용 + 운영 인력 | 수집량(GB)과 조회량에 따라 과금 |
| 쿼리 | LogQL (레이블 기반, PromQL 과 닮음) | Logs Insights (SQL 과 닮음) |
| 잘 맞는 곳 | 앱 로그, Grafana 에서 메트릭 · 트레이스와 함께 볼 때 | AWS 서비스 로그(EKS 컨트롤 플레인, Lambda, ALB ...), 감사 · 보관 |

앱 로그를 CloudWatch 로 보내고 싶다면 EKS 애드온 **Amazon CloudWatch Observability** (Fluent Bit 기반)를 설치하거나,
Collector 의 exporter 를 `awscloudwatchlogs` 로 바꾸면 됩니다. **수집기(Collector)는 그대로 두고 보낼 곳만 바꿀 수 있다**는 것이 OpenTelemetry 의 장점입니다.

> 컨트롤 플레인 로그는 수집량만큼 요금이 나옵니다. 실습이 끝나면 [정리](../99-cleanup/README.md) 스크립트가 로그 그룹을 지웁니다.

---

## 정리

- **로그**는 앱이 표준 출력에 쓰기만 하면 Collector 가 노드의 파일에서 읽어 간다. 앱을 고칠 필요가 없다.
- **트레이스**는 앱이 만들어 보내야 한다. Spring Boot 는 의존성 하나와 설정 세 줄(샘플링 비율, 리소스 속성, 보낼 곳)이면 된다.
- 서비스 사이에서는 `traceparent` 헤더로 트레이스 ID 가 이어진다.
- 수집은 됐지만 **로그 형식이 서비스마다 달라 한 번에 검색하기 어렵다.** → 실습 3

다음: [실습 3. 스키마 설계와 로그 정규화](../03-normalize/README.md)

---

## 선택 실습. 샘플링 비율 바꿔 보기

운영 환경에서는 모든 요청을 기록하지 않습니다. 10% 만 기록하도록 바꿔 봅니다.

```bash
sed 's/probability: 1.0/probability: 0.1/' shop-config.yaml | kubectl apply -f -
```

```bash
kubectl -n shop rollout restart deploy/loadgen deploy/order deploy/payment
```

2분쯤 뒤 **Explore > Tempo** 에서 검색해 보면 트레이스가 눈에 띄게 드물어집니다.
반면 **Loki** 의 로그에는 여전히 모든 요청에 트레이스 ID 가 찍혀 있습니다. 기록되지 않은 요청의 ID 로 Tempo 를 찾으면 나오지 않습니다.

> 샘플링 여부는 **맨 처음 요청을 받은 서비스**(여기서는 loadgen)가 정하고, 뒤의 서비스들은 그 결정을 따릅니다.
> 그래야 "절반만 기록된 트레이스" 가 생기지 않습니다.

**다음 실습을 위해 반드시 원래대로(100%) 되돌립니다.**

```bash
./2-enable-tracing.sh
```

---

## 문제 해결

| 증상 | 확인할 것 |
|---|---|
| Grafana 에 Loki / Tempo 데이터 소스가 안 보인다 | 1분 기다린 뒤 브라우저 새로 고침. `kubectl -n monitoring get configmap lab-datasources` 로 등록됐는지 확인 |
| Loki 쿼리 결과가 없다 | 오른쪽 위 시간 범위가 `Last 1 hour` 등 최근으로 되어 있는지 확인. Collector 는 **설치된 뒤에 찍힌 로그부터** 수집한다 |
| Tempo 에 트레이스가 없다 | `./2-enable-tracing.sh` 실행 후 1분 기다렸는지 확인. `kubectl -n shop logs deploy/order --tail=20` 에 `Failed to export` 가 반복되면 강사에게 문의 |
| Collector 상태를 보고 싶다 | `kubectl -n monitoring logs daemonset/otel-collector-agent --tail=30` |
