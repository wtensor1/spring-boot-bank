package bank;

import org.slf4j.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.context.event.*;
import org.springframework.boot.web.server.context.WebServerInitializedEvent;
import org.springframework.context.annotation.*;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

/** Only for video 1: writes each moment of the start into the log. */
@Component
class Opening {
    private static final Logger log = LoggerFactory.getLogger("opening");

    @EventListener void door(WebServerInitializedEvent e) { log.info("1 the web server listens"); }
    @EventListener void started(ApplicationStartedEvent e) { log.info("2 application started"); }
    @EventListener void ready(ApplicationReadyEvent e) { log.info("4 application ready"); }

    /** A last job before the bank is ready: takes 8 seconds, so that we can look in from outside. */
    @Bean @Profile("slow-opening") ApplicationRunner lastJob() {
        return args -> { log.info("3 last job begins"); Thread.sleep(8000); log.info("3 last job is done"); };
    }
    /** The same kind of missing value, but asked for with @Value: this way is strict. */
    @Component @Profile("strict-value") static class Strict { Strict(@Value("${NOT_SET}") String text) { } }
}
