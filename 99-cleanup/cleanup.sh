#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 정리 1단계 (bastion 에서 실행, 10~15분 소요)
#
#   1) ECR 저장소 shop-app 삭제
#   2) EKS 클러스터 삭제 (노드, 보안 그룹, eksctl 이 만든 CloudFormation 스택 포함)
#   3) EKS 컨트롤 플레인 로그 그룹 삭제 (CloudWatch 데모를 한 경우에만 존재)
#
# 삭제 도중 터미널 접속이 끊겨도 삭제는 계속된다.
# 다시 접속해서 이 스크립트를 한 번 더 실행하면 진행 상황을 이어서 볼 수 있다.
#
# 이 스크립트가 끝난 뒤 README 의 2단계(콘솔에서 CloudFormation 스택 등 삭제)를 이어서 진행한다.
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
LOG="$HOME/cleanup.log"

# --- 화면 쪽: 실제 삭제 작업(--worker)을 백그라운드로 띄우고, 기록 파일을 따라가며 보여 준다 ---
if [ "${1:-}" != "--worker" ]; then
  worker_pid() { pgrep -u "$(id -u)" -f "cleanup.sh --worker" | head -1 || true; }
  PID=$(worker_pid)
  if [ -n "$PID" ]; then
    step "삭제가 이미 진행 중입니다. 진행 상황을 이어서 보여 줍니다."
  else
    nohup setsid "$SELF" --worker > "$LOG" 2>&1 < /dev/null &
    sleep 2
    PID=$(worker_pid)
  fi
  if [ -n "$PID" ]; then
    tail --pid="$PID" -n +1 -f "$LOG" || true
  else
    cat "$LOG"
  fi
  exit 0
fi

# --- 작업 쪽: 여기서부터가 실제 삭제 ---
step "ECR 저장소 $APP_REPO 를 삭제합니다."
if aws ecr delete-repository --repository-name "$APP_REPO" --force >/dev/null 2>&1; then
  ok "삭제했습니다."
else
  ok "저장소가 없어 건너뜁니다."
fi

step "EKS 클러스터 $LAB_CLUSTER 를 삭제합니다. 10~15분 걸립니다. ($(TZ=Asia/Seoul date '+%H:%M') 시작)"
if aws eks describe-cluster --name "$LAB_CLUSTER" >/dev/null 2>&1; then
  eksctl delete cluster --name "$LAB_CLUSTER" --region "$AWS_REGION" --wait
  ok "클러스터를 삭제했습니다."
else
  ok "클러스터가 없어 건너뜁니다."
fi

# 로그 그룹은 반드시 클러스터를 지운 "뒤에" 지운다.
# 먼저 지우면, 아직 살아 있는 컨트롤 플레인이 로그를 계속 보내 로그 그룹이 다시 만들어진다.
step "EKS 컨트롤 플레인 로그 그룹을 삭제합니다. (CloudWatch 데모를 한 경우에만 있습니다)"
if aws logs delete-log-group --log-group-name "/aws/eks/$LAB_CLUSTER/cluster" >/dev/null 2>&1; then
  ok "삭제했습니다."
else
  ok "로그 그룹이 없어 건너뜁니다."
fi

step "남은 리소스 확인"
echo "    EKS 클러스터 : $(aws eks list-clusters --query 'clusters' --output text | tr '\t' ' ')"
echo "    eksctl 스택  : $(aws cloudformation list-stacks \
  --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE DELETE_FAILED DELETE_IN_PROGRESS ROLLBACK_COMPLETE \
  --query "StackSummaries[?starts_with(StackName, 'eksctl-$LAB_CLUSTER')].StackName" --output text | tr '\t' ' ')"
echo "    EKS 로그 그룹: $(aws logs describe-log-groups --log-group-name-prefix "/aws/eks/$LAB_CLUSTER/" \
  --query 'logGroups[].logGroupName' --output text | tr '\t' ' ')"
echo
echo "    위 세 줄이 비어 있으면 1단계가 끝난 것입니다. ($(TZ=Asia/Seoul date '+%H:%M'))"
echo "    이어서 README 의 2단계(콘솔에서 CloudFormation 스택, S3 버킷, 키 페어, IAM 역할 삭제)를 진행하세요."
