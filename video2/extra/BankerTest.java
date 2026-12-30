package bank;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

import java.math.BigDecimal;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

/** A bank rule, tested without Spring, without Tomcat and without a database. */
class BankerTest {
    @Test void notEnoughMoneyMovesNothing() {
        AccountRepository standIn = mock(AccountRepository.class);
        TransferService banker = new TransferService(standIn);                  // our own "new": here it is right
        Account a1 = account("A1", "maya", 100), b2 = account("B2", "ben", 20);
        when(standIn.findForChange(any())).thenReturn(List.of(a1, b2));

        assertThatThrownBy(() -> banker.transfer(new Slips.TransferRequest("A1", "B2", new BigDecimal(500)), "maya")).isInstanceOf(Account.NotEnoughMoney.class);
        assertThat(a1.getBalance()).isEqualByComparingTo("100"); assertThat(b2.getBalance()).isEqualByComparingTo("20");
    }
    private static Account account(String id, String owner, int balance) {
        var a = new Account(); ReflectionTestUtils.setField(a, "id", id); ReflectionTestUtils.setField(a, "owner", owner); ReflectionTestUtils.setField(a, "balance", new BigDecimal(balance)); return a;
    }
}
