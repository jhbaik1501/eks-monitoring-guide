package shop;

import io.micrometer.observation.Observation;
import io.micrometer.observation.ObservationRegistry;
import java.util.UUID;
import java.util.concurrent.ThreadLocalRandom;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Component;

/**
 * 외부 PG(결제 대행사) 호출을 흉내 낸다. 실제 네트워크 호출은 없고, 잠깐 기다렸다가 승인 번호를 돌려준다.
 *
 * <p>환경변수로 세 가지 장애를 주입할 수 있다 (실습 6에서 사용).
 * <pre>
 *   FAULT_LATENCY_MS / FAULT_LATENCY_RATE   : 일부 요청을 지정한 시간만큼 지연
 *   FAULT_ERROR_RATE / FAULT_ERROR_METHOD   : 일부 요청을 실패 처리 (결제 수단을 지정하면 그 수단만)
 *   FAULT_CPU_MS     / FAULT_CPU_RATE       : 일부 요청의 위험 거래 검사에서 CPU 를 지정한 시간만큼 태움
 * </pre>
 */
@Component
@Profile("payment")
public class PgSimulator {

    private static final Logger log = LoggerFactory.getLogger(PgSimulator.class);

    /** PG 가 거절·오류 응답을 줬을 때 던지는 예외. */
    public static class PgException extends RuntimeException {
        private final String code;

        public PgException(String code, String message) {
            super(message);
            this.code = code;
        }

        public String code() {
            return code;
        }
    }

    private final ObservationRegistry observationRegistry;

    @Value("${fault.latency.ms:0}")
    private long faultLatencyMs;
    @Value("${fault.latency.rate:0}")
    private double faultLatencyRate;
    @Value("${fault.error.rate:0}")
    private double faultErrorRate;
    @Value("${fault.error.method:}")
    private String faultErrorMethod;
    @Value("${fault.cpu.ms:0}")
    private long faultCpuMs;
    @Value("${fault.cpu.rate:0}")
    private double faultCpuRate;

    public PgSimulator(ObservationRegistry observationRegistry) {
        this.observationRegistry = observationRegistry;
    }

    /**
     * PG 승인 요청. Observation 으로 감싸면 한 번에 두 가지가 만들어진다.
     * <ul>
     *   <li>트레이스: "pg.approve" 라는 이름의 스팬 (payment.method 속성 포함)</li>
     *   <li>메트릭: pg_approve_seconds_count / _sum (payment_method, error 라벨 포함)</li>
     * </ul>
     */
    public String approve(String method) {
        return Observation.createNotStarted("pg.approve", observationRegistry)
                .lowCardinalityKeyValue("payment.method", method)
                .observe(() -> callPg(method));
    }

    /**
     * 결제 전 위험 거래 검사를 흉내 낸다. PG 호출과 달리 payment 서비스 자신의 CPU 를 쓰는 구간이다.
     * 별도 스팬을 만들지 않으므로, 여기서 쓴 시간은 트레이스에서 payment 서버 스팬의 "자기 시간"으로 보인다.
     */
    public void riskCheck() {
        if (faultCpuMs > 0 && chance(faultCpuRate)) {
            burnCpu(faultCpuMs);
        }
    }

    private String callPg(String method) {
        // DEBUG 로그는 평소에는 출력되지 않는다. 실습 3에서 로그 레벨을 바꿔 켜 본다.
        log.atDebug().addKeyValue("method", method).log("pg request sent");

        // 평상시 PG 응답 시간: 20~60ms
        sleep(20 + ThreadLocalRandom.current().nextLong(40));

        if (faultLatencyMs > 0 && chance(faultLatencyRate)) {
            sleep(faultLatencyMs);
            log.atWarn()
                    .addKeyValue("method", method)
                    .addKeyValue("pgElapsedMs", faultLatencyMs)
                    .log("pg response slow");
        }

        boolean methodMatches = faultErrorMethod.isBlank() || faultErrorMethod.equals(method);
        if (faultErrorRate > 0 && methodMatches && chance(faultErrorRate)) {
            throw new PgException("PG-5003", "issuer system error");
        }

        return "PAY-" + UUID.randomUUID().toString().substring(0, 8);
    }

    private static boolean chance(double rate) {
        return ThreadLocalRandom.current().nextDouble() < rate;
    }

    private static void sleep(long millis) {
        try {
            Thread.sleep(millis);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    /** 지정한 시간 동안 의미 없는 계산을 반복해 CPU 를 점유한다. */
    private static void burnCpu(long millis) {
        long end = System.nanoTime() + millis * 1_000_000;
        double x = 0;
        while (System.nanoTime() < end) {
            x += Math.sqrt(ThreadLocalRandom.current().nextDouble());
        }
        if (x < 0) {
            throw new IllegalStateException("unreachable");
        }
    }
}
