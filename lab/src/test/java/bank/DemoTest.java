package bank;

import static org.assertj.core.api.Assertions.assertThat;

import com.zaxxer.hikari.HikariDataSource;
import javax.sql.DataSource;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.*;

/** What goes wrong on purpose (profile demo), and how the transaction and the pool really behave. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = "spring.profiles.active=demo")
class DemoTest {
    @DynamicPropertySource static void key(DynamicPropertyRegistry r) { r.add("spring.security.oauth2.resourceserver.jwt.public-key-location", () -> Web.PUBLIC_KEY); }
    @LocalServerPort int port;
    @Autowired JdbcTemplate sql;
    @Autowired Demo.Probe probe;
    @Autowired DataSource pool;
    final String maya = Web.pass("maya", "transfer");

    @Test void aBugAfterTheFirstChangeIs500AndNoMoneyMoves() {
        sql.update("update account set balance = 100 where id = 'A1'");
        var r = Web.call(port, "POST", "/demo/broken-transfer", maya, null);
        assertThat(r.statusCode()).isEqualTo(500);
        assertThat(r.body()).doesNotContain("boom");                             // the details stay in the log
        assertThat(sql.queryForObject("select balance from account where id = 'A1'", Integer.class)).isEqualTo(100);
    }
    @Test void anEntitySentOutShowsPrivateFields() { assertThat(Web.call(port, "GET", "/demo/entity/A1", maya, null).body()).contains("internalNote"); }
    @Test void aDeskThatCatchesEverythingTurns404And403Into500() {
        assertThat(Web.call(port, "GET", "/transferz", maya, null).statusCode()).isEqualTo(500);
        assertThat(Web.call(port, "GET", "/report", maya, null).statusCode()).isEqualTo(500);
        assertThat(Web.call(port, "GET", "/transferz", null, null).statusCode()).as("the guard is not behind the desk").isEqualTo(401);
    }
    @Test void aCallToHimselfSkipsTheAssistant() {
        assertThat(probe.inTransaction()).as("through the door").isTrue();
        assertThat(probe.callsHimself()).as("own method").isFalse();
        assertThat(probe.getClass()).isNotEqualTo(Demo.Probe.class);              // Spring handed us the stand-in
    }
    @Test void theLineIsTakenWhenTheTransactionStarts() {
        assertThat(((HikariDataSource) pool).getHikariPoolMXBean().getActiveConnections()).isZero();
        assertThat(probe.linesInUseBeforeAnySql()).isEqualTo(1);
    }
    @Test void aCheckedExceptionDoesNotUndo() {
        sql.update("update account set balance = 100 where id = 'A1'");
        try { probe.changeThenThrowChecked(); } catch (Exception expected) { }
        assertThat(sql.queryForObject("select balance from account where id = 'A1'", Integer.class)).isEqualTo(99);
    }
}
