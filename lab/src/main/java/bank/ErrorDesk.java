package bank;

import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Profile;
import org.springframework.http.*;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.context.request.WebRequest;
import org.springframework.web.servlet.mvc.method.annotation.ResponseEntityExceptionHandler;

/** The complaints desk. The base class keeps Spring's own answers (404, 405, …); we add only what we know better. */
@RestControllerAdvice @Profile("!demo")
class ErrorDesk extends ResponseEntityExceptionHandler {
    /** 400: say which field is wrong. */
    @Override
    protected ResponseEntity<Object> handleMethodArgumentNotValid(MethodArgumentNotValidException e, HttpHeaders h, HttpStatusCode s, WebRequest r) {
        e.getBody().setDetail(String.join(", ", e.getFieldErrors().stream().map(f -> f.getField() + " " + f.getDefaultMessage()).toList()));
        return super.handleMethodArgumentNotValid(e, h, s, r);
    }
    @ExceptionHandler ProblemDetail unknown(TransferService.NoSuchAccount e) { return ProblemDetail.forStatusAndDetail(HttpStatus.NOT_FOUND, e.getMessage()); }
    @ExceptionHandler ProblemDetail poor(Account.NotEnoughMoney e) { return ProblemDetail.forStatusAndDetail(HttpStatus.CONFLICT, e.getMessage()); }
}

/** A desk that catches everything: easy to write, and wrong. It turns a 404 and a 403 into a 500. */
@RestControllerAdvice @Profile("demo")
class GreedyDesk {
    @ExceptionHandler ProblemDetail all(Exception e) {
        LoggerFactory.getLogger(getClass()).error("Caught by the complaints desk", e);
        return ProblemDetail.forStatusAndDetail(HttpStatus.INTERNAL_SERVER_ERROR, "Something went wrong on our side.");
    }
}
