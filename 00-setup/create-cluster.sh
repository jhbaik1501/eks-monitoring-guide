#!/bin/bash
# ---------------------------------------------------------------------------
# EKS 클러스터를 만든다. (15~20분 소요)
#
#   1) eksctl.yaml 의 <VpcId> 같은 자리표시를 CloudFormation 이 만든 실제 값으로 바꾸고
#   2) eksctl create cluster 를 실행한 뒤
#   3) 노드 2대가 Ready 인지 확인한다.
#
# 생성 도중 터미널 접속이 끊겨도 생성은 계속된다.
# 다시 접속해서 이 스크립트를 한 번 더 실행하면 진행 상황을 이어서 볼 수 있다.
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"

for name in LAB_VPC_ID LAB_SUBNET_A LAB_SUBNET_C LAB_KEY_NAME; do
  [ -n "${!name:-}" ] || fail "$name 값이 없습니다. 터미널을 닫고 다시 접속한 뒤 실행하세요."
done

LOG="$HOME/create-cluster.log"
RENDERED="$HOME/eksctl.rendered.yaml"

# 실행 중인 eksctl 의 프로세스 번호 (없으면 빈 값)
running_pid() { pgrep -u "$(id -u)" -x eksctl | head -1 || true; }

PID=$(running_pid)
if [ -n "$PID" ]; then
  step "클러스터 생성이 이미 진행 중입니다. 진행 상황을 이어서 보여 줍니다."
elif aws eks describe-cluster --name "$LAB_CLUSTER" >/dev/null 2>&1; then
  step "클러스터 $LAB_CLUSTER 가 이미 있습니다. 새로 만들지 않습니다."
else
  step "eksctl 설정 파일을 만듭니다. ($RENDERED)"
  sed -e "s/<VpcId>/$LAB_VPC_ID/g" \
      -e "s/<PublicSubnetAId>/$LAB_SUBNET_A/g" \
      -e "s/<PublicSubnetCId>/$LAB_SUBNET_C/g" \
      -e "s/<KeyName>/$LAB_KEY_NAME/g" \
      eksctl.yaml > "$RENDERED"
  grep -nE "id:|publicKeyName:|version:" "$RENDERED"

  step "클러스터를 만듭니다. 15~20분 걸립니다. ($(TZ=Asia/Seoul date '+%H:%M') 시작)"
  # 접속이 끊겨도 멈추지 않도록 백그라운드에서 실행하고, 기록 파일을 따라가며 화면에 보여 준다.
  nohup setsid eksctl create cluster -f "$RENDERED" > "$LOG" 2>&1 < /dev/null &
  sleep 3
  PID=$(running_pid)
fi

if [ -n "$PID" ]; then
  tail --pid="$PID" -n +1 -f "$LOG" || true
fi

step "kubectl 접속 설정을 갱신합니다."
aws eks update-kubeconfig --name "$LAB_CLUSTER" --region "$AWS_REGION" >/dev/null \
  || fail "클러스터를 찾을 수 없습니다. 생성 기록을 확인하세요:  tail -30 $LOG"

step "노드 상태를 확인합니다."
if ! kubectl wait --for=condition=Ready nodes --all --timeout=300s; then
  fail "준비된 노드가 없습니다. 생성 기록을 확인하세요:  tail -30 $LOG"
fi
kubectl get nodes -o wide
ok "클러스터 준비 완료 ($(TZ=Asia/Seoul date '+%H:%M'))"
