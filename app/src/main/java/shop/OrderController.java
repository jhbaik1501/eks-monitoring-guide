package shop;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import jakarta.servlet.http.HttpServletRequest;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClientResponseException;
import org.springframework.web.filter.ServerHttpObservationFilter;
import org.springframework.web.server.ResponseStatusException;

/**
 * order 서비스: 주문 API.
 *
 * <p>로그는 일부러 "옛날 방식"의 텍스트 한 줄로 남긴다 (application.yaml 의 order 프로파일 참고).
 * 값들을 key=value 로 메시지 안에 이어 붙이는 형태라, 실습 3에서 정규화 대상이 된다.
 */
@RestController
@Profile("order")
public class OrderController {

    private static final Logger log = LoggerFactory.getLogger(OrderController.class);

    private static final Set<String> PAYMENT_METHODS = Set.of("card", "bank", "point");

    private static final List<Map<String, Object>> ITEMS = List.of(
            Map.of("item", "coffee", "price", 4500),
            Map.of("item", "sandwich", "price", 6800),
            Map.of("item", "salad", "price", 8900));

    public record OrderRequest(String item, Long amount, String method) {}

    public record Order(String orderId, String item, long amount, String method,
                        String paymentId, String status) {}

    private final PaymentClient paymentClient;

    /** 최근 주문 1000건만 메모리에 보관한다 (실습용이므로 DB는 쓰지 않는다). */
    private final Map<String, Order> orders = Collections.synchronizedMap(
            new LinkedHashMap<>() {
                @Override
                protected boolean removeEldestEntry(Map.Entry<String, Order> eldest) {
                    return size() > 1000;
                }
            });

    /** 직접 만든 비즈니스 지표: shop_orders_total{result="success|failed"} */
    private final Counter ordersSuccess;
    private final Counter ordersFailed;

    public OrderController(PaymentClient paymentClient, MeterRegistry registry) {
        this.paymentClient = paymentClient;
        this.ordersSuccess = Counter.builder("shop.orders")
                .description("처리한 주문 수").tag("result", "success").register(registry);
        this.ordersFailed = Counter.builder("shop.orders")
                .description("처리한 주문 수").tag("result", "failed").register(registry);
    }

    @GetMapping("/api/items")
    public List<Map<String, Object>> items() {
        return ITEMS;
    }

    @PostMapping("/api/orders")
    public ResponseEntity<Order> create(@RequestBody OrderRequest req, HttpServletRequest http) {
        if (req.item() == null || req.amount() == null || req.amount() <= 0
                || req.method() == null || !PAYMENT_METHODS.contains(req.method())) {
            // 클라이언트 잘못(4xx)은 서비스 장애가 아니므로 WARN 으로 남긴다.
            log.warn("invalid order request item={} amount={} method={}",
                    req.item(), req.amount(), req.method());
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "invalid order request");
        }

        String orderId = "ORD-" + UUID.randomUUID().toString().substring(0, 8);
        long start = System.nanoTime();
        log.info("order received orderId={} item={} amount={} method={}",
                orderId, req.item(), req.amount(), req.method());

        try {
            // DEBUG 로그는 평소에는 출력되지 않는다. 실습 3에서 로그 레벨을 바꿔 켜 본다.
            log.debug("calling payment service orderId={} method={}", orderId, req.method());
            String paymentId = paymentClient.pay(orderId, req.amount(), req.method());
            Order order = new Order(orderId, req.item(), req.amount(), req.method(), paymentId, "PAID");
            orders.put(orderId, order);
            ordersSuccess.increment();
            log.info("order completed orderId={} paymentId={} elapsedMs={}",
                    orderId, paymentId, elapsedMs(start));
            return ResponseEntity.status(HttpStatus.CREATED).body(order);

        } catch (ResourceAccessException e) {
            // payment 서비스가 제한 시간 안에 응답하지 않았다.
            ordersFailed.increment();
            log.error("payment timeout orderId={} method={} elapsedMs={}",
                    orderId, req.method(), elapsedMs(start));
            throw fail(http, e, HttpStatus.GATEWAY_TIMEOUT, "payment timeout");

        } catch (RestClientResponseException e) {
            // payment 서비스가 오류 응답(4xx/5xx)을 돌려줬다.
            ordersFailed.increment();
            log.error("payment failed orderId={} method={} upstreamStatus={} elapsedMs={}",
                    orderId, req.method(), e.getStatusCode().value(), elapsedMs(start));
            throw fail(http, e, HttpStatus.BAD_GATEWAY, "payment failed");
        }
    }

    @GetMapping("/api/orders/{id}")
    public Order get(@PathVariable String id) {
        Order order = orders.get(id);
        if (order == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "order not found");
        }
        return order;
    }

    /**
     * 5xx 로 응답할 때, 현재 요청의 관측(Observation)에 원인 예외를 기록한다.
     * 이렇게 해야 트레이스의 서버 스팬이 "오류" 상태로 표시되어 Tempo 에서 status=error 로 찾을 수 있다.
     */
    private static ResponseStatusException fail(HttpServletRequest http, Exception cause,
                                                HttpStatus status, String message) {
        ServerHttpObservationFilter.findObservationContext(http)
                .ifPresent(context -> context.setError(cause));
        return new ResponseStatusException(status, message);
    }

    private static long elapsedMs(long startNanos) {
        return (System.nanoTime() - startNanos) / 1_000_000;
    }
}
