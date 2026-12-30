package bank;

import jakarta.persistence.*;
import java.math.BigDecimal;

/** Entity: one object for one table row. Not a bean, and it stays inside the bank. */
@Entity
public class Account {
    @Id private String id;
    private String owner;
    private BigDecimal balance;
    private String internalNote;                         // private: must never reach a customer

    protected Account() { }                              // Hibernate makes the object, then fills it from the row

    void take(BigDecimal amount) {
        if (balance.compareTo(amount) < 0) throw new NotEnoughMoney(id);
        balance = balance.subtract(amount);
    }
    void put(BigDecimal amount) { balance = balance.add(amount); }

    public String getId() { return id; }
    public String getOwner() { return owner; }
    public BigDecimal getBalance() { return balance; }
    public String getInternalNote() { return internalNote; }

    static class NotEnoughMoney extends RuntimeException { NotEnoughMoney(String id) { super("Not enough money in " + id); } }
}
