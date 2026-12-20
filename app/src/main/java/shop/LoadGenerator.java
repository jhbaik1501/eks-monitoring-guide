package shop;

import java.time.Duration;
import java.util.Map;
import java.util.concurrent.ConcurrentLinkedDeque;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.ThreadLocalRandom;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.annotation.Profile;
import org.springframework.context.event.EventListener;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientResponseException;

/**
 * loadgen: order 서비스로 일정한 속도의 요청을 계속 보낸다 (실제 사용자를 대신한다).
 *
 * <p>요청 구성: 주문 생성 70%, 주문 조회 20%, 상품 목록 10%.
 * 결제 수단은 card 60%, bank 25%, point 15% 이고, 가끔 잘못된 요청(400)과 없는 주문 조회(404)도 섞는다.
 */
@Component
@Profile("loadgen")
public class LoadGenerator {

    private static final Logger log = LoggerFactory.getLogger(LoadGenerator.class);

    private static final String[] ITEMS = {"coffee", "sandwich", "salad"};

    private final RestClient client;
    private final int rps;

    private final AtomicLong ok = new AtomicLong();
    private final AtomicLong clientError = new AtomicLong();
    private final AtomicLong serverError = new AtomicLong();
    private final AtomicLong noResponse = new AtomicLong();
    private final AtomicLong dropped = new AtomicLong();

    private final ScheduledExecutorService scheduler = Executors.newScheduledThreadPool(2, daemon("loadgen-timer"));
    /**
     * 동시에 보낼 수 있는 요청은 32개까지다. 서버가 느려져 32개가 모두 응답을 기다리는 중이면
     * 새 요청은 쌓아 두지 않고 버린다 (쌓아 두면 서버가 회복된 순간 밀린 요청이 한꺼번에 쏟아진다).
     */
    private final ExecutorService workers = new ThreadPoolExecutor(32, 32, 0L, TimeUnit.MILLISECONDS,
            new SynchronousQueue<>(), daemon("loadgen-worker"),
            (task, executor) -> dropped.incrementAndGet());
    private final ConcurrentLinkedDeque<String> recentOrderIds = new ConcurrentLinkedDeque<>();


    public LoadGenerator(RestClient.Builder builder,
                         @Value("${loadgen.target-url}") String targetUrl,
                         @Value("${loadgen.rps}") int rps) {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(1));
        factory.setReadTimeout(Duration.ofSeconds(5));
        this.client = builder.baseUrl(targetUrl).requestFactory(factory).build();
        this.rps = Math.max(1, rps);
    }

    @EventListener(ApplicationReadyEvent.class)
    public void start() {
        long periodMicros = 1_000_000L / rps;
        scheduler.scheduleAtFixedRate(() -> workers.execute(this::sendOne), 0, periodMicros, TimeUnit.MICROSECONDS);
        scheduler.scheduleAtFixedRate(this::report, 30, 30, TimeUnit.SECONDS);
        log.info("load generator started rps={}", rps);
    }

    private void sendOne() {
        double dice = ThreadLocalRandom.current().nextDouble();
        try {
            if (dice < 0.70) {
                createOrder();
            } else if (dice < 0.90) {
                getOrder();
            } else {
                client.get().uri("/api/items").retrieve().toBodilessEntity();
            }
            ok.incrementAndGet();
        } catch (RestClientResponseException e) {
            if (e.getStatusCode().is4xxClientError()) {
                clientError.incrementAndGet();
            } else {
                serverError.incrementAndGet();
            }
        } catch (Exception e) {
            // 연결 실패 또는 제한 시간 초과
            noResponse.incrementAndGet();
        }
    }

    private void createOrder() {
        ThreadLocalRandom random = ThreadLocalRandom.current();
        String item = ITEMS[random.nextInt(ITEMS.length)];
        long amount = (1 + random.nextInt(5)) * 4500L;
        Map<?, ?> order = client.post().uri("/api/orders")
                .body(Map.of("item", item, "amount", amount, "method", pickMethod()))
                .retrieve()
                .body(Map.class);
        if (order != null && order.get("orderId") != null) {
            recentOrderIds.addLast(order.get("orderId").toString());
            if (recentOrderIds.size() > 200) {
                recentOrderIds.pollFirst();
            }
        }
    }

    private void getOrder() {
        String id = recentOrderIds.peekLast();
        if (id == null || ThreadLocalRandom.current().nextDouble() < 0.05) {
            id = "ORD-unknown";   // 없는 주문 조회 -> 404
        }
        // 주문 번호를 URI 템플릿의 변수로 넘긴다. 이렇게 해야 지표의 uri 라벨이 "/api/orders/{id}" 하나로 유지된다.
        client.get().uri("/api/orders/{id}", id).retrieve().toBodilessEntity();
    }

    private static String pickMethod() {
        double dice = ThreadLocalRandom.current().nextDouble();
        if (dice < 0.02) {
            return "coupon";      // 지원하지 않는 결제 수단 -> 400
        } else if (dice < 0.61) {
            return "card";
        } else if (dice < 0.85) {
            return "bank";
        }
        return "point";
    }

    private void report() {
        log.info("load report ok={} clientError={} serverError={} noResponse={} dropped={}",
                ok.getAndSet(0), clientError.getAndSet(0), serverError.getAndSet(0),
                noResponse.getAndSet(0), dropped.getAndSet(0));
    }

    private static java.util.concurrent.ThreadFactory daemon(String name) {
        return runnable -> {
            Thread thread = new Thread(runnable, name);
            thread.setDaemon(true);
            return thread;
        };
    }
}
