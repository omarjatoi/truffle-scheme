package scheme.driver;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Test: the SRFI runner ({@link Srfi}) fails a SRFI's target when it should, on the fixtures in
 * tests/srfi-ours/fixtures (interpreted): a failing check, an Exceptions row whose test passes, a
 * failing R6RS assert, a failing SRFI 64 test, fewer tests than chibi-scheme ran, a test that ends
 * early, a vendored-style test of (srfi 64) with a failing test-assert or of (srfi 78) with a
 * failing check, and an R6RS program whose copy of Larceny's test library reports failing tests
 * each fail it, and so do parts of a vendored file (tests.tsv's parts row) whose table leaves a
 * group out or whose tests don't add up to the file's; every kind of file, every way of counting
 * (SRFI 64's summaries of two outermost groups summed), a listed exception that fails, and a
 * vendored file run only in parts, pass. tests/harness/check_srfi.py's {@code runner} checks harness.py's runner on the same
 * fixtures.
 *
 * <p>
 * {@code Srfi}'s options, without {@code --srfi} and {@code --mode}.
 */
public final class SrfiRunner {

    private SrfiRunner() {
    }

    /** Each fixture SRFI, and a line its problems must have ("" for none: it passes). */
    static final Map<Integer, String> EXPECTED = new LinkedHashMap<>();

    static {
        EXPECTED.put(9001, "");
        EXPECTED.put(9002, "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    unlisted failure");
        EXPECTED.put(9003, "these tests pass, but tests/srfi/README.md lists them as exceptions");
        EXPECTED.put(9004, "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    program.sps");
        EXPECTED.put(9005, "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    a failing SRFI 64 test");
        EXPECTED.put(9006, "short.scm: ran 2 tests, counted by (chibi test), where chibi-scheme's count (vendored.tsv) says 3");
        EXPECTED.put(9007, "aborts.scm: aborted (error: ");
        EXPECTED.put(9008, "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    a failing test-assert");
        EXPECTED.put(9009, "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    fails-78.scm");
        EXPECTED.put(9010, "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    (+ 1 2)\n    (- 5 1)");
        EXPECTED.put(9011, "");
        EXPECTED.put(9012, "these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    part-1.scm\n    part-2.scm");
        EXPECTED.put(9013, "the parts of whole.scm give 2 tests, where chibi-scheme's count (vendored.tsv) says 3");
    }

    public static void main(String[] args) throws Exception {
        Launch launch = new Launch(args);
        Srfi.Dirs dirs = Srfi.Dirs.of(launch);
        List<String> wrong = new ArrayList<>();
        for (Map.Entry<Integer, String> e : EXPECTED.entrySet()) {
            Srfi.Result r = Srfi.check(launch, dirs, e.getKey(), "interpreter");
            String problems = String.join("\n", r.problems());
            boolean right = e.getValue().isEmpty() ? r.problems().isEmpty() && r.pass() == r.expected() : problems.contains(e.getValue());
            Launch.log("fixture " + e.getKey() + ": " + (right ? "as expected" : "WRONG") + " (" + r.pass() + "/" + r.total() + ", " + r.expected() + " expected)" +
                            (problems.isEmpty() ? "" : "\n  " + problems.replace("\n", "\n  ")));
            if (!right) {
                wrong.add(e.getKey() + ": expected " + (e.getValue().isEmpty() ? "no problem" : "a problem with " + e.getValue()) + ", got:\n" + problems + "\n" +
                                Launch.tail(r.output(), 20));
            }
        }
        if (!wrong.isEmpty()) {
            throw Launch.fail("the SRFI runner judges these fixtures wrongly:\n" + String.join("\n", wrong));
        }
    }
}
