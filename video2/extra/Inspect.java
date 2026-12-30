package bank;

import java.lang.reflect.Proxy;
import org.slf4j.*;
import org.springframework.aop.framework.AopProxyUtils;
import org.springframework.beans.factory.config.*;
import org.springframework.boot.ApplicationRunner;
import org.springframework.context.annotation.*;
import org.springframework.context.ConfigurableApplicationContext;

/** Only for video 2: looks at the real objects in the running app. */
@Configuration
class Inspect {
    private static final Logger log = LoggerFactory.getLogger("inspect");

    /** Writes a line when a bean of our own chain is finished. */
    @Bean static BeanPostProcessor order() {
        return new BeanPostProcessor() {
            @Override public Object postProcessAfterInitialization(Object b, String name) {
                if (name.matches("accountRepository|transferService|transferController")) log.info("finished: {}", name);
                return b;
            }
        };
    }
    @Bean ApplicationRunner look(ConfigurableApplicationContext app) {
        return args -> {
            var clerk = app.getBean(AccountRepository.class);
            log.info("clerk: {} | is an AccountRepository: {} | proxy: {} | works for it: {}", clerk.getClass().getName(), clerk instanceof AccountRepository, Proxy.isProxyClass(clerk.getClass()), AopProxyUtils.ultimateTargetClass(clerk).getName());
            log.info("clerk reads A1: {}", clerk.findById("A1").orElseThrow().getId());
            var names = app.getBeanNamesForType(TransferService.class); var def = app.getBeanFactory().getBeanDefinition(names[0]);
            log.info("bankers: {} | scope: {} | made by method: {} | same object twice: {}", names.length, app.getBeanFactory().getMergedBeanDefinition(names[0]).getScope(), def.getFactoryMethodName(), app.getBean(names[0]) == app.getBean(names[0]));
            log.info("receipts known to the manager: {}", app.getBeanNamesForType(Slips.TransferReceipt.class).length);
            log.info("next door, outside the package: {}", app.containsBean("nextDoor"));
        };
    }
}
