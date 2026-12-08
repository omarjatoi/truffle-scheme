package scheme.test;

import static org.junit.Assert.assertEquals;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.junit.Test;

/**
 * M15-07: the testing group's libraries (AGENTS.md "Areas", TEST), SRFI 64, 78 and 269, by their
 * names (design.md D21, "Library names"): every alias imports the one library's bindings. What
 * they do is tested by their tests (tests/srfi-ours/64, 78 and 269, and tests/srfi/64), which the
 * SRFI targets run.
 */
public class SrfiTestTest {

    private static final String SCHEME = "scheme";

    /** Every form that names SRFI 64, A Scheme API for test suites (mnemonic: testing). */
    private static final List<String> SRFI_64 = List.of("(srfi 64)", "(srfi 64 testing)", "(srfi :64)", "(srfi :64 testing)", "(srfi srfi-64)", "(srfi testing-64)",
                    "(srfi testing)");

    /** SRFI 78, Lightweight testing (mnemonic: lightweight-testing). */
    private static final List<String> SRFI_78 = List.of("(srfi 78)", "(srfi 78 lightweight-testing)", "(srfi :78)", "(srfi :78 lightweight-testing)", "(srfi srfi-78)",
                    "(srfi lightweight-testing-78)", "(srfi lightweight-testing)");

    /** SRFI 269, Portable Test Definitions: no mnemonic name, and above 260, no {@code :269} (SRFI 261). */
    private static final List<String> SRFI_269 = List.of("(srfi 269)", "(srfi srfi-269)");

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    /**
     * An import of every form, each also prefixed: R7RS §5.2 makes an identifier imported twice
     * with different bindings an error, so the program runs only if every form gives the same.
     */
    private static String imports(List<String> names, String binding) {
        StringBuilder imports = new StringBuilder("(import (scheme base) (scheme write)");
        StringBuilder same = new StringBuilder("(display (list");
        for (int i = 0; i < names.size(); i++) {
            imports.append(' ').append(names.get(i)).append(" (prefix ").append(names.get(i)).append(" p").append(i).append(":)");
            same.append(" (eq? ").append(binding).append(" p").append(i).append(':').append(binding).append(')');
        }
        return imports.append(")\n").toString() + same.append("))\n");
    }

    private static String allTrue(int n) {
        return "(" + String.join(" ", Collections.nCopies(n, "#t")) + ")";
    }

    @Test
    public void srfi64ByEveryName() {
        assertEquals(allTrue(SRFI_64.size()), run(imports(SRFI_64, "test-runner-null")));
    }

    @Test
    public void srfi78ByEveryName() {
        assertEquals(allTrue(SRFI_78.size()) + "\n; *** checks *** : 1 correct, 0 failed.\n",
                        run(imports(SRFI_78, "check-passed?") + "(check-set-mode! 'summary) (check (+ 1 1) => 2) (check-report)"));
    }

    @Test
    public void srfi269ByEveryName() {
        assertEquals(allTrue(SRFI_269.size()), run(imports(SRFI_269, "current-test-runner")));
    }

    /** SRFI 269's default runner runs its tests by SRFI 64, whose simple runner reports them. */
    @Test
    public void srfi269RunsBySrfi64() {
        assertEquals("%%%% Starting test s\nFAIL (= 1 2)\n  group: s / t\n  form: (= 1 2)\n  returned value: #f\n" +
                        "# of expected passes      1\n# of unexpected failures  1\n",
                        run("(import (scheme base) (srfi 269)) (suite \"s\" (test \"t\" () (is (= 1 1)) (is (= 1 2))))"));
    }
}
