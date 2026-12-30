package bank;

import org.springframework.context.annotation.*;

@Configuration
class BankConfiguration {
    /** Our own "new", and still a bean: Spring calls this method and manages what it returns. */
    @Bean TransferService transferService(AccountRepository accounts) { return new TransferService(accounts); }
}
