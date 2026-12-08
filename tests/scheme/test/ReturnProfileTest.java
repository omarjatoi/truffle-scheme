package scheme.test;

import static org.junit.Assert.assertEquals;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;

import org.graalvm.polyglot.Context;
import org.junit.Test;

/**
 * M14-12: a guard after a continuation captured through another guard's prompt. Compiled
 * immediately (//tests:unit_compile), {@code %call-with-prompt}'s compiled code was compiled before
 * any of its calls had returned in the interpreter, so it never checked its return-type profile;
 * the first guard's prompt, which went on in the interpreter, then returned the capture there and
 * set the profile to {@code Capture}. A call site compiled afterwards cast the second guard's
 * {@code ()} to a {@code Capture}, and suspended its frame into the first guard's capture, long
 * completed: an internal error ("a capture's segments were added to after it was completed"). The
 * fuzzer's compile mode found it (seed 1003, program 410; docs/upstream.md, "A return-type profile
 * set after its callee's compilation"; design.md "Calls and tail calls", "A return-type profile
 * set after its callee's compilation").
 */
public class ReturnProfileTest {

    private static final String SCHEME = "scheme";

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    @Test
    public void aGuardAfterACaptureThroughAnotherGuardsPromptReturnsItsValue() {
        // with-exception-handler called with one argument is an error, which the outer guard
        // catches, after call/cc's capture has passed through the inner guard's prompt.
        assertEquals("caught()", run("(write (guard (e (#t 'caught)) (list (guard (x (#t 0)) 0) (call/cc with-exception-handler))))" +
                        "(write (guard (e (#t 'raised)) '()))"));
    }
}
