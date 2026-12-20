# 미리 빌드해 둔 JAR(dist/shop-app.jar)를 Java 21 실행 환경 위에 올리기만 한다.
# 소스 빌드는 하지 않으므로 사양이 낮은 bastion 에서도 1~2분이면 끝난다.
FROM public.ecr.aws/amazoncorretto/amazoncorretto:21-al2023-headless

# 스프링 부트는 작업 디렉터리 아래 config/ 폴더의 설정 파일을 자동으로 읽는다.
# 쿠버네티스에서는 ConfigMap 을 /app/config 에 마운트해 설정을 바꾼다.
WORKDIR /app
COPY dist/shop-app.jar /app/shop-app.jar

USER 1000:1000
EXPOSE 8080
# 컨테이너 메모리 한도의 60% 까지를 자바 힙으로 쓴다.
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=60", "-jar", "/app/shop-app.jar"]
