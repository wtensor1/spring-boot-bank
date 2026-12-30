package bank;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

/** The opening checklist starts here. Spring looks for beans in this package and below. */
@SpringBootApplication
public class BankApp {
    public static void main(String[] args) { SpringApplication.run(BankApp.class, args); }
}
