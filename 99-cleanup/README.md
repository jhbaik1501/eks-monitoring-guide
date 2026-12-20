# 정리. 만든 리소스 모두 삭제하기

| | |
|---|---|
| **목표** | 실습에서 만든 AWS 리소스를 전부 지워 요금이 더 나오지 않게 한다 |
| **소요 시간** | 직접 하는 작업 5분 + 삭제 대기 15분 |

> **반드시 순서대로 진행하세요.**
> EKS 클러스터를 먼저 지우지 않고 CloudFormation 스택(VPC)부터 지우면, 클러스터가 VPC 를 쓰고 있어 삭제가 실패합니다.

```
 1단계 (bastion 에서)        2단계 (AWS 콘솔에서)
 ECR 저장소                  CloudFormation 스택  (bastion, VPC)
 EKS 클러스터           -->  S3 버킷
 CloudWatch 로그 그룹        키 페어
                             IAM 역할
```

---

## 1단계. bastion 에서 클러스터 지우기

bastion 터미널에서 실행합니다. **10~15분** 걸립니다.

```bash
~/eks-monitoring-guide/99-cleanup/cleanup.sh
```

스크립트가 지우는 것:

| 순서 | 대상 | 직접 한다면 |
|---|---|---|
| 1 | ECR 저장소 `shop-app` (샘플 앱 이미지) | `aws ecr delete-repository --repository-name shop-app --force` |
| 2 | EKS 클러스터, 워커 노드 | `eksctl delete cluster --name eks-monitoring-test-prod-cluster --region ap-northeast-2 --wait` |
| 3 | CloudWatch 로그 그룹 (CloudWatch 데모를 한 경우) | `aws logs delete-log-group --log-group-name /aws/eks/eks-monitoring-test-prod-cluster/cluster` |

> 로그 그룹을 클러스터보다 **나중에** 지우는 데는 이유가 있습니다.
> 클러스터가 살아 있는 동안에는 컨트롤 플레인이 로그를 계속 보내므로, 먼저 지워도 곧바로 다시 만들어집니다.

마지막에 아래처럼 세 줄이 **비어 있으면** 1단계가 끝난 것입니다.

```
==> 남은 리소스 확인
    EKS 클러스터 :
    eksctl 스택  :
    EKS 로그 그룹:
```

> 도중에 터미널이 끊겨도 삭제는 서버에서 계속 진행됩니다.
> 다시 접속해서 같은 명령을 한 번 더 실행하면 이어서 볼 수 있습니다.
> **마지막 "남은 리소스 확인" 이 나올 때까지는 2단계로 넘어가지 마세요.** (bastion 을 먼저 지우면 삭제가 중단됩니다)

---

## 2단계. AWS 콘솔에서 나머지 지우기

리전이 **서울**인지 확인하고 진행합니다.

### 2-1. CloudFormation 스택 (bastion, VPC)

1. **CloudFormation** → 스택 목록에서 `eks-cloudformation-stack-test` 선택 → **삭제**
2. 2~3분 뒤 목록에서 사라지면 완료입니다. (bastion 터미널은 이때 끊깁니다)

> 목록에 `eksctl-eks-monitoring-test-prod-cluster-...` 로 시작하는 스택이 남아 있다면 1단계가 끝나지 않은 것입니다.
> 그 스택들이 사라진 뒤에 이 단계를 진행하세요.

### 2-2. S3 버킷

1. **S3** → 실습 0에서 만든 버킷 선택 → **비우기** → 안내에 따라 `영구 삭제` 입력 → **비우기**
2. 다시 버킷을 선택 → **삭제** → 버킷 이름 입력 → **버킷 삭제**

### 2-3. 키 페어

1. **EC2** → **네트워크 및 보안 > 키 페어** → `eks-monitoring-test-key` 선택 → **작업 > 삭제**

### 2-4. IAM 역할

1. **IAM** → **역할** → `cloudformation_admin` 검색 → 선택 → **삭제**

---

## 3단계. 정말 다 지워졌는지 확인

아래 화면들을 열어 **서울 리전**에 남은 것이 없는지 확인합니다.

| 확인할 곳 | 없어야 하는 것 |
|---|---|
| **EKS** > 클러스터 | `eks-monitoring-test-prod-cluster` |
| **EC2** > 인스턴스 | `eksctl-bastion-fixed`, `eks-monitoring-test-nodegroup` (상태가 `종료됨` 이면 괜찮습니다. 곧 사라집니다) |
| **EC2** > 볼륨 | `사용 가능(available)` 상태로 남은 볼륨 |
| **CloudFormation** > 스택 | `eks-cloudformation-stack-test`, `eksctl-...` |
| **ECR** > 리포지토리 | `shop-app` |
| **CloudWatch** > 로그 그룹 | `/aws/eks/eks-monitoring-test-prod-cluster/cluster` |

며칠 뒤 **Billing and Cost Management > 청구서**에서 EKS · EC2 요금이 실습한 날에만 찍혀 있는지 한 번 더 확인하면 확실합니다.

---

## 문제 해결

| 증상 | 해결 |
|---|---|
| CloudFormation 스택 삭제가 `DELETE_FAILED` (VPC 를 지울 수 없음) | EKS 클러스터가 아직 남아 있습니다. **EKS** 콘솔과 `eksctl-...` 스택이 모두 사라졌는지 확인한 뒤, 스택 삭제를 다시 시도합니다 |
| bastion 을 먼저 지워 버려 `cleanup.sh` 를 실행할 수 없다 | AWS 콘솔에서 아래 순서로 직접 지웁니다: **CloudFormation** 에서 `eksctl-eks-monitoring-test-prod-cluster-nodegroup-...` 스택 삭제 → 끝나면 `eksctl-eks-monitoring-test-prod-cluster-cluster` 스택 삭제 → **ECR** 에서 `shop-app` 리포지토리 삭제 → **CloudWatch > 로그 그룹** 에서 `/aws/eks/eks-monitoring-test-prod-cluster/cluster` 삭제 (있을 때만) |
| `cleanup.sh` 가 중간에 오류로 멈췄다 | 같은 명령을 다시 실행합니다. 이미 지워진 것은 건너뜁니다 |
