#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 1-1. Prometheus + Grafana 설치 (1~2분 소요)
#
#   1) Helm 저장소 등록
#   2) monitoring 네임스페이스 생성
#   3) kube-prometheus-stack 설치 (prometheus-values.yaml 적용)
#   4) 브라우저에서 접속할 수 있도록 NodePort(30001, 30002) 를 보안 그룹에 연다
#
# 사용법:  ./1-install-prometheus.sh [접속을 허용할 IP 대역]
#          대역을 생략하면 0.0.0.0/0 (어디서나 접속 가능) 으로 연다.
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"
cd "$(dirname "$0")"
need_cluster

ALLOW_CIDR="${1:-0.0.0.0/0}"

step "Helm 저장소를 등록합니다."
add_helm_repos
ok "prometheus-community, grafana-community, open-telemetry"

step "monitoring 네임스페이스를 만듭니다."
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -

step "kube-prometheus-stack $KPS_CHART_VERSION 을 설치합니다. (1~2분)"
helm upgrade --install prometheus-stack prometheus-community/kube-prometheus-stack \
  --version "$KPS_CHART_VERSION" \
  --namespace monitoring \
  -f prometheus-values.yaml \
  --wait --timeout 10m >/dev/null

step "파드 상태"
kubectl -n monitoring get pods

step "보안 그룹에 NodePort 30001-30002 를 엽니다. (허용 대역: $ALLOW_CIDR)"
SG_ID=$(aws eks describe-cluster --name "$LAB_CLUSTER" \
  --query 'cluster.resourcesVpcConfig.clusterSecurityGroupId' --output text)
if OUT=$(aws ec2 authorize-security-group-ingress --group-id "$SG_ID" \
      --protocol tcp --port 30001-30002 --cidr "$ALLOW_CIDR" 2>&1); then
  ok "$SG_ID 에 규칙을 추가했습니다."
elif echo "$OUT" | grep -q "InvalidPermission.Duplicate"; then
  ok "$SG_ID 에 이미 같은 규칙이 있습니다."
else
  fail "보안 그룹 규칙 추가 실패: $OUT"
fi

step "접속 정보"
./info.sh
