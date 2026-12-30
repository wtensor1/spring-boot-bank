package bank;

import org.springframework.web.bind.annotation.*;

/** Only for video 6: a real bug, to see that it stays a 500 with both desks. */
@RestController
class Oops { @GetMapping("/oops") String oops() { throw new IllegalStateException("a real bug, private text"); } }
