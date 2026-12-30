package bank;

import org.slf4j.*;
import org.springframework.web.context.request.*;

/** Only for the tests of video 7: holds a transfer at one chosen moment, so that the app can be stopped exactly there. Header X-Hold: "before 5" or "after 5" (seconds). */
class Hold {
    private static final Logger LOG = LoggerFactory.getLogger("hold");

    static void at(String moment) {
        var h = RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes a ? a.getRequest().getHeader("X-Hold") : null;
        if (h == null || !h.startsWith(moment)) return;
        LOG.info("HOLD {} the commit", moment);
        try { Thread.sleep(1000L * Integer.parseInt(h.split(" ")[1])); } catch (InterruptedException e) { LOG.info("HOLD interrupted"); Thread.currentThread().interrupt(); }
    }
}
