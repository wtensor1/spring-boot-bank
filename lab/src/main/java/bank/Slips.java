package bank;

import jakarta.validation.constraints.*;
import java.math.BigDecimal;

/** The paper slips (DTOs): only the fields for one job, one way. */
public interface Slips {
    record TransferRequest(@NotBlank String from, @NotBlank String to, @NotNull @Positive @Digits(integer = 10, fraction = 2) BigDecimal amount) {
        @AssertTrue(message = "must be two different accounts") boolean isTwoAccounts() { return from == null || !from.equals(to); }
    }
    record TransferReceipt(String from, String to, BigDecimal amount, BigDecimal newBalance) { }
    record AccountView(String id, BigDecimal balance) { }
}
