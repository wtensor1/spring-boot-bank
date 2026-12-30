package bank;

import org.springframework.data.jpa.repository.JpaRepository;

/** The records clerk: only an interface. FIRST VERSION, with the bug: nothing here locks the rows. Only for the film. */
public interface AccountRepository extends JpaRepository<Account, String> { }
