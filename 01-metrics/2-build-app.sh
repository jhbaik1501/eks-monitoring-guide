#!/bin/bash
# ---------------------------------------------------------------------------
# 실습 1-2. 샘플 앱(Spring Boot) 이미지를 만들어 내 계정의 ECR 에 올린다. (1분 소요)
#
#   1) ECR 저장소 shop-app 생성
#   2) app/Dockerfile 로 이미지 빌드 (미리 빌드된 JAR 를 Java 21 이미지에 복사)
#   3) ECR 로 push
# ---------------------------------------------------------------------------
source "$(dirname "$0")/../lib.sh"

IMAGE=$(app_image)
REGISTRY="${IMAGE%%/*}"

[ -f "$LAB_HOME/app/dist/shop-app.jar" ] || fail "$LAB_HOME/app/dist/shop-app.jar 가 없습니다. lab-download 를 다시 실행하세요."

step "ECR 저장소 $APP_REPO 를 준비합니다."
if aws ecr describe-repositories --repository-names "$APP_REPO" >/dev/null 2>&1; then
  ok "이미 있습니다."
else
  aws ecr create-repository --repository-name "$APP_REPO" >/dev/null
  ok "새로 만들었습니다."
fi

step "ECR 에 로그인합니다."
aws ecr get-login-password | sudo docker login --username AWS --password-stdin "$REGISTRY"

step "이미지를 빌드합니다."
sudo docker build -t "$IMAGE" "$LAB_HOME/app"

step "이미지를 ECR 로 올립니다."
sudo docker push "$IMAGE"

ok "완료: $IMAGE"
