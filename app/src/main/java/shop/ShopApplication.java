package shop;

import io.micrometer.observation.ObservationPredicate;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.annotation.Bean;
import org.springframework.http.server.observation.ServerRequestObservationContext;

/**
 * 관측성 실습용 샘플 서비스.
 *
 * <p>하나의 JAR 안에 세 가지 역할이 들어 있고, SPRING_PROFILES_ACTIVE 값으로 역할을 고른다.
 * <ul>
 *   <li>order   : 주문 API. 주문을 받으면 payment 서비스를 호출한다.</li>
 *   <li>payment : 결제 API. 외부 PG 호출을 흉내 내며, 환경변수로 장애를 주입할 수 있다.</li>
 *   <li>loadgen : order 서비스로 계속 요청을 보내는 부하 발생기.</li>
 * </ul>
 */
@SpringBootApplication
public class ShopApplication {

    public static void main(String[] args) {
        SpringApplication.run(ShopApplication.class, args);
    }

    /**
     * /actuator 로 들어오는 요청(쿠버네티스 헬스체크, Prometheus 지표 수집)은 관측 대상에서 뺀다.
     * 빼지 않으면 몇 초마다 의미 없는 트레이스가 만들어져 실제 사용자 요청을 찾기 어려워진다.
     */
    @Bean
    ObservationPredicate skipActuatorRequests() {
        return (name, context) -> {
            if (context instanceof ServerRequestObservationContext serverContext) {
                return !serverContext.getCarrier().getRequestURI().startsWith("/actuator");
            }
            return true;
        };
    }
}
