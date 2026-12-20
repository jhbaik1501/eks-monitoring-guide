# EKS 관측 가능성(Observability) 실습 가이드

AWS EKS 위에 **메트릭(Prometheus) · 로그(Loki) · 트레이스(Tempo)** 수집 환경을 직접 만들고,
세 가지 신호를 연결해 **장애의 원인을 찾아내는 것**까지 해 보는 4시간 과정의 실습 자료입니다.

> 이 문서는 [vscode.dev 로 열기](https://vscode.dev/github/jhbaik1501/eks-monitoring-guide) 를 눌러 브라우저에서 바로 볼 수 있습니다.
> 열린 화면 왼쪽에서 `README.md` 를 고른 뒤 `Ctrl + Shift + V` 를 누르면 보기 좋게 표시됩니다.
> 회색 상자 안의 명령어는 **한 상자에 명령 하나**입니다. 그대로 복사해서 터미널에 붙여 넣으면 됩니다.

---

## 무엇을 만드나요

```
                         +---------------------- EKS cluster ----------------------+
                         |                                                         |
   namespace: shop       |   [loadgen] --HTTP--> [order] --HTTP--> [payment]       |
   (Spring Boot 앱 3개)  |        |                  |                 |           |
                         |        +--------+---------+--------+--------+           |
                         |                 |                  |                    |
                         |       metrics   |        logs      |      traces        |
                         |   (/actuator/   |     (stdout)     |      (OTLP)        |
                         |    prometheus)  |                  |                    |
                         |                 v                  v                    |
   namespace: monitoring |          [Prometheus]     [OpenTelemetry Collector]     |
                         |                 |             |              |          |
                         |                 |             v              v          |
                         |                 |          [Loki]         [Tempo]       |
                         |                 |             |              |          |
                         |                 +------+------+------+-------+          |
                         |                        v                                |
                         |                    [Grafana]  <---- 브라우저            |
                         +---------------------------------------------------------+
```

| 신호 | 무엇을 알려 주나 | 이 실습에서 쓰는 도구 |
|---|---|---|
| 메트릭 (Metric) | **무엇이** 나빠졌는가, **언제부터**인가 | Prometheus, Grafana |
| 트레이스 (Trace) | **어디에서** 시간이 걸렸는가 / 실패했는가 | OpenTelemetry, Tempo |
| 로그 (Log) | **왜** 그랬는가 | OpenTelemetry Collector, Loki, CloudWatch Logs |

---

## 시간표 (4시간)

| 시간 | 구분 | 내용 | 자료 |
|---|---|---|---|
| 00:00 ~ 00:10 | 오프닝 | 장애 데모: "지금 주문이 실패하고 있습니다. 어디부터 볼까요?" | 강사 화면 |
| 00:10 ~ 00:25 | **실습 0** | 실습 환경 만들기 (bastion, EKS 클러스터 생성 시작) | [00-setup](00-setup/README.md) |
| 00:25 ~ 00:45 | 이론 ① | 관측 가능성과 세 가지 신호 *(클러스터가 만들어지는 동안)* | 강의 |
| 00:45 ~ 01:15 | **실습 1** | 지표 수집: Prometheus · Grafana · RED 지표 | [01-metrics](01-metrics/README.md) |
| 01:15 ~ 01:25 | 휴식 | | |
| 01:25 ~ 01:55 | **실습 2** | 로그 · 트레이스 수집: Loki · OpenTelemetry · Tempo · CloudWatch | [02-logs-traces](02-logs-traces/README.md) |
| 01:55 ~ 02:20 | **실습 3** | 이벤트 스키마 설계와 로그 정규화 | [03-normalize](03-normalize/README.md) |
| 02:20 ~ 02:30 | 휴식 | | |
| 02:30 ~ 02:45 | **실습 4** | 메트릭 · 로그 · 트레이스 연결 | [04-correlate](04-correlate/README.md) |
| 02:45 ~ 03:05 | 이론 ② | SRE, SLI / SLO, Error Budget | 강의 |
| 03:05 ~ 03:20 | **실습 5** | SLO 와 소진 속도(burn rate) 알람 | [05-slo](05-slo/README.md) |
| 03:20 ~ 03:45 | **실습 6** | 장애 대응 게임데이: 원인을 찾아라 | [06-gameday](06-gameday/README.md) |
| 03:45 ~ 04:00 | 마무리 | 정리, 질의응답, **리소스 삭제** | [99-cleanup](99-cleanup/README.md) |

SRE 이론을 뒤쪽에 둔 이유: SLO 는 "무엇을 측정할 수 있는지" 를 알아야 정할 수 있습니다.
먼저 세 가지 신호를 손으로 만져 본 다음, 그 위에 목표(SLO)와 알람을 얹고, 마지막에 장애 대응으로 전부 써 봅니다.

---

## 실습 목차

| 실습 | 하는 일 | 끝나면 할 수 있는 것 |
|---|---|---|
| [0. 환경 만들기](00-setup/README.md) | CloudFormation 으로 bastion 을 만들고 EKS 클러스터를 생성 | `kubectl get nodes` 에 노드 2대가 보인다 |
| [1. 지표 수집](01-metrics/README.md) | Prometheus · Grafana 설치, 샘플 앱 배포, PromQL 로 RED 지표 조회 | 요청 수 · 오류 비율 · 응답 시간을 쿼리로 뽑는다 |
| [2. 로그 · 트레이스 수집](02-logs-traces/README.md) | Loki · Tempo · OpenTelemetry Collector 설치, Java 앱의 트레이스 설정 | 요청 한 건이 서비스를 지나간 경로를 본다 |
| [3. 로그 정규화](03-normalize/README.md) | 공통 스키마를 정하고, 제각각인 로그를 한 형식으로 맞춤 | 서비스가 달라도 같은 쿼리로 로그를 찾는다 |
| [4. 세 신호 연결](04-correlate/README.md) | 그래프의 점 → 트레이스 → 로그로 클릭해서 이동 | 장애 시점의 데이터를 끊김 없이 따라간다 |
| [5. SLO · 알람](05-slo/README.md) | SLI 를 정의하고 오류 예산 소진 속도로 알람을 건다 | "언제 사람을 깨울지" 를 숫자로 정한다 |
| [6. 게임데이](06-gameday/README.md) | 결함이 숨은 새 버전이 배포된다. 관측 도구만으로 원인을 찾는다 | 실제 장애 대응 흐름을 처음부터 끝까지 해 본다 |
| [정리](99-cleanup/README.md) | 만든 리소스를 모두 삭제 | 요금이 더 나오지 않는다 |

강사용 진행 안내는 [INSTRUCTOR.md](INSTRUCTOR.md) 에 있습니다.

---

## 준비물

1. **AWS 계정** 과 관리자 권한(AdministratorAccess)이 있는 사용자
2. 리전은 **아시아 태평양(서울) `ap-northeast-2`** 만 사용합니다
3. 크롬 등 최신 브라우저 (AWS 콘솔, 터미널, Grafana 를 모두 브라우저로 사용합니다)
4. EC2 vCPU 한도 **6 이상** (bastion 2 + 노드 2대 4). 만든 지 얼마 안 된 계정은 한도가 낮을 수 있습니다.
   실습 0에서 `lab-check` 명령으로 확인합니다.

내 PC 에는 아무것도 설치하지 않습니다. 모든 명령은 AWS 에 만든 **bastion 서버의 터미널**에서 실행합니다.

---

## 실습 파일이 전달되는 방식

```
 GitHub ZIP 다운로드 ──> 내 S3 버킷에 업로드 ──> CloudFormation 이 bastion 을 만들면서
                                                  S3 의 ZIP 을 내려받아 ~/eks-monitoring-guide 에 풀어 둠
```

bastion 에 접속하면 모든 스크립트가 이미 준비되어 있습니다. 실습은 `./1-install.sh` 처럼
**번호가 붙은 스크립트를 순서대로 실행**하고, 그 결과를 브라우저에서 확인하는 방식으로 진행합니다.
스크립트가 무엇을 하는지는 각 실습 문서에 설명되어 있고, 스크립트 파일 자체도 주석과 함께 읽을 수 있게 작성되어 있습니다.

---

## 비용

서울 리전 기준으로 실습 환경 전체가 **시간당 약 0.2 달러(300원 안팎)** 입니다.

| 리소스 | 시간당 요금(대략) |
|---|---|
| EKS 클러스터 (컨트롤 플레인) | $0.10 |
| 워커 노드 t3a.medium × 2 | $0.09 |
| bastion t3.micro × 1 | $0.01 |
| 디스크(EBS), S3, ECR | 거의 없음 |

> **실습이 끝나면 반드시 [정리](99-cleanup/README.md) 를 진행하세요.** 지우지 않으면 하루에 5달러 정도가 계속 청구됩니다.

---

## 폴더 구조

```
eks-monitoring-guide/
├── README.md               이 문서
├── INSTRUCTOR.md           강사용 진행 안내
├── lib.sh                  모든 스크립트가 함께 쓰는 설정 (차트 버전 등)
├── 00-setup/               환경 만들기 (CloudFormation 템플릿, 클러스터 생성)
├── 01-metrics/             실습 1
├── 02-logs-traces/         실습 2
├── 03-normalize/           실습 3
├── 04-correlate/           실습 4
├── 05-slo/                 실습 5
├── 06-gameday/             실습 6
├── 99-cleanup/             정리
└── app/                    샘플 앱 (Spring Boot) 소스와 빌드된 JAR
```

---

## 검증한 버전

이 자료의 모든 스크립트는 아래 버전으로 실제 AWS 환경에서 처음부터 끝까지 실행해 확인했습니다.
버전은 스크립트와 템플릿 안에 고정되어 있어, 시간이 지나도 같은 결과가 나옵니다.

| 구성 요소 | 버전 |
|---|---|
| Amazon EKS (Kubernetes) | 1.36 |
| eksctl / kubectl / Helm | 0.234.0 / 1.36.8 / 3.22.2 |
| kube-prometheus-stack (Prometheus, Grafana) | 차트 96.9.1 |
| Loki | 차트 22.6.0 (Loki 3.7) |
| Tempo | 차트 3.2.2 (Tempo 3.1) |
| OpenTelemetry Collector (contrib) | 차트 0.185.0 (Collector 0.167) |
| 샘플 앱 | Spring Boot 4.2, Java 21 실행 환경 |
