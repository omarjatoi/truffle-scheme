package scheme.test;

import static org.junit.Assert.assertEquals;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;

import org.graalvm.polyglot.Context;
import org.junit.Test;

/**
 * Continuation marks on frames (design.md D4, "SRFI 226 and 248"; plan.md M15-59), through the
 * runtime's primitives: {@code (%mark-frame key value thunk)}, which marks the current continuation
 * frame and tail-calls thunk, {@code (%immediate-mark key default proc)}, which tail-calls proc with
 * the current frame's mark, {@code (%continuation-mark-list key)} and {@code (%marks-depth)}, the
 * number of frames that have a node of marks. Run in every unit mode, so under both tortures every
 * non-tail call inside a marked frame suspends it with its node, and the driver that resumes it pops
 * the node.
 */
public class ContinuationMarksTest {

    private static final String SCHEME = "scheme";

    /** What the mark primitives look like as SRFI 226 writes them. */
    private static final String PRELUDE = """
                    (define-syntax wcm
                      (syntax-rules () ((_ k v e) (%mark-frame k v (lambda () e)))))
                    (define (immediate key) (%immediate-mark key #f values))
                    (define (marks key) (%continuation-mark-list key))
                    """;

    private static String output(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, PRELUDE + program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    private static String eval(String program) {
        try (Context context = Context.create(SCHEME)) {
            return context.eval(SCHEME, PRELUDE + program).toString();
        }
    }

    @Test
    public void aFrameSeesItsOwnMark() {
        assertEquals("mark1", eval("(wcm 'key 'mark1 (immediate 'key))"));
        // A non-tail call is a frame of its own, which has no mark.
        assertEquals("(#f)", eval("(wcm 'key 'mark1 (list (immediate 'key)))"));
        // The default, and the value passed on in tail position.
        assertEquals("(default)", eval("(wcm 'other 1 (%immediate-mark 'key 'default list))"));
    }

    @Test
    public void aMarkInTailPositionReplacesTheFramesMark() {
        assertEquals("mark2", eval("(wcm 'key 'mark1 (wcm 'key 'mark2 (immediate 'key)))"));
        assertEquals("(mark2)", eval("(wcm 'key 'mark1 (wcm 'key 'mark2 (marks 'key)))"));
        // Two keys on one frame.
        assertEquals("((mark1) (mark2) 1)", eval("(wcm 'key1 'mark1 (wcm 'key2 'mark2 (list (marks 'key1) (marks 'key2) (%marks-depth))))"));
    }

    @Test
    public void eachFrameKeepsItsMarks() {
        assertEquals("((2 1))", eval("(wcm 'k 1 (list (wcm 'k 2 (marks 'k))))"));
        // A mark's value is any object, the empty list and #f among them.
        assertEquals("((() #f))", eval("(wcm 'k #f (list (wcm 'k '() (marks 'k))))"));
        assertEquals("(mark2)", eval("(wcm 'key 'mark1 (list (wcm 'key 'mark2 (car (marks 'key)))))"));
        // Through a procedure's tail call: the frame is the one waiting at the call site.
        assertEquals("((3 1))", eval("(define (f) (wcm 'k 2 (g))) (define (g) (wcm 'k 3 (marks 'k))) (wcm 'k 1 (list (f)))"));
    }

    @Test
    public void aMarkGoesWhenItsFrameHasItsValue() {
        assertEquals("(() 0)", eval("(begin (wcm 'k 1 (list 1)) (list (marks 'k) (%marks-depth)))"));
        assertEquals("0", eval("(begin (list (wcm 'k 1 (list (wcm 'k 2 (list 2))))) (%marks-depth))"));
    }

    @Test
    public void aTailLoopThatMarksEveryIterationKeepsOneNode() {
        // AGENTS.md rule 5 with marks: each iteration's mark replaces the last.
        assertEquals("(1 . 1)", eval("(define (g) (list 1))" +
                        "(let f ((n 100000)) (if (= n 0) (cons (car (marks 'key)) (%marks-depth)) (wcm 'key n (begin (g) (f (- n 1))))))"));
        // A loop through two procedures, each marking.
        assertEquals("(a 1)", eval("(define (done) (%immediate-mark 'k #f (lambda (v) (list v (%marks-depth)))))" +
                        "(define (a n) (if (= n 0) (done) (wcm 'k 'a (b (- n 1)))))" +
                        "(define (b n) (if (= n 0) (done) (wcm 'k 'b (a (- n 1)))))" +
                        "(a 100001)"));
    }

    @Test
    public void aDeepMarkedRecursionSpills() {
        // Every frame keeps its mark, on the heap once the recursion spills (rule 4).
        assertEquals("((200000 1 200000) 0)", eval("(define (deep n)" +
                        "  (if (= n 0)" +
                        "      (let ((l (marks 'd))) (list (length l) (car l) (%marks-depth)))" +
                        "      (wcm 'd n (car (list (deep (- n 1)))))))" +
                        "(let ((r (deep 200000))) (list r (%marks-depth)))"));
    }

    @Test
    public void reenteredContinuationsBringTheirMarksBack() {
        assertEquals("((inner outer))\n((inner outer))\n((inner outer))\n0\n", output("""
                        (define k #f)
                        (define count 0)
                        (define result
                          (wcm 'r 'outer
                               (list (wcm 'r 'inner (begin (call/cc (lambda (c) (set! k c))) (marks 'r))))))
                        (set! count (+ count 1))
                        (write result) (newline)
                        (if (< count 3) (k 'again))
                        (write (%marks-depth)) (newline)
                        """));
    }

    @Test
    public void promptsCapturedBeforeAnyMarkAreMarkedWhenReentered() {
        // The capture flattens the prompt tag1 into a marker before any mark is set; each re-entry
        // marks its frame, through the marker, and the value it gets pops the mark.
        assertEquals("(((inner (outer 0)) 2))\n(((inner (outer 1)) 2))\n(((inner (outer 2)) 2))\n0\n", output("""
                        (define tag1 (list 1))
                        (define tag2 (list 2))
                        (define k #f)
                        (define n 0)
                        (define r
                          (list (%call-with-prompt tag1
                                  (lambda ()
                                    (let ((v (call/cc (lambda (c) (set! k c) 0))))
                                      (wcm 'k (list 'outer v)
                                           (%call-with-prompt tag2
                                             (lambda () (wcm 'k 'inner (list (marks 'k) (%marks-depth)))))))))))
                        (set! n (+ n 1))
                        (write r) (newline)
                        (if (< n 3) (k n))
                        (write (%marks-depth)) (newline)
                        """));
    }

    @Test
    public void escapesAndAbortsLeaveTheMarksOfWhereTheyGo() {
        // An escape out of marked frames, by an escape-only continuation and by a full one.
        assertEquals("(2 0)", eval("(list (call/cc (lambda (k) (wcm 'k 1 (list (wcm 'k 2 (k (%marks-depth))))))) (%marks-depth))"));
        assertEquals("(2 0)", eval("(define saved #f) (list (call/cc (lambda (k) (set! saved k) (wcm 'k 1 (list (wcm 'k 2 (saved (%marks-depth))))))) (%marks-depth))"));
        // guard's clauses run in the guard's continuation, with its marks.
        assertEquals("((1) 0)", eval("(list (wcm 'k 1 (guard (e (#t (marks 'k))) (list (wcm 'k 2 (raise 'oops))))) (%marks-depth))"));
        assertEquals("((1) 0)", eval("(list (wcm 'k 1 (guard (e (#t (marks 'k))) (list (wcm 'k 2 (car 5))))) (%marks-depth))"));
    }

    @Test
    public void handlersRunWithTheRaisesMarks() {
        // raise-continuable's handler runs on top of the raise, with its frames' marks; they go
        // when the value comes back.
        assertEquals("((2 1) 0)", eval("(list (with-exception-handler (lambda (e) (marks 'k))" +
                        "  (lambda () (wcm 'k 1 (car (list (wcm 'k 2 (raise-continuable 'x)))))))" +
                        " (%marks-depth))"));
    }

    @Test
    public void theDynamicEnvironmentInsideAMarkedFrame() {
        // dynamic-wind and parameterize inside a marked frame keep its marks, and leave it as it
        // was: an escape-only continuation of the frame still escapes at once.
        assertEquals("((1) (1) 5 0)", eval("(define p (make-parameter 0))" +
                        "(list (wcm 'k 1 (dynamic-wind (lambda () #f) (lambda () (marks 'k)) (lambda () #f)))" +
                        "      (wcm 'k 1 (parameterize ((p 1)) (marks 'k)))" +
                        "      (call/cc (lambda (k) (wcm 'k 1 (begin (dynamic-wind (lambda () #f) (lambda () 1) (lambda () #f)) (k 5)))))" +
                        "      (%marks-depth))"));
    }

    @Test
    public void aPromptIsAFrameOfItsOwn() {
        assertEquals("((2 1) 0)", eval("(define tag (list 'tag))" +
                        "(list (wcm 'k 1 (%call-with-prompt tag (lambda () (wcm 'k 2 (marks 'k))))) (%marks-depth))"));
        // A capture to the prompt aborts its frames, and their marks.
        assertEquals("((aborted (1)) 0)", eval("(define tag (list 'tag))" +
                        "(list (wcm 'k 1 (let ((r (%call-with-prompt tag (lambda () (wcm 'k 2 (list (%capture-to-prompt tag (lambda (k) 'aborted)))))))) (list r (marks 'k))))" +
                        "      (%marks-depth))"));
    }

    /**
     * A frame marked again, run often enough to be compiled so: at a call site, in a prompt's body and
     * in a tail loop. The loop that makes a marked frame's tail calls meets the second mark; partial
     * evaluation once followed that into the same loop, without end, so none of these compiled.
     */
    @Test
    public void aFrameMarkedAgainCompiles() {
        assertEquals("(100)", eval("""
                        (define (f n) (wcm 'a n (wcm 'b n (marks 'a))))
                        (let loop ((i 0)) (if (= i 100) (f i) (begin (f i) (loop (+ i 1)))))"""));
        assertEquals("(100)", eval("""
                        (define (f n) (%call-with-prompt 'tag (lambda () (wcm 'a n (wcm 'b n (marks 'a))))))
                        (let loop ((i 0)) (if (= i 100) (f i) (begin (f i) (loop (+ i 1)))))"""));
        assertEquals("(0)", eval("""
                        (define (f n) (if (= n 0) (marks 'a) (wcm 'a (- n 1) (f (- n 1)))))
                        (let loop ((i 0)) (if (= i 100) (f i) (begin (f i) (loop (+ i 1)))))"""));
    }
}
