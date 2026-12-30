package bank;

import com.zaxxer.hikari.HikariDataSource;
import java.sql.*;
import javax.sql.DataSource;
import org.slf4j.*;
import org.springframework.boot.ApplicationRunner;
import org.springframework.context.annotation.*;
import org.springframework.core.env.Environment;
import org.springframework.vault.VaultException;
import org.springframework.vault.core.VaultTemplate;

/** Only for video 5: looks at drawers of the vault, and watches old lines and new logins while the password changes. Never logs a secret. */
@Configuration
class Secrets {
    private static final Logger log = LoggerFactory.getLogger("secrets");

    /** The same app, the same pass, two drawers: its own and one of another team. */
    @Bean @Profile("drawers") ApplicationRunner drawers(VaultTemplate vault) {
        return args -> { for (String d : new String[] {"bank", "payroll"})
            try { log.info("drawer {}: {}", d, vault.read("secret/data/" + d) == null ? "empty" : "open"); } catch (VaultException e) { log.info("drawer {}: closed, {}", d, e.getMessage().replaceAll("(?s)^(Status \\d+ \\w+).*", "$1")); } };
    }

    /** Twice a second: a line from the pool, and a really new login with the password that the pool holds. Logs only when a result changes. */
    @Bean @Profile("watch") ApplicationRunner watch(DataSource ds, Environment env) {
        return args -> new Thread(() -> {
            var pool = (HikariDataSource) ds; String first = env.getProperty("db-password"), last = "";
            while (true) {
                String line, login; int open = 0;
                try (var c = ds.getConnection()) { open = age(c); line = "works"; } catch (SQLException e) { line = "none: " + e.getMessage().replaceAll(" \\(.*", "") + " | cause: " + (e.getCause() == null ? "not given" : e.getCause().getMessage()); }
                try (var c = DriverManager.getConnection(pool.getJdbcUrl(), pool.getUsername(), pool.getPassword())) { age(c); login = "works"; } catch (SQLException e) { login = "refused, " + e.getSQLState(); }
                String now = "new login: " + login + " | the app's password: " + (first.equals(env.getProperty("db-password")) ? "as at the start" : "changed") + " | line from the pool: " + line;
                if (!now.equals(last)) { last = now; log.info("{}{}", now, open > 0 ? ", open for " + open + " s" : ""); }
                try { Thread.sleep(500); } catch (InterruptedException e) { return; }
            }
        }, "watch").start();
    }
    /** How long this session is open, asked from the database itself: older than the password change means it logged in with the old password. */
    private static int age(Connection c) throws SQLException { try (var r = c.createStatement().executeQuery("select ceil(extract(epoch from now() - backend_start))::int from pg_stat_activity where pid = pg_backend_pid()")) { r.next(); return r.getInt(1); } }
}
