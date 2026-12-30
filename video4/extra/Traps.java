package bank;

import com.zaxxer.hikari.HikariDataSource;
import java.io.IOException;
import java.math.BigDecimal;
import java.util.concurrent.*;
import java.util.function.Supplier;
import javax.sql.DataSource;
import org.slf4j.*;
import org.springframework.boot.ApplicationRunner;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.context.annotation.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.*;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/** Only for video 4: service methods that are broken on purpose. Each takes 1 from A1, sends it to the database, and then something goes wrong. */
@Component
class Traps {
    private final AccountRepository accounts;
    Traps(AccountRepository accounts) { this.accounts = accounts; }

    @Transactional public void runtimeFailure() { takeOne(); throw new IllegalStateException("broken on purpose"); }
    @Transactional public void checkedFailure() throws IOException { takeOne(); throw new IOException("broken on purpose"); }
    @Transactional(rollbackFor = Exception.class) public void checkedFailureRepaired() throws IOException { takeOne(); throw new IOException("broken on purpose"); }
    @Transactional public void swallowedFailure() {
        takeOne();
        try { throw new IllegalStateException("broken on purpose"); } catch (IllegalStateException e) { /* wrong on purpose: nobody outside hears it */ }
    }
    @Transactional public String lookWhileOpen(Supplier<Object> otherReader) { takeOne(); return "in the transaction " + accounts.findById("A1").orElseThrow().getBalance() + ", another reader " + otherReader.get(); }
    @Transactional public boolean inTransaction() { return TransactionSynchronizationManager.isActualTransactionActive(); }
    public boolean callsItself() { return inTransaction(); }
    @Transactional public boolean callsItselfInsideOne() { return inTransaction(); }
    /** One short read, then a wait like for a slow web service: no SQL runs, but the line stays taken. */
    @Transactional public void readThenWait(CountDownLatch ready, CountDownLatch gate) throws InterruptedException { accounts.findById("A1"); ready.countDown(); gate.await(20, TimeUnit.SECONDS); }
    private void takeOne() { accounts.findById("A1").orElseThrow().take(BigDecimal.ONE); accounts.flush(); }

    /** One rule for the whole app (Spring 6.2 and later). */
    @Configuration @Profile("all") @EnableTransactionManagement(rollbackOn = RollbackOn.ALL_EXCEPTIONS) static class AllExceptions { }
    interface Broken { void run() throws Exception; }

    @Configuration static class Run {
        private static final Logger log = LoggerFactory.getLogger("traps");
        @Bean ApplicationRunner show(Traps traps, AccountRepository accounts, JdbcTemplate sql, DataSource pool, PlatformTransactionManager tm, ConfigurableApplicationContext app) {
            return args -> {
                Supplier<Object> read = () -> CompletableFuture.supplyAsync(() -> sql.queryForObject("select balance from account where id = 'A1'", Object.class)).join();   // another thread, another line, so never the same transaction
                log.info("manager: {} | transaction around this caller: {}", tm.getClass().getSimpleName(), TransactionSynchronizationManager.isActualTransactionActive());
                one("runtime exception", traps::runtimeFailure, sql, read); one("checked exception", traps::checkedFailure, sql, read);
                if (app.getEnvironment().matchesProfiles("all")) return;
                one("checked, rollbackFor", traps::checkedFailureRepaired, sql, read); one("swallowed exception", traps::swallowedFailure, sql, read);
                sql.update("update account set balance = 100 where id = 'A1'"); log.info("after flush, before commit: {}", traps.lookWhileOpen(read)); log.info("after commit: another reader {}", read.get());
                log.info("from outside: {} | calls itself: {} | calls itself inside a transaction: {}", traps.inTransaction(), traps.callsItself(), traps.callsItselfInsideOne());
                var lines = ((HikariDataSource) pool).getHikariPoolMXBean(); int max = ((HikariDataSource) pool).getMaximumPoolSize(); CountDownLatch ready = new CountDownLatch(max), gate = new CountDownLatch(1);
                try (var workers = Executors.newFixedThreadPool(max + 1)) {
                    for (int i = 0; i < max; i++) workers.submit(() -> { traps.readThenWait(ready, gate); return null; });
                    ready.await(20, TimeUnit.SECONDS); long t0 = System.nanoTime(); var next = workers.submit(() -> accounts.findById("A1").orElseThrow().getId()); Thread.sleep(2000);
                    log.info("lines: max {} | timeout {} ms | active {} | idle {} | waiting {} | next customer served: {}", max, ((HikariDataSource) pool).getConnectionTimeout(), lines.getActiveConnections(), lines.getIdleConnections(), lines.getThreadsAwaitingConnection(), next.isDone());
                    gate.countDown(); next.get(10, TimeUnit.SECONDS); log.info("lines come back: next customer served after {} s", Math.round((System.nanoTime() - t0) / 1e8) / 10.0);
                } finally { gate.countDown(); }
                log.info("at the end: active {}", lines.getActiveConnections());
            };
        }
        private static void one(String name, Broken b, JdbcTemplate sql, Supplier<Object> read) {
            sql.update("update account set balance = 100 where id = 'A1'"); String out = "nothing"; try { b.run(); } catch (Exception e) { out = e.getClass().getSimpleName(); }
            log.info("{}: start 100 | came out: {} | balance {}", name, out, read.get());
        }
    }
}
