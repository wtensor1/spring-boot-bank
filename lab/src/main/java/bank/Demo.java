package bank;

import com.zaxxer.hikari.HikariDataSource;
import java.math.BigDecimal;
import javax.sql.DataSource;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.bind.annotation.*;

/** Only for the videos: things done wrong on purpose. Never part of a normal start. */
@RestController @Profile("demo") @RequestMapping("/demo")
class Demo {
    private final AccountRepository accounts;
    private final Probe probe;

    Demo(AccountRepository accounts, Probe probe) { this.accounts = accounts; this.probe = probe; }

    /** Wrong: the entity leaves the bank, with its private note. */
    @GetMapping("/entity/{id}") Account entity(@PathVariable String id) { return accounts.findById(id).orElseThrow(); }

    @PostMapping("/broken-transfer") void broken() { probe.changeThenBreak(); }

    /** Shows what really happens around a transaction. */
    @Component @Profile("demo")
    static class Probe {
        private final AccountRepository accounts;
        private final DataSource pool;

        Probe(AccountRepository accounts, DataSource pool) { this.accounts = accounts; this.pool = pool; }

        @Transactional public boolean inTransaction() { return TransactionSynchronizationManager.isActualTransactionActive(); }
        public boolean callsHimself() { return inTransaction(); }                 // "this.": the stand-in at the door never hears it
        @Transactional public int linesInUseBeforeAnySql() { return ((HikariDataSource) pool).getHikariPoolMXBean().getActiveConnections(); }
        @Transactional public void changeThenBreak() { change(); throw new IllegalStateException("boom"); }
        @Transactional public void changeThenThrowChecked() throws Exception { change(); throw new Exception("checked"); }
        private void change() { accounts.findById("A1").orElseThrow().take(BigDecimal.ONE); accounts.flush(); }
    }
}
