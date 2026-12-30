package bank;

import jakarta.persistence.LockModeType;
import java.util.*;
import org.springframework.data.jpa.repository.*;

/** The records clerk: only an interface. Spring Data makes the working object at start. */
public interface AccountRepository extends JpaRepository<Account, String> {
    /** Reads the records and keeps others from changing them until the commit (PostgreSQL sees: select … for no key update). Always in the same order, so two transfers can't block each other. */
    @Lock(LockModeType.PESSIMISTIC_WRITE) @Query("select a from Account a where a.id in :ids order by a.id")
    List<Account> findForChange(Collection<String> ids);
}
