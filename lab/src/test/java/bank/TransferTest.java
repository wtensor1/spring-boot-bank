package bank;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.util.Date;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.*;

/** One transfer through every desk, and every place where it can be refused. Real server, real PostgreSQL. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class TransferTest {
    @DynamicPropertySource static void key(DynamicPropertyRegistry r) { r.add("spring.security.oauth2.resourceserver.jwt.public-key-location", () -> Web.PUBLIC_KEY); }
    @LocalServerPort int port;
    @Autowired JdbcTemplate sql;
    static final String GOOD = "{\"from\":\"A1\",\"to\":\"B2\",\"amount\":50}";
    final String maya = Web.pass("maya", "transfer");

    @BeforeEach void money() { sql.update("update account set balance = case id when 'A1' then 100 else 20 end"); }
    String balances() { return sql.queryForList("select balance from account where id in ('A1','B2') order by id", java.math.BigDecimal.class).stream().map(b -> b.stripTrailingZeros().toPlainString()).toList().toString(); }
    java.net.http.HttpResponse<String> post(String pass, String json) { return Web.call(port, "POST", "/transfers", pass, json); }

    @Test void goodTransferIs200AndBothRowsChangeWithoutSave() {
        var r = post(maya, GOOD);
        assertThat(r.statusCode()).isEqualTo(200);
        assertThat(r.body()).contains("\"from\":\"A1\"", "\"newBalance\":50").doesNotContain("internalNote");
        assertThat(balances()).isEqualTo("[50, 70]");
    }
    /** The column keeps two decimals and rounds: half a cent would leave A1 as it is and still add a cent to B2. */
    @Test void partsOfACentAre400() { assertThat(post(maya, "{\"from\":\"A1\",\"to\":\"B2\",\"amount\":0.005}").statusCode()).isEqualTo(400); assertThat(balances()).isEqualTo("[100, 20]"); }
    @Test void toTheSameAccountIs400() { assertThat(post(maya, "{\"from\":\"A1\",\"to\":\"A1\",\"amount\":5}").statusCode()).isEqualTo(400); }
    /** Ten there and five back, all at the same time: no change may get lost, and nobody may block the other for ever. */
    @Test void transfersAtTheSameTimeLoseNoMoney() {
        var leo = Web.pass("leo", "transfer");
        var codes = java.util.stream.IntStream.range(0, 15).mapToObj(i -> java.util.concurrent.CompletableFuture.supplyAsync(() -> i % 3 == 2
                ? post(leo, "{\"from\":\"B2\",\"to\":\"A1\",\"amount\":1}").statusCode()
                : post(maya, "{\"from\":\"A1\",\"to\":\"B2\",\"amount\":1}").statusCode(), r -> Thread.ofVirtual().start(r))).toList()
                .stream().map(java.util.concurrent.CompletableFuture::join).toList();
        assertThat(codes).containsOnly(200);
        assertThat(balances()).isEqualTo("[95, 25]");
    }
    @Test void badSlipIs400AndNamesTheField() {
        var r = post(maya, "{\"from\":\"A1\",\"to\":\"B2\",\"amount\":-5}");
        assertThat(r.statusCode()).isEqualTo(400);
        assertThat(r.body()).contains("amount", "must be greater than 0");
    }
    @Test void noPassIs401EvenForAnUnknownAddress() {
        assertThat(post(null, GOOD).statusCode()).isEqualTo(401);
        assertThat(Web.call(port, "GET", "/transferz", null, null).statusCode()).isEqualTo(401);
    }
    @Test void spoiledPassesAre401() {
        assertThat(post(Web.pass("maya", "transfer", Web.newKey(), c -> c), GOOD).statusCode()).as("wrong signer").isEqualTo(401);
        assertThat(post(Web.pass("maya", "transfer", Web.KEY, c -> c.audience("other-app")), GOOD).statusCode()).as("made for another app").isEqualTo(401);
        assertThat(post(Web.pass("maya", "transfer", Web.KEY, c -> c.expirationTime(Date.from(Instant.now().minusSeconds(120)))), GOOD).statusCode()).as("expired").isEqualTo(401);
        var parts = maya.split("\\.");
        parts[1] = Web.pass("maya", "transfer manager").split("\\.")[1];     // somebody gives themselves another right
        assertThat(post(String.join(".", parts), GOOD).statusCode()).as("changed").isEqualTo(401);
    }
    @Test void knownButNotAllowedIs403() {
        assertThat(post(Web.pass("maya", "read"), GOOD).statusCode()).as("rule by address").isEqualTo(403);
        assertThat(Web.call(port, "GET", "/report", maya, null).statusCode()).as("rule on the method").isEqualTo(403);
        assertThat(post(Web.pass("leo", "transfer"), GOOD).statusCode()).as("not your own account").isEqualTo(403);
        assertThat(balances()).isEqualTo("[100, 20]");
    }
    @Test void managerSeesTheReport() { assertThat(Web.call(port, "GET", "/report", Web.pass("ana", "manager"), null).statusCode()).isEqualTo(200); }
    @Test void unknownAddressAndUnknownAccountAre404() {
        assertThat(Web.call(port, "GET", "/transferz", maya, null).statusCode()).isEqualTo(404);
        assertThat(post(maya, "{\"from\":\"A1\",\"to\":\"Z9\",\"amount\":5}").statusCode()).isEqualTo(404);
    }
    @Test void notEnoughMoneyIs409() { assertThat(post(maya, "{\"from\":\"A1\",\"to\":\"B2\",\"amount\":500}").statusCode()).isEqualTo(409); assertThat(balances()).isEqualTo("[100, 20]"); }
    @Test void viewHidesPrivateFields() { assertThat(Web.call(port, "GET", "/accounts/A1", maya, null).body()).contains("\"balance\"").doesNotContain("internalNote"); }
    @Test void healthIsOpenButOtherPagesAreNot() {
        assertThat(Web.call(port, "GET", "/actuator/health/readiness", null, null).statusCode()).isEqualTo(200);
        assertThat(Web.call(port, "GET", "/actuator/env", null, null).statusCode()).isEqualTo(401);
        assertThat(Web.call(port, "GET", "/actuator/env", Web.pass("ana", "manager"), null).statusCode()).as("not switched on").isIn(403, 404);
    }
}
