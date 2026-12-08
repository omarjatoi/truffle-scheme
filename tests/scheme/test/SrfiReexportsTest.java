package scheme.test;

import static org.junit.Assert.assertEquals;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;

import org.graalvm.polyglot.Context;
import org.junit.Test;

/**
 * M15-05: the SRFIs R7RS-small provides (design.md D21, class b) re-export R7RS's bindings, so a
 * program that imports one beside the R7RS library it comes from has one binding twice, not two
 * (design.md D7; R7RS §5.2 makes an identifier imported with two bindings an error). SRFI 38's
 * writer and SRFI 45's {@code eager} are the libraries' own.
 */
public class SrfiReexportsTest {

    private static final String SCHEME = "scheme";

    /** The R7RS libraries the re-exports come from, and every re-exporting SRFI. */
    private static final String IMPORTS = "(import (scheme base) (scheme case-lambda) (scheme lazy) (scheme process-context) (scheme read) (scheme write) " +
                    "(srfi 6) (srfi 9) (srfi 11) (srfi 16) (srfi 23) (srfi 34) (srfi 38) (srfi 39) (srfi 45) (srfi 46) (srfi 87) (srfi 98) (srfi 244) ";

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    @Test
    public void eachIsOneBindingWithR7rs() {
        // Each procedure, imported again under a prefix, is R7RS's.
        assertEquals("(#t #t #t #t #t #t #t #t #t #t #t #t)", run(IMPORTS + "(prefix (srfi 6) s6:) (prefix (srfi 23) s23:) (prefix (srfi 34) s34:) " +
                        "(prefix (srfi 38) s38:) (prefix (srfi 39) s39:) (prefix (srfi 45) s45:) (prefix (srfi 98) s98:))" +
                        "(write (list (eq? open-input-string s6:open-input-string) (eq? open-output-string s6:open-output-string) " +
                        "(eq? get-output-string s6:get-output-string) (eq? error s23:error) (eq? raise s34:raise) " +
                        "(eq? with-exception-handler s34:with-exception-handler) (eq? read s38:read/ss) (eq? read s38:read-with-shared-structure) " +
                        "(eq? make-parameter s39:make-parameter) (eq? force s45:force) (eq? get-environment-variable s98:get-environment-variable) " +
                        "(eq? get-environment-variables s98:get-environment-variables)))"));
        // Each syntax keyword, imported twice, is one binding the program uses.
        assertEquals("(1 (2 (3)) caught 4 10 (1 2 3) 6 5 (a b) 7)", run(IMPORTS + ")" +
                        "(define-record-type point (make-point x) point? (x point-x))" +
                        "(define-syntax my-list (syntax-rules ::: () ((_ x :::) (list x :::))))" +
                        "(define p (make-parameter 1))" +
                        "(define-values (a . b) (values 'a 'b))" +
                        "(write (list (point-x (make-point 1)) (let-values (((x . y) (values 2 3))) (list x y))" +
                        "  (guard (e ((eq? e 'oops) 'caught)) (raise 'oops)) (parameterize ((p 4)) (p))" +
                        "  (case 5 ((5) => (lambda (x) (* x 2))) (else 0)) (my-list 1 2 3)" +
                        "  (let*-values (((x) (values 2)) ((y) (values (* x 3)))) y) (force (delay-force (delay 5)))" +
                        "  (list a (car b)) ((case-lambda ((x) x)) 7)))"));
    }

    @Test
    public void srfi38LabelsSharedStructure() {
        // write/ss labels every object it writes twice, as R7RS's write-shared does; a true third
        // argument labels only cycles, as R7RS's write does; read/ss reads the labels.
        assertEquals("(#0=(1) #0#)|((1) (1))|#0=(1 . #0#)|#t", run("(import (scheme base) (scheme write) (srfi 38))" +
                        "(define a (list 1)) (define c (list 1)) (set-cdr! c c)" +
                        "(write/ss (list a a)) (display \"|\")" +
                        "(write-with-shared-structure (list a a) (current-output-port) #t) (display \"|\")" +
                        "(write/ss c (current-output-port) #t) (display \"|\")" +
                        "(write (let ((x (read/ss (open-input-string \"(#0=(1) #0#)\")))) (eq? (car x) (cadr x))))"));
    }

    @Test
    public void srfi45EagerMakesANewPromise() {
        // eager makes a promise of its value, even of a promise, which forcing doesn't force (SRFI
        // 45: (eager expression) is (let ((value expression)) (delay value))); lazy is delay-force.
        assertEquals("(1 #t #f #t 2)", run("(import (scheme base) (scheme lazy) (scheme write) (srfi 45))" +
                        "(define p (delay 2))" +
                        "(write (list (force (eager 1)) (eq? p (force (eager p))) (eq? p (eager p)) (promise? (eager 1)) (force (lazy (eager 2)))))"));
    }
}
