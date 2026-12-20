# 실습 0. 실습 환경 만들기

| | |
|---|---|
| **목표** | 명령을 실행할 bastion 서버와 EKS 클러스터를 만든다 |
| **소요 시간** | 직접 하는 작업 10~15분 + 클러스터 생성 대기 15~20분 |
| **끝나면** | bastion 터미널에서 `kubectl get nodes` 를 치면 노드 2대가 `Ready` 로 보인다 |

```
 내 PC (브라우저)
   |
   |  1) GitHub 에서 실습 파일 ZIP 다운로드
   |  2) S3 버킷에 ZIP 업로드
   |  3) CloudFormation 스택 생성
   v
 +--------------------------- AWS (서울 리전) ---------------------------+
 |  VPC 10.50.0.0/16                                                     |
 |                                                                       |
 |   [bastion]  --- 4) eksctl 로 생성 --->  [EKS 클러스터]               |
 |   t3.micro                                노드 t3a.medium x 2         |
 |   (eksctl, kubectl, helm, docker,                                     |
 |    실습 파일이 미리 들어 있음)                                        |
 +-----------------------------------------------------------------------+
```

> 모든 작업은 **아시아 태평양(서울) `ap-northeast-2`** 리전에서 합니다.
> AWS 콘솔 오른쪽 위의 리전 표시가 **서울**인지 먼저 확인하세요.

---

## Step 1. IAM 역할 만들기

CloudFormation 이 우리 대신 리소스를 만들 때 사용할 역할입니다.

1. AWS 콘솔 검색창에 `IAM` 입력 → **IAM** 으로 이동
2. 왼쪽 메뉴 **역할** → **역할 생성**
3. 신뢰할 수 있는 엔터티 유형: **AWS 서비스**
4. 사용 사례에서 **CloudFormation** 선택 → **다음**
5. 권한 정책에서 `AdministratorAccess` 검색 후 체크 → **다음**
6. 역할 이름에 아래 값을 입력 → **역할 생성**

```
cloudformation_admin
```

> 이미 같은 이름의 역할이 있으면 이 단계는 건너뜁니다.

---

## Step 2. 키 페어 만들기

bastion 과 워커 노드에 등록할 SSH 키입니다.

1. 콘솔 검색창에 `EC2` 입력 → **EC2** 로 이동
2. 왼쪽 메뉴 **네트워크 및 보안 > 키 페어** → **키 페어 생성**
3. 이름에 아래 값을 입력하고, 나머지는 기본값 그대로 → **키 페어 생성**

```
eks-monitoring-test-key
```

4. `eks-monitoring-test-key.pem` 파일이 내려받아집니다. (이번 실습에서는 브라우저로 접속하므로 직접 쓰지는 않습니다)

---

## Step 3. 실습 파일 내려받기

1. 아래 주소를 브라우저 주소창에 붙여 넣으면 ZIP 파일이 내려받아집니다.

```
https://github.com/jhbaik1501/eks-monitoring-guide/archive/refs/heads/main.zip
```

2. 파일 이름이 `eks-monitoring-guide-main.zip` 인지 확인합니다.
   (같은 파일을 두 번 받아 `eks-monitoring-guide-main (1).zip` 처럼 되었다면 이름을 원래대로 바꿉니다)
3. ZIP 파일을 **복사해 두고** 한 벌은 압축을 풉니다.
   - 압축을 푼 폴더 안의 `00-setup/cloudformation.yaml` 은 Step 5 에서 씁니다.
   - **ZIP 파일 원본**은 Step 4 에서 S3 에 올립니다.

---

## Step 4. S3 버킷을 만들고 ZIP 올리기

bastion 이 만들어질 때 이 버킷에서 실습 파일을 가져갑니다.

1. 콘솔 검색창에 `S3` 입력 → **S3** 로 이동 → **버킷 만들기**
2. 버킷 이름을 정합니다. 전 세계에서 하나뿐인 이름이어야 하므로 **본인 영문 이름과 숫자**를 넣습니다.
   영어 소문자, 숫자, 하이픈(-)만 쓸 수 있습니다.

```
eks-lab-본인영문이름-1234
```

3. 나머지는 기본값 그대로 두고 맨 아래 **버킷 만들기**
4. 방금 만든 버킷 이름을 클릭 → **업로드** → **파일 추가** → `eks-monitoring-guide-main.zip` 선택 → **업로드**
5. 버킷 안에 `eks-monitoring-guide-main.zip` 이 보이면 성공입니다.

> **버킷 이름을 메모장에 적어 두세요.** 바로 다음 단계에서 입력합니다.

---

## Step 5. CloudFormation 으로 bastion 만들기

1. 콘솔 검색창에 `CloudFormation` 입력 → **CloudFormation** 으로 이동
2. **스택 생성** → **새 리소스 사용(표준)**
3. 템플릿 준비: **기존 템플릿 선택** / 템플릿 지정: **템플릿 파일 업로드**
   → **파일 선택** → Step 3 에서 압축을 푼 폴더의 `00-setup/cloudformation.yaml` 선택 → **다음**
4. 스택 이름에 아래 값을 입력합니다.

```
eks-cloudformation-stack-test
```

5. 파라미터를 입력합니다.

| 파라미터 | 입력할 값 |
|---|---|
| **KeyName** | 목록에서 `eks-monitoring-test-key` 선택 |
| **LabBucketName** | Step 4 에서 만든 **버킷 이름** (예: `eks-lab-hong-1234`). `s3://` 는 붙이지 않습니다 |
| LabZipName | 기본값 그대로 (`eks-monitoring-guide-main.zip`) |
| LatestAmiId | 기본값 그대로 |

6. **다음** → 권한 항목의 **IAM 역할**에서 `cloudformation_admin` 선택
7. 페이지 맨 아래 **"AWS CloudFormation에서 IAM 리소스를 생성할 수 있음을 승인합니다"** 체크 → **다음**
8. 내용을 확인하고 **전송**
9. 3분쯤 기다립니다. 스택 상태가 `CREATE_COMPLETE` 가 되면 완료입니다. (새로 고침 버튼으로 확인)

이 스택이 만드는 것:

| 리소스 | 설명 |
|---|---|
| VPC, 퍼블릭 서브넷 2개 (2a, 2c) | EKS 클러스터가 들어갈 네트워크 |
| bastion EC2 (`eksctl-bastion-fixed`) | 실습 명령을 실행하는 서버. 관리자 권한 역할이 붙어 있어 AWS 키를 따로 넣지 않아도 된다 |
| bastion 초기 설정 | eksctl · kubectl · helm · docker 설치, S3 의 ZIP 을 내려받아 풀어 둠 |

---

## Step 6. bastion 에 접속하기

1. **EC2** → 왼쪽 메뉴 **인스턴스**
2. 이름이 `eksctl-bastion-fixed` 인 인스턴스를 체크 → 위쪽 **연결** 버튼
3. **EC2 Instance Connect** 탭 → 사용자 이름이 `ec2-user` 인지 확인 → **연결**
4. 브라우저에 검은 터미널 화면이 열립니다. 앞으로의 모든 명령은 여기에 입력합니다.

> 붙여 넣기는 `Ctrl + V` (맥은 `Cmd + V`) 입니다. 처음 붙여 넣을 때 브라우저가 클립보드 사용 허용을 물으면 **허용**을 누릅니다.

준비 상태를 확인합니다.

```bash
lab-check
```

아래처럼 나오면 정상입니다.

```
[도구]
  aws     : aws-cli/2.x.x
  eksctl  : 0.234.0
  kubectl : Client Version: v1.36.8
  helm    : v3.22.2+g...
  docker  : Docker version 25.x.x, build ...
[환경]
  리전     : ap-northeast-2
  버킷     : eks-lab-hong-1234 (eks-monitoring-guide-main.zip)
  VPC      : vpc-0abc...
  서브넷   : subnet-0abc..., subnet-0def...
  vCPU 한도: 32 (실습에 6 이상 필요)
[실습 파일]
  /home/ec2-user/eks-monitoring-guide 에 준비됨
[초기 설치] 완료
```

| 이렇게 나오면 | 이렇게 합니다 |
|---|---|
| `[초기 설치] 진행 중` | 1~2분 기다린 뒤 `lab-check` 를 다시 실행 |
| `[실습 파일] 아직 없음` | 아래 "실습 파일이 없다고 나올 때" 참고 |
| `vCPU 한도` 가 6 보다 작음 | 강사에게 알려 주세요. (Service Quotas 에서 한도 증가를 요청해야 합니다) |

---

## Step 7. EKS 클러스터 만들기

실습 폴더로 이동합니다.

```bash
cd ~/eks-monitoring-guide
```

클러스터 생성 스크립트를 실행합니다. **15~20분** 걸립니다.

```bash
./00-setup/create-cluster.sh
```

스크립트가 하는 일:

1. `00-setup/eksctl.yaml` 의 `<VpcId>`, `<PublicSubnetAId>`, `<PublicSubnetCId>`, `<KeyName>` 자리에
   CloudFormation 이 만든 실제 값을 채워 넣습니다.
2. `eksctl create cluster -f (채워진 파일)` 을 실행합니다.
3. 노드 2대가 `Ready` 가 될 때까지 기다립니다.

화면에 `waiting for CloudFormation stack ...` 이 1분마다 반복해서 찍히면 정상적으로 진행 중인 것입니다.

> **기다리는 동안 터미널이 끊겨도 괜찮습니다.** 생성은 서버에서 계속 진행됩니다.
> 다시 접속해서 `cd ~/eks-monitoring-guide && ./00-setup/create-cluster.sh` 를 한 번 더 실행하면 이어서 볼 수 있습니다.

마지막에 아래와 같이 나오면 완료입니다. (실제 화면에는 IP, OS 같은 열이 오른쪽에 더 나옵니다)

```
NAME                                             STATUS   ROLES    AGE   VERSION
ip-10-50-1-xxx.ap-northeast-2.compute.internal   Ready    <none>   2m    v1.36.x-eks-...
ip-10-50-2-xxx.ap-northeast-2.compute.internal   Ready    <none>   2m    v1.36.x-eks-...
    [확인] 클러스터 준비 완료 (14:35)
```

---

## Step 8. 확인

```bash
kubectl get nodes
```

```bash
kubectl get pods -A
```

`kube-system` 네임스페이스에 `aws-node`, `coredns`, `kube-proxy`, `metrics-server` 파드가 `Running` 이면 준비가 끝났습니다.

다음: [실습 1. 지표 수집](../01-metrics/README.md)

---

## 문제 해결

### 실습 파일이 없다고 나올 때 (`[실습 파일] 아직 없음`)

CloudFormation 파라미터에 버킷 이름을 잘못 넣었거나, ZIP 파일 이름이 다른 경우입니다.

1. S3 콘솔에서 **버킷 이름**과 **파일 이름**을 다시 확인합니다.
2. bastion 에서 아래 명령의 `올바른-버킷-이름` 부분을 고쳐서 실행합니다.

```bash
sudo sed -i 's/^export LAB_BUCKET=.*/export LAB_BUCKET=올바른-버킷-이름/' /etc/profile.d/lab.sh
```

3. 실습 파일을 다시 받습니다.

```bash
lab-download
```

### CloudFormation 스택이 `ROLLBACK_COMPLETE` 가 되었을 때

스택의 **이벤트** 탭에서 빨간색 `CREATE_FAILED` 줄의 이유를 확인합니다. 대부분은 다음 둘 중 하나입니다.

| 메시지 | 원인과 해결 |
|---|---|
| `Parameter validation failed ... KeyName` | 키 페어가 서울 리전에 없습니다. 리전을 확인하고 Step 2 를 다시 합니다 |
| `ap-northeast-2a` 관련 오류 / 리전 관련 오류 | 서울 리전이 아닌 곳에서 스택을 만들었습니다. 리전을 서울로 바꿉니다 |

실패한 스택은 **삭제**한 뒤 Step 5 부터 다시 합니다.

### 클러스터 생성이 실패했을 때

```bash
tail -30 ~/create-cluster.log
```

로 마지막 메시지를 확인하고 강사에게 알려 주세요. 다시 만들려면 실패한 클러스터를 먼저 지웁니다.

```bash
eksctl delete cluster --name eks-monitoring-test-prod-cluster --region ap-northeast-2 --wait
```

```bash
~/eks-monitoring-guide/00-setup/create-cluster.sh
```

### 실습 도중 bastion 터미널이 끊겼을 때

Step 6 의 방법으로 다시 접속한 뒤 실습 폴더로 이동하면 됩니다. 만들어 둔 것은 그대로 남아 있습니다.

```bash
cd ~/eks-monitoring-guide
```
