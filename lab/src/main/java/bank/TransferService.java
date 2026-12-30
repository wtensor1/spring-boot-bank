package bank;

import bank.Slips.*;
import java.util.*;
import java.util.stream.Collectors;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** The banker: rules and transaction. Knows nothing about the web, and keeps no notes about one customer. */
@Service
public class TransferService {
    private final AccountRepository accounts;

    TransferService(AccountRepository accounts) { this.accounts = accounts; }     // injected by the ApplicationContext: no "new" here

    /** Slip in, two records changed, receipt out. No save(): Hibernate compares the records before the commit. */
    @Transactional
    public TransferReceipt transfer(TransferRequest slip, String user) {
        var both = accounts.findForChange(Set.of(slip.from(), slip.to()).stream().toList()).stream().collect(Collectors.toMap(Account::getId, a -> a));
        var from = own(known(both.get(slip.from()), slip.from()), user);
        var to = known(both.get(slip.to()), slip.to());
        from.take(slip.amount());
        to.put(slip.amount());
        return new TransferReceipt(from.getId(), to.getId(), slip.amount(), from.getBalance());
    }

    @Transactional(readOnly = true)
    public AccountView view(String id, String user) { var a = own(known(accounts.findById(id).orElse(null), id), user); return new AccountView(a.getId(), a.getBalance()); }

    private Account known(Account a, String id) { if (a == null) throw new NoSuchAccount(id); return a; }

    /** The rule nobody writes for you: is it your own account? */
    private Account own(Account a, String user) {
        if (!a.getOwner().equals(user)) throw new AccessDeniedException("Not your account");
        return a;
    }

    static class NoSuchAccount extends RuntimeException { NoSuchAccount(String id) { super("No account " + id); } }
}
