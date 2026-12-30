package bank;

import bank.Slips.*;
import jakarta.validation.Valid;
import java.security.Principal;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

/** The teller window: addresses and status codes only. */
@RestController
public class TransferController {
    private final TransferService service;

    TransferController(TransferService service) { this.service = service; }

    @PostMapping("/transfers")                       // 200, not 201: two accounts change, no new resource is created
    TransferReceipt transfer(@Valid @RequestBody TransferRequest slip, Principal user) { return service.transfer(slip, user.getName()); }

    @GetMapping("/accounts/{id}")
    AccountView view(@PathVariable String id, Principal user) { return service.view(id, user.getName()); }

    /** A rule on the method: checked here, not at the door. */
    @GetMapping("/report") @PreAuthorize("hasAuthority('SCOPE_manager')")
    String report() { return "all is well"; }
}
