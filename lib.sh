#!/bin/bash
# ---------------------------------------------------------------------------
# 모든 실습 스크립트가 공통으로 불러 쓰는 설정과 함수.
# 직접 실행하는 파일이 아니다. 각 스크립트 첫머리에서 source 로 불러온다.
# ---------------------------------------------------------------------------
set -euo pipefail

# bastion 을 만들 때 CloudFormation 이 써 넣은 값 (리전, 버킷 이름, VPC/서브넷 ID 등)
if [ -f /etc/profile.d/lab.sh ]; then
  # shellcheck disable=SC1091
  source /etc/profile.d/lab.sh
fi

export AWS_REGION="${AWS_REGION:-ap-northeast-2}"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""
export LAB_CLUSTER="${LAB_CLUSTER:-eks-monitoring-test-prod-cluster}"
export LAB_HOME="${LAB_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

# --- 실습에서 쓰는 Helm 차트 버전 (검증한 버전으로 고정) ----------------------
export KPS_CHART_VERSION="96.9.1"       # prometheus-community/kube-prometheus-stack
export LOKI_CHART_VERSION="22.6.0"      # grafana-community/loki
export TEMPO_CHART_VERSION="3.2.2"      # grafana-community/tempo
export OTELCOL_CHART_VERSION="0.185.0"  # open-telemetry/opentelemetry-collector

# --- 샘플 앱 이미지 -----------------------------------------------------------
export APP_REPO="shop-app"
export APP_TAG="1.0"

step() { echo; echo "==> $*"; }
ok()   { echo "    [확인] $*"; }
fail() { echo; echo "    [실패] $*" >&2; exit 1; }

# kubectl 이 클러스터에 붙는지 확인한다.
need_cluster() {
  kubectl get nodes >/dev/null 2>&1 \
    || fail "클러스터에 연결할 수 없습니다. 00-setup 의 클러스터 생성이 끝났는지 확인하세요."
}

# 샘플 앱 이미지의 전체 주소 (계정마다 다르다)
app_image() {
  local account
  account=$(aws sts get-caller-identity --query Account --output text) \
    || fail "AWS 계정 번호를 읽지 못했습니다. (aws sts get-caller-identity 실패)"
  echo "${account}.dkr.ecr.${AWS_REGION}.amazonaws.com/${APP_REPO}:${APP_TAG}"
}

# 배포가 끝날 때까지 기다린다.  사용법: wait_rollout <네임스페이스> <종류/이름> [제한시간]
wait_rollout() {
  kubectl -n "$1" rollout status "$2" --timeout="${3:-300s}"
}

# 실습에 쓰는 Helm 저장소를 등록한다 (이미 있으면 그대로 둔다).
add_helm_repos() {
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
  helm repo add grafana-community https://grafana-community.github.io/helm-charts >/dev/null 2>&1 || true
  helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts >/dev/null 2>&1 || true
  helm repo update >/dev/null
}

# payment 의 버전 표시와 결함 설정을 "한 번의 배포"로 바꾼다. (실습 6)
#   사용법: deploy_payment <버전> [FAULT_이름=값 ...]
#   - 파드 레이블 app.kubernetes.io/version 과 환경 변수 APP_VERSION 을 함께 바꾼다.
#     (레이블은 로그의 service.version 이 되고, 환경 변수는 메트릭 · 트레이스의 버전이 된다)
#   - 적어 주지 않은 FAULT_* 환경 변수는 지운다.
deploy_payment() {
  local version="$1"; shift
  local env key kv value
  env="{\"name\":\"APP_VERSION\",\"value\":\"$version\"}"
  for key in FAULT_LATENCY_MS FAULT_LATENCY_RATE FAULT_ERROR_RATE FAULT_ERROR_METHOD FAULT_CPU_MS FAULT_CPU_RATE; do
    value=""
    for kv in "$@"; do
      if [ "${kv%%=*}" = "$key" ]; then value="${kv#*=}"; fi
    done
    if [ -n "$value" ]; then
      env="$env,{\"name\":\"$key\",\"value\":\"$value\"}"
    else
      env="$env,{\"name\":\"$key\",\"\$patch\":\"delete\"}"
    fi
  done
  kubectl -n shop patch deploy/payment --type=strategic -p     "{\"spec\":{\"template\":{\"metadata\":{\"labels\":{\"app.kubernetes.io/version\":\"$version\"}},\"spec\":{\"containers\":[{\"name\":\"app\",\"env\":[$env]}]}}}}" >/dev/null
  kubectl -n shop rollout status deploy/payment --timeout=300s >/dev/null
}
