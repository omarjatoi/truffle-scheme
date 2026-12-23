package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.PolyglotException;
import org.graalvm.polyglot.Value;
import org.graalvm.polyglot.proxy.ProxyExecutable;
import org.junit.Test;

/**
 * The SRFI group CTL (docs/srfi.md): SRFI 226's prompts and composable continuations (design.md D4,
 * "SRFI 226 and 248"; plan.md M15-59). What the SRFI's own tests and examples cover is in {@code
 * tests/srfi/226} and {@code tests/srfi-ours/226}; here, what this runtime could get wrong: the
 * dynamic environment a composable continuation is applied in, forms whose frames it holds, prompts
 * flattened into segments, barriers, and prompts inside a callback from foreign code. Run in every
 * unit mode, so under both tortures every non-tail call flattens the prompts around it.
 */
public class SrfiCtlTest {

    private static final String SCHEME = "scheme";

    private static final String PRELUDE = """
                    (import (scheme base) (scheme write) (srfi 226 prompt) (srfi 226 continuation)
                            (srfi 226 shift-reset) (srfi 226 inspection))
                    (define log '())
                    (define (note x) (set! log (cons x log)))
                    (define (notes) (let ((l (reverse log))) (set! log '()) l))
                    (define p (make-parameter 0))
                    (define tag (make-continuation-prompt-tag 'tag))
                    (define (violation thunk)
                      (guard (c ((continuation-violation? c)
                                 (if (eq? (continuation-violation-prompt-tag c) tag) 'tag 'default)))
                        (thunk)))
                    """;

    private static String eval(String program) {
        try (Context context = Context.newBuilder(SCHEME).allowAllAccess(true).build()) {
            return context.eval(SCHEME, PRELUDE + program).toString();
        }
    }

    // Prompts and aborts.

    @Test
    public void anAbortCallsThePromptsHandlerInItsPlace() {
        assertEquals("(1 foo bar)", eval("(cons 1 (call-with-continuation-prompt (lambda () (+ 1 (abort-current-continuation tag 'foo 'bar))) tag list))"));
        // The default handler installs the prompt again, without a handler, and calls the thunk.
        assertEquals("27", eval("(call-with-continuation-prompt (lambda () (abort-current-continuation tag (lambda () (abort-current-continuation tag (lambda () 27))))) tag)"));
        // To an outer prompt, through an inner one with another tag, running the after-thunks.
        assertEquals("(out (in inner-out outer-out))", eval("""
                        (define r (call-with-continuation-prompt
                          (lambda ()
                            (dynamic-wind (lambda () (note 'in))
                              (lambda ()
                                (call-with-continuation-prompt
                                  (lambda ()
                                    (dynamic-wind (lambda () #f)
                                      (lambda () (list (abort-current-continuation tag 'out)))
                                      (lambda () (note 'inner-out))))))
                              (lambda () (note 'outer-out))))
                          tag values))
                        (list r (notes))"""));
    }

    @Test
    public void anAbortsHandlerRunsInThePromptsDynamicEnvironment() {
        assertEquals("(1 2)", eval("""
                        (parameterize ((p 1))
                          (call-with-continuation-prompt
                            (lambda () (parameterize ((p 2)) (list (abort-current-continuation tag (p)))))
                            tag (lambda (inner) (list (p) inner))))"""));
        assertEquals("(outer inner)", eval("""
                        (with-exception-handler
                          (lambda (c) (list 'outer c))
                          (lambda ()
                            (call-with-continuation-prompt
                              (lambda ()
                                (with-exception-handler
                                  (lambda (c) (list 'wrong c))
                                  (lambda () (abort-current-continuation tag 'inner))))
                              tag raise-continuable)))"""));
    }

    @Test
    public void theRootPromptIsADefaultPrompt() {
        assertEquals("5", eval("(+ 1 (abort-current-continuation (default-continuation-prompt-tag) (lambda () 5)))"));
        assertEquals("(5 (out))", eval(
                        "(dynamic-wind (lambda () #f) (lambda () (abort-current-continuation (default-continuation-prompt-tag) (lambda () (list 5 (notes))))) (lambda () (note 'out)))"));
    }

    @Test
    public void anAbortWithoutAPromptIsAViolation() {
        assertEquals("tag", eval("(violation (lambda () (abort-current-continuation tag)))"));
        assertEquals("tag", eval("(violation (lambda () (call-with-composable-continuation values tag)))"));
        assertEquals("tag", eval("(violation (lambda () (call-with-non-composable-continuation values tag)))"));
        // Its prompt has returned.
        assertEquals("tag", eval("(define k (call-with-continuation-prompt (lambda () (call-with-non-composable-continuation values tag)) tag)) (violation (lambda () (k 1)))"));
        PolyglotException e = assertThrows(PolyglotException.class, () -> eval("(abort-current-continuation tag)"));
        assertTrue(e.getMessage(), e.isGuestException());
    }

    // Continuations up to a prompt.

    @Test
    public void callCCEndsAtTheNearestDefaultPrompt() {
        // The continuation is (* 2 []) alone, and replaces what is inside the nearest default prompt.
        assertEquals("(1 6 (10))", eval("""
                        (define k #f)
                        (define n 0)
                        (define first (call-with-continuation-prompt (lambda () (* 2 (call/cc (lambda (c) (set! k c) 5))))))
                        (note first)
                        (list 1 (call-with-continuation-prompt (lambda () (+ 100 (k 3)))) (notes))"""));
    }

    @Test
    public void aNonComposableContinuationReplacesUpToItsTag() {
        assertEquals("990", eval("""
                        (* 2 (call-with-continuation-prompt
                               (lambda ()
                                 (* 3 (call-with-non-composable-continuation
                                        (lambda (k) (* 5 (call-with-continuation-prompt (lambda () (* 7 (k 11))) tag)))
                                        tag))) tag))"""));
    }

    @Test
    public void aComposableContinuationReturnsToItsCaller() {
        assertEquals("6930", eval("""
                        (* 2 (call-with-continuation-prompt
                               (lambda ()
                                 (* 3 (call-with-composable-continuation
                                        (lambda (k) (* 5 (call-with-continuation-prompt (lambda () (* 7 (k 11))) tag)))
                                        tag))) tag))"""));
        // Many times, and within its own extent.
        assertEquals("(4 5 9 17 25)", eval("""
                        (list (+ 1 (reset 3)) (+ 1 (reset (* 2 (shift k 4)))) (+ 1 (reset (* 2 (shift k (k 4)))))
                              (+ 1 (reset (* 2 (shift k (k (k 4))))))
                              (+ 1 (reset (* 2 (shift k1 (* 3 (shift k2 (k1 (k2 4)))))))))"""));
        assertEquals("(1 2)", eval("(reset (begin (shift k (cons 1 (k 'void))) (shift k (cons 2 (k 'void))) '()))"));
        // Multiple values, in and out.
        assertEquals("(1 2 3)", eval("(call-with-values (lambda () (reset (shift k (k 1 2 3)))) list)"));
        // Of the program's root prompt, too.
        assertEquals("15", eval("(+ 2 (call-with-composable-continuation (lambda (k) (+ 1 (k 10)))))"));
    }

    // A composable continuation in another dynamic environment.

    @Test
    public void aComposableContinuationTakesTheApplicationsEnvironment() {
        // What was bound outside its prompt isn't its.
        assertEquals("(1 3)", eval("""
                        (define c #f)
                        (define x (make-parameter 1))
                        (parameterize ((x 2))
                          (call-with-continuation-prompt
                            (lambda () (call-with-composable-continuation (lambda (k) (set! c k))) (x))))
                        (list (c) (parameterize ((x 3)) (c)))"""));
    }

    @Test
    public void aParameterizeInsideThePromptCarriesTheWholeParameterization() {
        String program = """
                        (define m (make-parameter 0))
                        (define n (make-parameter 0))
                        (define k
                          (parameterize ((m 1))
                            (call-with-continuation-prompt
                              (lambda () (parameterize (BINDINGS) ((call-with-composable-continuation (lambda (k) (lambda () k)))))))))
                        (k (lambda () (list (m) (n))))""";
        assertEquals("(1 0)", eval(program.replace("BINDINGS", "")));
        assertEquals("(1 1)", eval(program.replace("BINDINGS", "(n 1)")));
    }

    @Test
    public void aFormInsideTheContinuationGoesBackToTheApplicationsEnvironment() {
        // Each form's frame is in k; when it returns, the parameter is the application's again.
        assertEquals("((7 1 5) (7 2 5))", eval("""
                        (define k #f)
                        (define q (make-parameter 0))
                        (define (body)
                          (let* ((x (parameterize ((q 7)) (let ((v (call-with-composable-continuation (lambda (c) (set! k c) 1) tag))) (list (q) v))))
                                 (after (p)))
                            (append x (list after))))
                        (define first (parameterize ((p 5)) (call-with-continuation-prompt body tag)))
                        (list first (parameterize ((p 5)) (k 2)))"""));
        assertEquals("((1 (inner x) 0) (2 (inner x) 6))", eval("""
                        (define k #f)
                        (define (body)
                          (let* ((x (with-exception-handler
                                      (lambda (c) (list 'inner c))
                                      (lambda () (let ((v (call-with-composable-continuation (lambda (c) (set! k c) 1) tag))) (list v (raise-continuable 'x)))))))
                            (append x (list (p)))))
                        (define first (call-with-continuation-prompt body tag))
                        (list first (parameterize ((p 6)) (k 2)))"""));
        // The handler outside the continuation is the application's.
        assertEquals("((first y) (second y))", eval("""
                        (define k #f)
                        (define (body)
                          (with-exception-handler
                            (lambda (c) (raise-continuable c))
                            (lambda () (call-with-composable-continuation (lambda (c) (set! k c) #f) tag) #f))
                          (raise-continuable 'y))
                        (define (under name thunk) (with-exception-handler (lambda (c) (list name c)) thunk))
                        (define first (under 'first (lambda () (call-with-continuation-prompt body tag))))
                        (list first (under 'second (lambda () (k #f))))"""));
    }

    @Test
    public void aContinuationsWindersRunAgainOverTheApplications() {
        assertEquals("(before 1 after then outer before 2 after leave)", eval("""
                        (define k #f)
                        (call-with-continuation-prompt
                          (lambda ()
                            (dynamic-wind (lambda () (note 'before))
                              (lambda () (note (call-with-composable-continuation (lambda (c) (set! k c) 1) tag)))
                              (lambda () (note 'after)))) tag)
                        (note 'then)
                        (dynamic-wind (lambda () (note 'outer)) (lambda () (k 2)) (lambda () (note 'leave)))
                        (notes)"""));
        // Within its own extent: the winders nest, each copy with its own, in the right parameterization.
        assertEquals("((in 0) (in 8) (body 8) (out 8) (out 0))", eval("""
                        (define (reset-body)
                          (dynamic-wind (lambda () (note (list 'in (p))))
                            (lambda ()
                              (let ((v (call-with-composable-continuation (lambda (c) (lambda () (parameterize ((p 8)) (c (lambda () (note (list 'body (p)))))))) tag)))
                                (v)))
                            (lambda () (note (list 'out (p))))))
                        (call-with-continuation-prompt reset-body tag)
                        (notes)"""));
        // An escape out of an application runs the copies' after-thunks, once each.
        assertEquals("(escaped (in out in out))", eval("""
                        (define k #f)
                        (call-with-continuation-prompt
                          (lambda ()
                            (dynamic-wind (lambda () (note 'in))
                              (lambda () ((call-with-composable-continuation (lambda (c) (set! k c) (lambda () #f)) tag)))
                              (lambda () (note 'out)))) tag)
                        (define r (call/cc (lambda (return) (k (lambda () (return 'escaped))))))
                        (list r (notes))"""));
    }

    @Test
    public void aGuardInsideTheContinuationCatchesInEveryApplication() {
        assertEquals("(none (caught a 3) (caught b 4))", eval("""
                        (define k #f)
                        (define (body)
                          (guard (c ((memq c '(a b)) (list 'caught c (p))))
                            ((call-with-composable-continuation (lambda (c) (set! k c) (lambda () 'none)) tag))))
                        (define first (call-with-continuation-prompt body tag))
                        (list first
                              (parameterize ((p 3)) (k (lambda () (raise 'a))))
                              (parameterize ((p 4)) (k (lambda () (raise 'b)))))"""));
        // No clause matches: raised again, in the raise's environment in the copy, to the handlers
        // outside the guard when it was captured (the handler stack is one mark, as SRFI 226 has it).
        assertEquals("((5 captured x) back)", eval("""
                        (define k #f)
                        (define (body)
                          (with-exception-handler
                            (lambda (c) (list (p) 'captured c))
                            (lambda ()
                              (guard (c ((eq? c 'other) 'wrong))
                                (parameterize ((p 5)) ((call-with-composable-continuation (lambda (c) (set! k c) (lambda () #f)) tag)))))))
                        (call-with-continuation-prompt body tag)
                        (with-exception-handler
                          (lambda (c) (list 'application c))
                          (lambda () (list (k (lambda () (raise-continuable 'x))) 'back)))"""));
    }

    @Test
    public void callCCsContinuationInTheContinuationIsStillCallCCs() {
        // return is the continuation of the first run, up to the default prompt, not the copy's:
        // though the compiler sees that it only escapes (M5-04), and with a dynamic-wind, where it doesn't.
        String program = """
                        (define k #f)
                        (define n 0)
                        (define (capture) (call-with-composable-continuation (lambda (c) (set! k c) 1) tag))
                        (define r
                          (call-with-continuation-prompt
                            (lambda () (let ((v (call/cc (lambda (return) RECEIVER)))) (list 'got v (p)))) tag))
                        (note r)
                        (set! n (+ n 1))
                        (if (= n 1) (parameterize ((p 6)) (note (list 'returned (k 2)))))
                        (notes)""";
        assertEquals("((got 1 0) (got 2 0))", eval(program.replace("RECEIVER", "(let ((v (capture))) (return v) 'not-reached)")));
        assertEquals("(in out (got 1 0) in out (got 2 0))", eval(program.replace("RECEIVER",
                        "(dynamic-wind (lambda () (note 'in)) (lambda () (return (capture))) (lambda () (note 'out)))")));
    }

    @Test
    public void aContinuationCapturedInAnApplicationIsOfTheCopies() {
        // call/cc in an application of k, invoked in another: both levels' forms go back in order.
        assertEquals("((a 1 0) (a 2 0) (a 3 0))", eval("""
                        (define k #f)
                        (define full #f)
                        (define results '())
                        (define (body)
                          (let ((v (parameterize ((p 9)) ((call-with-composable-continuation (lambda (c) (set! k c) (lambda () 1)) tag)))))
                            (list 'a v (p))))
                        (define (add! r) (set! results (cons r results)))
                        (add! (call-with-continuation-prompt body tag))
                        (define (again)
                          (add! (k (lambda () (call/cc (lambda (c) (set! full c) 2)))))
                          (if (< (length results) 3) (full 3)))
                        (again)
                        (reverse results)"""));
    }

    // Errors.

    @Test
    public void errorsNameTheProcedureTheProgramCalled() {
        String message = "(define (message thunk) (guard (c (#t (error-object-message c))) (thunk)))";
        assertEquals("\"call-with-continuation-prompt: argument 2 is not a continuation prompt tag\"",
                        eval(message + "(message (lambda () (call-with-continuation-prompt (lambda () 1) 'x)))"));
        assertEquals("\"abort-current-continuation: argument 1 is not a continuation prompt tag\"", eval(message + "(message (lambda () (abort-current-continuation 'x)))"));
        assertEquals("\"call-in-continuation: argument 1 is not a continuation\"", eval(message + "(message (lambda () (call-in-continuation car list)))"));
        assertEquals("\"call-in-continuation: argument 2 is not a procedure\"", eval(message + "(message (lambda () (call-in-continuation (call/cc (lambda (k) k)) 1)))"));
        assertEquals("(#t x)", eval("(let ((c (make-continuation-violation 'x))) (list (continuation-violation? c) (continuation-violation-prompt-tag c)))"));
    }

    // Barriers.

    @Test
    public void aBarrierStopsReinstatement() {
        assertEquals("(default ok default)", eval("""
                        (list (violation (lambda () ((call-with-continuation-barrier (lambda () (call/cc values))) 1)))
                              (call/cc (lambda (k) (call-with-continuation-barrier (lambda () (k 'ok)))))
                              (violation (lambda () (call-with-continuation-barrier (lambda () (call-with-composable-continuation values))))))"""));
        // Inside the barrier, a continuation captured inside it is still good.
        assertEquals("103", eval("(call-with-continuation-barrier (lambda () (call/cc (lambda (k) (+ 100 (k 103))))))"));
        assertEquals("(1 2 3)", eval("""
                        (define n 0)
                        (call-with-continuation-barrier
                          (lambda () (let ((k (call/cc values))) (set! n (+ n 1)) (note n) (if (< n 3) (k k)))))
                        (notes)"""));
        assertEquals("((protected 42) (cleaned))", eval("(list (list 'protected (unwind-protect 42 (note 'cleaned))) (notes))"));
    }

    // Inspection.

    @Test
    public void inspection() {
        assertEquals("(#t #t #f #t #f #f)", eval("""
                        (list (continuation? (call/cc values)) (continuation? (call-with-composable-continuation values)) (continuation? values)
                              (non-composable-continuation? (call/cc values)) (non-composable-continuation? (call-with-composable-continuation values))
                              (non-composable-continuation? 1))"""));
        assertEquals("(#t #t #f)", eval("""
                        (call-with-continuation-prompt
                          (lambda ()
                            (list (continuation-prompt-available? tag (call-with-current-continuation values))
                                  (continuation-prompt-available? tag (call-with-non-composable-continuation values tag))
                                  (continuation-prompt-available? tag (call-with-composable-continuation values tag))))
                          tag)"""));
        assertEquals("(#f #t #t)", eval("""
                        (list (continuation-prompt-available? tag) (continuation-prompt-available? (default-continuation-prompt-tag))
                              (call-with-continuation-prompt (lambda () (continuation-prompt-available? tag)) tag))"""));
    }

    @Test
    public void callInContinuationCallsInIt() {
        assertEquals("((3 1) (5 2))", eval("""
                        (define k (call/cc values))
                        (define r #f)
                        (define (at n) (parameterize ((p n)) (call/cc (lambda (c) (call-in-continuation c (lambda (x) (list (p) x)) (if (= n 3) 1 2))))))
                        (list (at 3) (at 5))"""));
        assertEquals("(1 2)", eval("(call-with-values (lambda () (call/cc (lambda (k) (return-to k 1 2)))) list)"));
        assertEquals("13", eval("(+ 3 (call/cc (lambda (k) (+ 1 (call-in k (lambda (x) x) 10)))))"));
        assertThrows(PolyglotException.class, () -> eval("(call-with-composable-continuation (lambda (k) (return-to k 1)))"));
    }

    // Space, and prompts in callbacks.

    @Test
    public void applicationsInTailPositionTakeConstantSpace() {
        // A generator's loop: each step applies the last continuation in tail position.
        assertEquals("45000", eval("""
                        (define (generate n) (reset (let loop ((i 0)) (if (< i n) (begin (shift k (cons i k)) (loop (+ i 1))) '()))))
                        (define (sum s total) (if (null? s) total (sum ((cdr s) #f) (+ total (modulo (car s) 10)))))
                        (sum (generate 10000) 0)"""));
        // A handler called in the prompt's place, again and again.
        assertEquals("done", eval("""
                        (define (loop n) (call-with-continuation-prompt (lambda () (abort-current-continuation tag n)) tag (lambda (n) (if (= n 0) 'done (loop (- n 1))))))
                        (loop 20000)"""));
    }

    @Test
    public void aCallbackHasAPromptOfItsOwn() {
        // Nothing inside a foreign call's callback sees the prompts outside it (design.md D20).
        try (Context context = Context.newBuilder(SCHEME).allowAllAccess(true).build()) {
            Value call = context.eval(SCHEME, PRELUDE + """
                            (lambda (foreign)
                              (call-with-continuation-prompt
                                (lambda ()
                                  (list (foreign (lambda ()
                                                   (list (continuation-prompt-available? tag)
                                                         (+ 1 (abort-current-continuation (default-continuation-prompt-tag) (lambda () 7))))))
                                        (continuation-prompt-available? tag)))
                                tag))""");
            ProxyExecutable foreign = arguments -> arguments[0].execute();
            assertEquals("(7 #t)", call.execute(foreign).toString());
        }
    }

    // Continuation marks.

    private static final String MARKS = """
                    (import (srfi 226 continuation-mark))
                    (define (marks) (continuation-mark-set->list #f 'k))
                    """;

    @Test
    public void aMarkSetEndsAtItsPromptAndAQueryAtItsOwn() {
        String set = MARKS + """
                        (define set
                          (with-continuation-mark 'k 'outside
                            (car (list (call-with-continuation-prompt
                              (lambda ()
                                (with-continuation-mark 'k 'outer
                                  (car (list (call-with-continuation-prompt
                                    (lambda ()
                                      (with-continuation-mark 'k 'inner
                                        (car (list (current-continuation-marks)))))
                                    tag)))))
                              (default-continuation-prompt-tag))))))
                        """;
        assertEquals("(inner outer)", eval(set + "(continuation-mark-set->list set 'k)"));
        assertEquals("(inner)", eval(set + "(continuation-mark-set->list set 'k tag)"));
        assertEquals("(inner none)", eval(set + "(list (continuation-mark-set-first set 'k) (continuation-mark-set-first set 'j 'none))"));
        assertEquals("(#(inner -) #(outer -))", eval(set + "(continuation-mark-set->list* set '(k j) '-)"));
        assertEquals("(#(inner) #(outer))", eval(set + """
                        (let rebuild ((iterator (continuation-mark-set->iterator set '(k))))
                          (let-values (((head next) (iterator))) (if head (cons head (rebuild next)) '())))"""));
        assertEquals("#t", eval(set + "(guard (c ((error-object? c) #t)) (let-values (((head next) ((continuation-mark-set->iterator set '())))) (next)))"));
    }

    @Test
    public void aContinuationsMarksAreThoseOfItsFrames() {
        String k = MARKS + """
                        (define (capture call . tags)
                          (with-continuation-mark 'k 'outside
                            (car (list (call-with-continuation-prompt
                              (lambda () (with-continuation-mark 'k 'inside (car (list (apply call values tags)))))
                              tag)))))
                        """;
        assertEquals("(inside outside)", eval(k + "(continuation-mark-set->list (continuation-marks (capture call/cc)) 'k)"));
        assertEquals("(inside)", eval(k + "(continuation-mark-set->list (continuation-marks (capture call/cc) tag) 'k)"));
        assertEquals("(inside)", eval(k + "(continuation-mark-set->list (continuation-marks (capture call-with-composable-continuation tag) tag) 'k)"));
        assertEquals("default", eval(k + "(violation (lambda () (continuation-marks (capture call-with-composable-continuation tag))))"));
        assertEquals("tag", eval(k + "(violation (lambda () (continuation-marks (call/cc values) tag)))"));
        assertEquals("tag", eval(k + "(violation (lambda () (current-continuation-marks tag)))"));
        assertEquals("tag", eval(k + "(violation (lambda () (continuation-mark-set-first #f 'k 'none tag)))"));
    }

    @Test
    public void anAppliedContinuationsMarksGoOverTheApplications() {
        assertEquals("((inside there) (inside here there))", eval(MARKS + """
                        (define k
                          (call-with-continuation-prompt
                            (lambda ()
                              (with-continuation-mark 'k 'inside
                                (car (list ((call-with-composable-continuation (lambda (k) (abort-current-continuation tag k)) tag))))))
                            tag values))
                        (with-continuation-mark 'k 'there
                          (list (k marks) (with-continuation-mark 'k 'here (car (list (k marks))))))"""));
        // In tail position, of a frame that has a mark of its own: the continuation's frames are others.
        assertEquals("(inside there)", eval(MARKS + """
                        (define k
                          (call-with-continuation-prompt
                            (lambda ()
                              (with-continuation-mark 'k 'inside
                                (car (list ((call-with-composable-continuation (lambda (k) (abort-current-continuation tag k)) tag))))))
                            tag values))
                        (with-continuation-mark 'k 'there (k marks))"""));
    }

    @Test
    public void aFrameHasOneMarkForAKey() {
        assertEquals("(2)", eval(MARKS + "(with-continuation-marks (('k 1) ('j 1)) (with-continuation-mark 'k 2 (marks)))"));
        assertEquals("(no #f 3)", eval(MARKS + """
                        (with-continuation-mark 'k 1
                          (list (call-with-immediate-continuation-mark 'k values 'no)
                                (with-continuation-mark 'k 2 #f)
                                (with-continuation-mark 'k 3 (call-with-immediate-continuation-mark 'k values))))"""));
        assertEquals("(#t #f #f)", eval(MARKS + """
                        (define key (make-continuation-mark-key 'name))
                        (list (continuation-mark-key? key) (continuation-mark-key? 'k) (equal? key (make-continuation-mark-key 'name)))"""));
        assertEquals("#<continuation-mark-set>", eval(MARKS + "(current-continuation-marks)"));
    }
}
