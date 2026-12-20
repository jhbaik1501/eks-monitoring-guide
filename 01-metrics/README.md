# 실습 1. 지표 수집 (Prometheus · Grafana)

| | |
|---|---|
| **목표** | Prometheus 와 Grafana 를 설치하고, 샘플 앱의 지표를 수집해 RED 지표를 쿼리한다 |
| **소요 시간** | 30분 |
| **끝나면** | "초당 요청 수 / 오류 비율 / 응답 시간" 을 PromQL 로 직접 뽑을 수 있다 |

```
   [loadgen] --> [order] --> [payment]        각 앱이 /actuator/prometheus 주소로 지표를 공개
        \           |           /
         \          |          /   15초마다 긁어 감 (scrape)
          v         v         v
              [Prometheus]  <---  [node-exporter] (노드의 CPU, 메모리, 디스크)
                    |       <---  [kube-state-metrics] (파드, 디플로이먼트 상태)
                    v
               [Grafana]
```

모든 명령은 bastion 터미널에서 실행합니다. 먼저 이 실습의 폴더로 이동합니다.

```bash
cd ~/eks-monitoring-guide/01-metrics
```

---

## Step 1. Prometheus 와 Grafana 설치하기

```bash
./1-install-prometheus.sh
```

1~2분 걸립니다. 마지막에 접속 주소와 Grafana 비밀번호가 출력됩니다.

스크립트가 대신 실행하는 명령은 다음과 같습니다. (직접 입력할 필요는 없습니다)

```
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
kubectl create namespace monitoring
helm upgrade --install prometheus-stack prometheus-community/kube-prometheus-stack \
     --version 96.9.1 -n monitoring -f prometheus-values.yaml
aws ec2 authorize-security-group-ingress ... --port 30001-30002     # 브라우저 접속용 포트 열기
```

`kube-prometheus-stack` 은 아래 구성 요소를 한 번에 설치해 주는 차트입니다.

| 구성 요소 | 역할 |
|---|---|
| Prometheus | 지표를 주기적으로 긁어 와서(scrape) 저장하고, 쿼리(PromQL)에 답한다 |
| Grafana | 지표를 그래프와 대시보드로 보여 준다 |
| node-exporter | 노드(서버)의 CPU · 메모리 · 디스크 · 네트워크 지표를 공개한다 |
| kube-state-metrics | 파드 · 디플로이먼트 같은 쿠버네티스 리소스의 상태를 지표로 공개한다 |
| Prometheus Operator | `ServiceMonitor`, `PrometheusRule` 같은 리소스를 읽어 Prometheus 설정을 자동으로 만든다 |

설정 파일 [`prometheus-values.yaml`](prometheus-values.yaml) 에서 눈여겨볼 부분:

| 설정 | 뜻 |
|---|---|
| `service.type: NodePort`, `nodePort: 30001 / 30002` | 노드의 공인 IP 와 이 포트로 브라우저에서 바로 접속한다 |
| `scrapeInterval: 15s` | 15초마다 지표를 긁어 온다 |
| `serviceMonitorSelectorNilUsesHelmValues: false` | 클러스터 안의 **모든** ServiceMonitor 를 수집 대상으로 삼는다 |
| `enableFeatures: [exemplar-storage]` | 지표에 트레이스 ID 를 함께 저장한다 (실습 4에서 사용) |

---

## Step 2. 접속하기

접속 정보를 다시 보고 싶을 때는 언제든 아래 명령을 실행합니다.

```bash
./info.sh
```

```
--------------------------------------------------
Prometheus & Grafana 접속 정보 (어느 노드 주소로 접속해도 같습니다)
--------------------------------------------------
Prometheus: http://3.3x.xxx.xxx:30001
Grafana:    http://3.3x.xxx.xxx:30002
--------------------------------------------------
...
Grafana 로그인 ID: admin
Grafana 비밀번호:  (긴 무작위 문자열)
```

1. 출력된 **Prometheus** 주소 하나를 브라우저 새 탭에서 엽니다.
2. 출력된 **Grafana** 주소 하나를 또 다른 탭에서 열고, ID `admin` 과 출력된 비밀번호로 로그인합니다.

> 주소는 `https` 가 아니라 **`http://`** 로 시작합니다. 브라우저가 `https` 로 바꿔 버리면 접속되지 않습니다.
> 두 탭은 실습이 끝날 때까지 계속 열어 둡니다.

---

## Step 3. Prometheus 둘러보기

### 3-1. 무엇을 긁어 오고 있는지 보기

Prometheus 화면 위쪽 메뉴 **Status > Target health** 로 들어갑니다.
`node-exporter`, `kubelet`, `kube-state-metrics` 등 수집 대상(target)이 `UP` 으로 보입니다.

### 3-2. 첫 번째 쿼리

위쪽 메뉴 **Query** 로 돌아와 입력창에 아래를 넣고 **Execute** 를 누릅니다.

```promql
up
```

수집 대상마다 한 줄씩 나오고 값이 `1` 이면 살아 있는 것입니다. 중괄호 안의 `job="..."`, `instance="..."` 같은 것을 **레이블(label)** 이라고 합니다.
레이블로 원하는 것만 골라낼 수 있습니다.

```promql
up{job="node-exporter"}
```

### 3-3. 노드 CPU 사용률

**Graph** 탭을 눌러 그래프로 봅니다.

```promql
100 * (1 - avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[2m])))
```

- `node_cpu_seconds_total` 은 계속 늘어나기만 하는 숫자(**카운터**)입니다. CPU 가 각 상태(mode)로 보낸 시간을 초 단위로 누적합니다.
- `rate(...[2m])` 는 "최근 2분 동안 1초에 얼마나 늘었는가" 입니다. 카운터는 항상 `rate()` 로 감싸서 봅니다.
- `mode="idle"` (쉬는 시간) 의 비율을 1 에서 빼면 사용률이 됩니다.

---

## Step 4. 샘플 앱 배포하기

지금까지 본 것은 인프라의 지표입니다. 이제 **우리가 만든 서비스**의 지표를 수집해 봅니다.

### 샘플 앱 소개

커피를 주문하는 아주 작은 쇼핑몰입니다. Spring Boot 로 만든 프로그램 하나를 역할만 바꿔 세 개로 띄웁니다.

```
 [loadgen]  --- POST /api/orders ------>  [order]  --- POST /api/payments --->  [payment] --- (가상의 외부 PG)
 가짜 손님       GET  /api/orders/{id}     주문 API                              결제 API
 (초당 5건)      GET  /api/items
```

| 서비스 | 역할 |
|---|---|
| `loadgen` | 가짜 손님. 1초에 5번씩 주문 · 조회 요청을 보낸다. 일부러 잘못된 요청(400, 404)도 조금 섞는다 |
| `order` | 주문을 받아 `payment` 에 결제를 요청한다 |
| `payment` | 결제를 처리한다 (외부 PG 사를 호출하는 것을 흉내 낸다) |

소스 코드는 [`app/`](../app/README.md) 폴더에 있습니다.

### 4-1. 이미지를 만들어 ECR 에 올리기

```bash
./2-build-app.sh
```

1분쯤 걸립니다. 스크립트가 하는 일:

1. 내 계정의 ECR 에 `shop-app` 저장소를 만든다
2. `app/Dockerfile` 로 이미지를 만든다 (미리 빌드해 둔 `app/dist/shop-app.jar` 를 Java 21 이미지에 넣는다)
3. ECR 로 올린다(push)

마지막 줄에 `[확인] 완료: (계정번호).dkr.ecr.ap-northeast-2.amazonaws.com/shop-app:1.0` 이 나오면 성공입니다.

### 4-2. 클러스터에 배포하기

```bash
./3-deploy-app.sh
```

1~2분 걸립니다. [`shop.yaml`](shop.yaml) 을 클러스터에 적용하고, Grafana 대시보드 하나를 등록합니다.

배포된 것을 확인합니다.

```bash
kubectl -n shop get pods
```

```
NAME                       READY   STATUS    RESTARTS   AGE
loadgen-xxxxxxxxxx-xxxxx   1/1     Running   0          1m
order-xxxxxxxxxx-xxxxx     1/1     Running   0          1m
payment-xxxxxxxxxx-xxxxx   1/1     Running   0          1m
```

### 4-3. 앱이 공개하는 지표를 직접 보기

Prometheus 가 긁어 가는 원본이 어떻게 생겼는지 봅니다.

```bash
kubectl get --raw "/api/v1/namespaces/shop/services/order:http/proxy/actuator/prometheus" | grep -E "^(# TYPE )?http_server_requests_seconds" | head -20
```

```
# TYPE http_server_requests_seconds histogram
http_server_requests_seconds_bucket{error="none",exception="none",method="POST",outcome="SUCCESS",status="201",uri="/api/orders",version="1.0",le="0.05"} 112
http_server_requests_seconds_bucket{error="none",exception="none",method="POST",outcome="SUCCESS",status="201",uri="/api/orders",version="1.0",le="0.1"} 305
http_server_requests_seconds_bucket{...,le="0.2"} 310
...
http_server_requests_seconds_bucket{...,le="+Inf"} 310
http_server_requests_seconds_count{error="none",exception="none",method="POST",outcome="SUCCESS",status="201",uri="/api/orders",version="1.0"} 310
http_server_requests_seconds_sum{error="none",exception="none",method="POST",outcome="SUCCESS",status="201",uri="/api/orders",version="1.0"} 21.57
```

(줄의 순서와 숫자는 사람마다 다릅니다)

| 줄 | 뜻 |
|---|---|
| `..._bucket{..., le="0.1"} 305` | 0.1초 **이하**로 끝난 요청이 지금까지 305건 (히스토그램. Step 6 의 p95 계산에 쓴다) |
| `..._count{...} 310` | 지금까지 받은 요청 수 |
| `..._sum{...} 21.57` | 그 요청들에 걸린 시간의 합(초) |

그냥 **글자**입니다. `이름{레이블} 값` 이 줄줄이 적혀 있고, Prometheus 는 15초마다 이 페이지를 읽어 갈 뿐입니다.
Spring Boot 는 `spring-boot-starter-actuator` 와 `micrometer-registry-prometheus` 의존성만 넣으면 이 페이지를 자동으로 만들어 줍니다.

---

## Step 5. Prometheus 가 앱을 찾는 방법: ServiceMonitor

앱을 배포했을 뿐인데 Prometheus 는 어떻게 긁어 갈 대상을 알았을까요? `shop.yaml` 맨 아래에 있는 이 리소스 덕분입니다.

```yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: shop
  namespace: shop
spec:
  selector:
    matchLabels:
      app.kubernetes.io/part-of: shop     # 이 레이블이 붙은 Service 를 찾아서
  endpoints:
    - port: http
      path: /actuator/prometheus          # 이 주소를
      interval: 15s                       # 15초마다 긁어 간다
```

Prometheus 화면의 **Status > Target health** 를 새로 고침하면 `serviceMonitor/shop/shop/0` 이 생겼고, 그 안에 3개가 `UP` 으로 보입니다.

쿼리로도 확인합니다. (**Query** 메뉴)

```promql
up{namespace="shop"}
```

`job="order"`, `job="payment"`, `job="loadgen"` 세 줄이 나오면 수집이 되고 있는 것입니다.

---

## Step 6. PromQL 로 RED 지표 뽑기

서비스의 상태는 세 가지 숫자로 요약할 수 있습니다. 머리글자를 따서 **RED** 라고 부릅니다.

| | 뜻 | 질문 |
|---|---|---|
| **R**ate | 초당 요청 수 | 지금 얼마나 바쁜가 |
| **E**rrors | 실패한 요청의 비율 | 얼마나 실패하고 있는가 |
| **D**uration | 응답 시간 | 얼마나 느린가 |

아래 쿼리를 Prometheus 의 **Query** 화면에 하나씩 넣어 보세요. **Graph** 탭으로 보면 더 잘 보입니다.

### 6-0. 원본 지표

```promql
http_server_requests_seconds_count{namespace="shop", job="order"}
```

`uri`, `method`, `status` 조합마다 한 줄씩 나옵니다. 값은 "지금까지 받은 요청 수" 라서 계속 늘어나기만 합니다.

### 6-1. Rate: 초당 요청 수

```promql
sum by (job) (rate(http_server_requests_seconds_count{namespace="shop", uri=~"/api/.*"}[1m]))
```

- `uri=~"/api/.*"` : `/api/` 로 시작하는 요청만 (`=~` 는 정규식 일치)
- `rate(...[1m])` : 최근 1분 동안의 초당 증가량
- `sum by (job)` : 서비스(job)별로 합친다

`order` 는 약 5, `payment` 는 약 3.4 가 나옵니다. (loadgen 이 초당 5건을 보내고, 그중 약 70% 가 주문 생성이라 결제까지 갑니다)

### 6-2. Errors: 상태 코드별 요청 수와 오류 비율

```promql
sum by (status) (rate(http_server_requests_seconds_count{namespace="shop", job="order", uri=~"/api/.*"}[1m]))
```

`201`(주문 생성 성공)이 가장 많고, `200`(조회 성공)이 그다음입니다. `400`, `404` 도 조금 섞여 있습니다. (loadgen 이 일부러 섞은 잘못된 요청입니다)

전체 가운데 4xx 가 차지하는 비율:

```promql
sum(rate(http_server_requests_seconds_count{namespace="shop", job="order", uri=~"/api/.*", status=~"4.."}[1m])) / sum(rate(http_server_requests_seconds_count{namespace="shop", job="order", uri=~"/api/.*"}[1m]))
```

`0.02` ~ `0.03` (2~3%)이 나옵니다. **비율 = 일부의 rate ÷ 전체의 rate** 라는 모양을 기억해 두세요. 실습 5의 SLO 도 같은 모양입니다.

### 6-3. Duration: 응답 시간

평균 응답 시간(초):

```promql
sum(rate(http_server_requests_seconds_sum{namespace="shop", job="order", uri="/api/orders"}[1m])) / sum(rate(http_server_requests_seconds_count{namespace="shop", job="order", uri="/api/orders"}[1m]))
```

95 퍼센타일(p95) 응답 시간. "요청 100건 가운데 95건은 이 시간 안에 끝난다" 는 뜻입니다.

```promql
histogram_quantile(0.95, sum by (le) (rate(http_server_requests_seconds_bucket{namespace="shop", job="order", uri="/api/orders"}[1m])))
```

- `_bucket` 지표의 `le="0.1"` 은 "0.1초 **이하**로 끝난 요청의 누적 개수" 입니다. 이런 지표를 **히스토그램**이라고 합니다.
- `histogram_quantile()` 은 버킷들을 보고 퍼센타일을 추정합니다.
- 평균은 느린 요청 몇 건을 가려 버립니다. 사용자가 겪는 품질은 **p95, p99** 로 봅니다.

### 6-4. 앱이 직접 만든 지표 (커스텀 메트릭)

앱 코드에서 직접 센 **비즈니스 지표**도 같은 방식으로 수집됩니다.

주문 처리 결과:

```promql
sum by (result) (rate(shop_orders_total{namespace="shop"}[1m]))
```

결제 수단별 PG 호출 수:

```promql
sum by (payment_method) (rate(pg_approve_seconds_count{namespace="shop"}[1m]))
```

`card`, `bank`, `point` 세 가지가 나옵니다. 이 지표는 실습 6에서 결정적인 단서가 됩니다.

> **레이블에 넣으면 안 되는 것**: 주문 번호, 사용자 ID 처럼 값의 종류가 끝없이 늘어나는 것.
> 레이블 값의 조합마다 시계열이 하나씩 생기므로 Prometheus 의 메모리가 감당하지 못합니다. (카디널리티 문제)
> `payment_method` 처럼 종류가 몇 개로 정해진 것만 레이블로 씁니다.

---

## Step 7. Grafana 대시보드

Grafana 탭으로 이동합니다.

### 7-1. 기본 제공 대시보드

왼쪽 메뉴 **Dashboards** 를 열면 차트가 함께 설치해 준 대시보드가 여러 개 있습니다.

| 대시보드 | 볼 수 있는 것 |
|---|---|
| **Node Exporter / Nodes** | 노드의 CPU · 메모리 · 디스크 · 네트워크 |
| **Kubernetes / Compute Resources / Namespace (Pods)** | 네임스페이스 안 파드들의 CPU · 메모리. 위쪽 `namespace` 를 `shop` 으로 바꿔 보세요 |
| **Kubernetes / Compute Resources / Pod** | 파드 하나의 CPU · 메모리와 요청량(request) · 한도(limit) |

### 7-2. Shop / RED 대시보드

**Dashboards** 에서 `Shop / RED` 를 엽니다. 방금 PromQL 로 직접 뽑아 본 것들이 패널로 모여 있습니다.

- 윗줄: Rate / Errors / Duration
- 가운뎃줄: 상태 코드별 요청 수, 결제 수단별 PG 호출, 주문 처리 결과
- 아랫줄: 파드의 CPU 사용량, CPU 스로틀링, 메모리 (자원 상태)

패널 제목 옆 **⋮ > Edit** 를 누르면 그 패널이 어떤 쿼리로 그려지는지 볼 수 있습니다.

> 이 대시보드는 실습 6(게임데이)까지 계속 씁니다. 브라우저 즐겨찾기에 추가해 두세요.

### 7-3. 직접 쿼리해 보기 (Explore)

왼쪽 메뉴 **Explore** → 위쪽 데이터 소스가 `Prometheus` 인지 확인 → 쿼리 입력창 오른쪽의 **Code** 를 누른 뒤 아래 쿼리를 붙여 넣고 **Run query**.

```promql
sum by (uri, status) (rate(http_server_requests_seconds_count{namespace="shop", job="order"}[1m]))
```

Explore 는 대시보드를 만들지 않고 그때그때 쿼리해 보는 화면입니다. 장애 대응 때 가장 많이 쓰게 됩니다.

---

## 정리

- Prometheus 는 앱이 공개한 **글자로 된 지표 페이지**를 주기적으로 긁어 간다. 무엇을 긁을지는 `ServiceMonitor` 로 알려 준다.
- 카운터는 `rate()` 로, 비율은 `일부 ÷ 전체` 로, 응답 시간은 `histogram_quantile()` 로 본다.
- 서비스 상태는 **RED** (Rate, Errors, Duration), 자원 상태는 CPU · 메모리 같은 사용량으로 본다.
- 메트릭은 "무엇이, 언제부터" 를 빠르게 알려 주지만, **어느 요청이 왜 실패했는지는 알려 주지 않는다.** → 실습 2

다음: [실습 2. 로그 · 트레이스 수집](../02-logs-traces/README.md)

---

## 선택 실습. Grafana 로 노드 CPU 알람 만들기

시간이 남을 때 해 봅니다. 건너뛰어도 뒤의 실습에 영향이 없습니다.

### 1) 알람 규칙 만들기

1. Grafana 왼쪽 메뉴 **Alerting > Alert rules** → 오른쪽 위 **New alert rule**
2. **1. Enter alert rule name** : `Node CPU High`
3. **2. Define query and alert condition** : 데이터 소스가 `Prometheus` 인지 확인하고, 오른쪽의 **Code** 를 눌러 아래 쿼리를 붙여 넣습니다.

```promql
100 * (1 - avg by (instance) (rate(node_cpu_seconds_total{job="node-exporter", mode="idle"}[2m])))
```

4. 바로 아래 **Alert condition** : `WHEN QUERY` **IS ABOVE** `60` 으로 바꾸고 **Preview alert rule condition** 을 누릅니다.
   노드마다 현재 CPU 사용률(20% 안팎)과 `Normal` 이 표시되면 쿼리가 맞게 들어간 것입니다.
5. **3. Add folder and labels** : **New folder** → 이름 `lab` → **Create**
6. **4. Set evaluation behavior** : **New evaluation group** → 이름 `lab`, 주기 `1m` → **Create**. 그 아래 **Pending period** 는 `1m` 그대로 둡니다.
7. **5. Configure notifications** : **Contact point** 에서 `empty` 를 고릅니다. (알림을 실제로 보내지는 않고 상태 변화만 봅니다)
8. 맨 아래 **Save**

저장하면 규칙 화면으로 넘어가고, 이름 옆에 `Normal` 이 보입니다.

> 쿼리에 `instance="10.50.1.57:9100"` 처럼 노드 주소를 직접 적는 방법도 있지만, 노드가 바뀔 때마다 규칙을 고쳐야 합니다.
> 위 쿼리는 `by (instance)` 로 **노드마다 따로** 계산하므로, 노드가 몇 대든 주소가 무엇이든 그대로 쓸 수 있습니다.

### 2) 부하 주기

CPU 를 일부러 쓰는 파드를 띄웁니다. 5분 뒤 스스로 종료됩니다.

```bash
kubectl apply -f cpu-burn.yaml
```

### 3) 관찰하기

- **Dashboards > Node Exporter / Nodes** 에서 한 노드의 CPU 가 치솟는 것을 봅니다.
- **Alerting > Alert rules** 에서 `Node CPU High` 를 클릭해, 이름 옆의 상태가 `Normal` → `Pending` → `Firing` 으로 바뀌는 것을 봅니다. (3~4분. 화면은 새로 고침해야 바뀝니다)

### 4) 정리

```bash
kubectl delete -f cpu-burn.yaml --ignore-not-found
```

---

## 문제 해결

| 증상 | 확인할 것 |
|---|---|
| 브라우저에서 접속이 안 된다 | 주소가 `http://` 인지 확인. 회사망에서 30001 / 30002 포트가 막혀 있을 수 있으니 다른 네트워크(휴대폰 테더링 등)로 시도 |
| `./info.sh` 에 주소가 안 나온다 | `kubectl get nodes -o wide` 의 `EXTERNAL-IP` 가 비어 있지 않은지 확인 |
| `shop` 파드가 `ImagePullBackOff` | `./2-build-app.sh` 가 성공했는지 확인 후 다시 실행 |
| `up{namespace="shop"}` 결과가 없다 | 배포 후 30초~1분 기다린 뒤 다시 조회 |
| 스크립트를 다시 실행해도 되나 | 됩니다. 모든 스크립트는 여러 번 실행해도 같은 결과가 되도록 만들어져 있습니다 |
