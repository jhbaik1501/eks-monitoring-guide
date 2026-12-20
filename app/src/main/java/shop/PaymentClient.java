package shop;

import java.time.Duration;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

/**
 * order 서비스가 payment 서비스를 호출할 때 쓰는 HTTP 클라이언트.
 *
 * <p>스프링이 만들어 주는 RestClient.Builder 를 그대로 받아 쓰는 것이 핵심이다.
 * 이 Builder 에는 관측 기능이 이미 연결되어 있어서, 따로 코드를 쓰지 않아도
 * <ul>
 *   <li>호출마다 클라이언트 스팬이 만들어지고,</li>
 *   <li>요청 헤더에 traceparent 가 실려 payment 쪽 스팬과 한 트레이스로 이어지며,</li>
 *   <li>http_client_requests_seconds 지표가 쌓인다.</li>
 * </ul>
 */
@Component
@Profile("order")
public class PaymentClient {

    public record PaymentRequest(String orderId, long amount, String method) {}

    public record PaymentResponse(String paymentId, String status) {}

    private final RestClient client;

    public PaymentClient(RestClient.Builder builder,
                         @Value("${shop.payment-url}") String paymentUrl) {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(1));
        // payment 가 3초 안에 응답하지 않으면 포기한다 (ResourceAccessException 발생).
        factory.setReadTimeout(Duration.ofSeconds(3));
        this.client = builder.baseUrl(paymentUrl).requestFactory(factory).build();
    }

    public String pay(String orderId, long amount, String method) {
        PaymentResponse response = client.post()
                .uri("/api/payments")
                .body(new PaymentRequest(orderId, amount, method))
                .retrieve()
                .body(PaymentResponse.class);
        return response == null ? null : response.paymentId();
    }
}
