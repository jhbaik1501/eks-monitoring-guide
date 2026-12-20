package shop;

import jakarta.servlet.http.HttpServletRequest;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.filter.ServerHttpObservationFilter;

/**
 * payment 서비스: 결제 API.
 *
 * <p>로그는 JSON 한 줄(구조화 로그)로 남긴다 (application.yaml 의 payment 프로파일 참고).
 * addKeyValue 로 넣은 값은 메시지 문자열이 아니라 JSON 의 독립된 필드가 된다.
 */
@RestController
@Profile("payment")
public class PaymentController {

    private static final Logger log = LoggerFactory.getLogger(PaymentController.class);

    public record PaymentRequest(String orderId, long amount, String method) {}

    public record PaymentResponse(String paymentId, String status) {}

    private final PgSimulator pg;

    public PaymentController(PgSimulator pg) {
        this.pg = pg;
    }

    @PostMapping("/api/payments")
    public ResponseEntity<?> pay(@RequestBody PaymentRequest req, HttpServletRequest http) {
        long start = System.nanoTime();
        try {
            pg.riskCheck();
            String paymentId = pg.approve(req.method());
            log.atInfo()
                    .addKeyValue("orderId", req.orderId())
                    .addKeyValue("method", req.method())
                    .addKeyValue("amount", req.amount())
                    .addKeyValue("elapsedMs", elapsedMs(start))
                    .log("payment approved");
            return ResponseEntity.ok(new PaymentResponse(paymentId, "APPROVED"));

        } catch (PgSimulator.PgException e) {
            log.atError()
                    .addKeyValue("orderId", req.orderId())
                    .addKeyValue("method", req.method())
                    .addKeyValue("amount", req.amount())
                    .addKeyValue("pgCode", e.code())
                    .addKeyValue("elapsedMs", elapsedMs(start))
                    .log("payment failed");
            // 서버 스팬을 "오류" 상태로 표시한다 (OrderController.fail 주석 참고).
            ServerHttpObservationFilter.findObservationContext(http)
                    .ifPresent(context -> context.setError(e));
            return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                    .body(Map.of("status", "FAILED", "pgCode", e.code()));
        }
    }

    private static long elapsedMs(long startNanos) {
        return (System.nanoTime() - startNanos) / 1_000_000;
    }
}
