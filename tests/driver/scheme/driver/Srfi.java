package scheme.driver;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;

/**
 * Test: a SRFI's tests (tests/srfi/<N>/, vendored, and tests/srfi-ours/<N>/, ours), interpreted,
 * compiled or under torture (either kind: {@link Launch#vmArgs}), pass every test but the ones
 * tests/srfi/README.md's Exceptions table lists for the SRFI, and those fail (design.md D21, "How
 * the tests run"). Each file runs by its kind, in a fresh context of one ConformanceRunner, and
 * gives as many tests as its tests.tsv, chibi-scheme (vendored.tsv) or the default of one says.
 * A sharded test (tests/harness/defs.bzl's _SRFI_SHARDS) runs its shard's files ({@link Shard}).
 * Writes its counts to result.json among the test's outputs ({@code r7rs -- conformance-report}).
 * tests/harness/harness.py's SrfiSuite is the same runner in Python, for the native launcher and
 * {@code r7rs -- test --srfi}.
 *
 * <p>
 * {@code --module-path=JARS --srfi=N --vendored=DIR --ours=DIR --drivers=DIR --lib=DIR
 * --readme=FILE --mode=interpreter|compile|torture|torture_owned}: the directories hold
 * {@code <N>/}, as tests/srfi and tests/srfi-ours do.
 */
public final class Srfi {

    private static final Pattern RESULT_LINE = Pattern.compile("^@@r7rs-test (BEGIN|PASS|FAIL|ERROR|SKIP|END) ?(.*)$");
    private static final Pattern SECTION_LINE = Pattern.compile("^@@section (\\S+) (.*)$");
    private static final Pattern SRFI_64_SUMMARY = Pattern.compile("^# of (expected passes|expected failures|unexpected successes|unexpected failures|skipped tests)\\s+(\\d+)\\s*$");
    private static final Pattern SRFI_64_FAILURE = Pattern.compile("^(?:\\S*:\\d*: )?(?:FAIL|XPASS)(?: (.*))?$");
    private static final Pattern SRFI_78_SUMMARY = Pattern.compile("\\*\\*\\* checks \\*\\*\\* : (\\d+) correct, (\\d+) failed");
    /** Larceny's test library's summary (its tests/scheme/test.sld, which SRFI 128's test copies). */
    private static final Pattern LARCENY_SUMMARY = Pattern.compile("^(?:(\\d+) tests passed|(\\d+) of (\\d+) tests failed\\.)$");
    /** Line breaks as Python's str.splitlines() (the harness's) sees them. */
    private static final Pattern LINE_BREAK = Pattern.compile("\r\n|[\n\r\u000B\u000C\u001C\u001D\u001E\u0085  ]");
    /** The kinds of file that run, and the driver each runs through (null: the file itself). */
    private static final Map<String, String> DRIVERS = Map.of("r7rs-program", "", "chibi-test", "chibi-test.scm", "r6rs-program", "r6rs-program.scm");

    /** How a test with checks of its own is counted: one test, passed when it ends well. */
    private static final String BY_END = "its end";

    private Srfi() {
    }

    /** Where a SRFI's tests are. */
    record Dirs(Path vendored, Path ours, Path drivers, Path lib, Path readme) {
        static Dirs of(Launch launch) {
            return new Dirs(Launch.runfile(launch.option("vendored")), Launch.runfile(launch.option("ours")), Launch.runfile(launch.option("drivers")),
                            Launch.runfile(launch.option("lib")), Launch.runfile(launch.option("readme")));
        }
    }

    /** A file that runs: its name (its path in its directory), kind, path, and its number of tests and where that comes from. */
    record TestFile(String name, String kind, Path path, int total, String totalFrom) {
    }

    /** What a file's output says: tests passed, the failing tests' names, whether it ran to its end, and how it was counted. */
    record Count(int pass, List<String> failing, boolean complete, String how) {
    }

    /** A SRFI's result: its counts, and what is wrong (nothing when it passes). */
    record Result(int pass, int total, int expected, List<String> problems, String output) {
    }

    /**
     * One of the shards a Bazel test runs in: of a SRFI's files, in order, every total-th from the
     * index-th, so each file is in one shard, and neighbours, often alike in cost, are in different
     * ones.
     */
    record Shard(int index, int total) {
        /** The whole SRFI, in a test without shards. */
        static final Shard ALL = new Shard(0, 1);

        Shard {
            if (index < 0 || index >= total) {
                throw new IllegalArgumentException("shard " + index + " of " + total);
            }
        }

        /** This test's shard, as Bazel's environment gives it; tells Bazel the test knows about shards. */
        static Shard ofTest() throws IOException {
            String total = System.getenv("TEST_TOTAL_SHARDS");
            if (total == null) {
                return ALL;
            }
            Files.writeString(Path.of(System.getenv("TEST_SHARD_STATUS_FILE")), "");
            return new Shard(Integer.parseInt(System.getenv("TEST_SHARD_INDEX")), Integer.parseInt(total));
        }

        <T> List<T> of(List<T> files) {
            List<T> mine = new ArrayList<>();
            for (int i = index; i < files.size(); i += total) {
                mine.add(files.get(i));
            }
            return mine;
        }
    }

    public static void main(String[] args) throws Exception {
        Launch launch = new Launch(args);
        int number = Integer.parseInt(launch.option("srfi"));
        String mode = launch.option("mode");
        Shard shard = Shard.ofTest();
        String what = "SRFI " + number + " (" + mode + ")" + (shard.total() == 1 ? "" : ", shard " + (shard.index() + 1) + " of " + shard.total());
        Result r = check(launch, Dirs.of(launch), number, mode, shard);
        String json = String.format(Locale.ROOT, "{\"complete\": %s, \"expected\": %d, \"mode\": \"%s\", \"pass\": %d, \"srfi\": %d, \"total\": %d}%n",
                        r.problems().isEmpty(), r.expected(), mode, r.pass(), number, r.total());
        String outputs = System.getenv("TEST_UNDECLARED_OUTPUTS_DIR");
        if (outputs != null) {
            Files.writeString(Path.of(outputs, "result.json"), json);
        }
        Launch.log(what + ": " + r.pass() + "/" + r.total() + ", " + r.expected() + " expected");
        if (!r.problems().isEmpty()) {
            throw Launch.fail(what + ": " + String.join("\n", r.problems()) + "\n\n" + Launch.tail(r.output(), 40));
        }
    }

    /**
     * Runs a shard of SRFI number's tests in a mode and judges them. What the manifests say of the
     * whole SRFI (parts that add up) every shard checks.
     */
    static Result check(Launch launch, Dirs dirs, int number, String mode, Shard shard) throws IOException, InterruptedException {
        Path vendored = dirs.vendored().resolve(String.valueOf(number));
        Path ours = dirs.ours().resolve(String.valueOf(number));
        List<String> problems = new ArrayList<>();
        List<TestFile> all = files(number, vendored, ours, problems);
        if (all.isEmpty()) {
            throw Launch.fail("SRFI " + number + ": no test to run in " + vendored + " or " + ours);
        }
        List<String> listed = exceptions(dirs.readme()).getOrDefault(number, List.of());
        if (all.size() < shard.total()) {
            problems.add(shard.total() + " shards for " + all.size() + " files: a shard would run nothing");
            return new Result(0, 0, 0, problems, "");
        }
        if (shard.total() > 1 && !listed.isEmpty()) {
            problems.add("a SRFI with rows in tests/srfi/README.md's Exceptions table can't run in shards: " +
                            "a row doesn't name its test's file, so no shard could tell a listed test that passes from another shard's");
            return new Result(0, 0, 0, problems, "");
        }
        List<TestFile> files = shard.of(all);

        // A fresh working directory that links the test directories' files, as chibi runs them from
        // the top of theirs; and lib/, where the library path finds a chibi-test as (srfi N test).
        Path workdir = Files.createTempDirectory(Path.of(System.getenv("TEST_TMPDIR")), "srfi-" + number + "-");
        for (Path dir : List.of(vendored, ours)) {
            if (Files.isDirectory(dir)) {
                try (Stream<Path> entries = Files.list(dir)) {
                    for (Path entry : entries.toList()) {
                        Path link = workdir.resolve(entry.getFileName().toString());
                        if (!Files.exists(link)) {
                            Files.createSymbolicLink(link, entry.toAbsolutePath());
                        }
                    }
                }
            }
        }
        Path lib = Files.createDirectories(workdir.resolve("srfi-lib"));
        List<String> runner = new ArrayList<>(List.of("-I", dirs.lib().toString(), "-I", lib.toString()));
        for (Path dir : List.of(vendored, ours)) {
            if (Files.isDirectory(dir)) {
                runner.addAll(List.of("-I", dir.toString()));
            }
        }
        runner.addAll(List.of("-C", workdir.toString()));
        for (TestFile file : files) {
            String driver = DRIVERS.get(file.kind());
            if (driver.isEmpty()) {
                runner.add(file.path().toString());
                continue;
            }
            if (file.kind().equals("chibi-test")) {
                Path library = Files.createDirectories(lib.resolve("srfi").resolve(String.valueOf(number))).resolve("test.sld");
                Files.createSymbolicLink(library, file.path().toAbsolutePath());
                runner.addAll(List.of("--arg", String.valueOf(number)));
            } else {
                runner.addAll(List.of("--arg", file.path().toString()));
            }
            runner.add(dirs.drivers().resolve(driver).toString());
        }
        // Each file's time, logged as its @@section line comes: the first file's includes starting the JVM.
        long[] last = {System.nanoTime()};
        int[] done = {0};
        Launch.Result r = launch.run(Launch.vmArgs(mode.equals("compile"), mode.startsWith("torture") ? mode : null),
                        "scheme.launcher/scheme.launcher.ConformanceRunner", runner, null, null, 900, line -> {
                            if (line.startsWith("@@section ") && done[0] < files.size()) {
                                long now = System.nanoTime();
                                Launch.log(String.format(Locale.ROOT, "SRFI %d (%s): %s took %.1f s", number, mode, files.get(done[0]).name(), (now - last[0]) / 1e9));
                                last[0] = now;
                                done[0]++;
                            }
                        });
        String output = r.out() + r.err();

        // A file's output ends at its @@section line, which carries the runner's message.
        List<String> outputs = new ArrayList<>();
        List<String> messages = new ArrayList<>();
        StringBuilder current = new StringBuilder();
        for (String line : LINE_BREAK.split(output, -1)) {
            Matcher m = SECTION_LINE.matcher(line);
            if (m.matches() && messages.size() < files.size()) {
                outputs.add(current.toString());
                messages.add(m.group(2));
                current.setLength(0);
            } else {
                current.append(line).append('\n');
            }
        }
        if (r.status() != 0 || messages.size() != files.size()) {
            throw Launch.fail("ConformanceRunner failed (exit " + r.status() + "); " + messages.size() + " of " + files.size() + " files ran:\n" + output);
        }
        Result judged = judge(files, outputs, messages, listed, output);
        problems.addAll(judged.problems());
        return new Result(judged.pass(), judged.total(), judged.expected(), problems, output);
    }

    /**
     * Whether the files' outputs pass: each ran to its end and gave its number of tests, and every
     * test passed but the listed exceptions, which failed.
     */
    static Result judge(List<TestFile> files, List<String> outputs, List<String> messages, List<String> listed, String output) {
        List<String> problems = new ArrayList<>();
        List<String> failing = new ArrayList<>();
        int pass = 0;
        int total = 0;
        for (int i = 0; i < files.size(); i++) {
            TestFile file = files.get(i);
            String message = messages.get(i);
            Count c = count(file.name(), outputs.get(i), message);
            pass += c.pass();
            total += file.total();
            failing.addAll(c.failing());
            // A test counted by its end fails by not ending well; one counted from its output must
            // end, with 0 unless a test failed.
            boolean ended = c.how().equals(BY_END) || message.equals("ok") || message.equals("exit 0") || (message.startsWith("exit ") && !c.failing().isEmpty());
            if (!c.complete() || !ended) {
                problems.add(file.name() + ": aborted (" + message + "), counted by " + c.how());
            } else if (c.pass() + c.failing().size() != file.total()) {
                problems.add(file.name() + ": ran " + (c.pass() + c.failing().size()) + " tests, counted by " + c.how() + ", where " + file.totalFrom() + " says " + file.total());
            }
        }
        List<String> unexpected = new ArrayList<>(failing);
        List<String> nowPassing = new ArrayList<>();
        for (String test : listed) {
            if (!unexpected.remove(test)) {
                nowPassing.add(test);
            }
        }
        if (!unexpected.isEmpty()) {
            problems.add("these tests fail, and tests/srfi/README.md's Exceptions table doesn't list them:\n    " + String.join("\n    ", unexpected));
        }
        if (!nowPassing.isEmpty()) {
            problems.add("these tests pass, but tests/srfi/README.md lists them as exceptions (expected failures): " +
                            "remove their rows from its Exceptions table\n    " + String.join("\n    ", nowPassing));
        }
        int expected = total - listed.size();
        if (pass != expected && problems.isEmpty()) {
            problems.add(pass + " tests pass, " + expected + " expected");
        }
        return new Result(pass, total, expected, problems, output);
    }

    /**
     * A file's tests, from its output: the (chibi test) shim's lines (tests/lib/chibi/test.sld),
     * SRFI 64's simple runner's summaries, summed (each runner an outermost group installs reports
     * its own), and failures, SRFI 78's check-report, Larceny's test library's summary (a failing
     * test named by its expression, as the report writes it), else its end: one test, named after the file,
     * which passes when the program ends normally or exits with 0.
     */
    static Count count(String name, String output, String message) {
        String[] lines = LINE_BREAK.split(output);
        int pass = 0;
        int depth = 0;
        boolean shim = false;
        List<String> failing = new ArrayList<>();
        for (String line : lines) {
            Matcher m = RESULT_LINE.matcher(line);
            if (!m.matches()) {
                continue;
            }
            shim = true;
            switch (m.group(1)) {
                case "BEGIN" -> depth++;
                case "END" -> depth--;
                case "PASS" -> pass++;
                case "FAIL", "ERROR" -> failing.add(m.group(2).split(" :: ", 2)[0]);
                default -> {
                }
            }
        }
        if (shim) {
            return new Count(pass, failing, depth == 0, "(chibi test)");
        }
        Map<String, Integer> srfi64 = new LinkedHashMap<>();
        for (String line : lines) {
            Matcher m = SRFI_64_SUMMARY.matcher(line);
            if (m.matches()) {
                srfi64.merge(m.group(1), Integer.valueOf(m.group(2)), Integer::sum);
            }
        }
        if (!srfi64.isEmpty()) {
            for (String line : lines) {
                Matcher m = SRFI_64_FAILURE.matcher(line);
                if (m.matches()) {
                    failing.add(m.group(1) == null ? name : m.group(1));
                }
            }
            int failed = srfi64.getOrDefault("unexpected failures", 0) + srfi64.getOrDefault("unexpected successes", 0);
            while (failing.size() < failed) {
                failing.add(name);
            }
            return new Count(srfi64.getOrDefault("expected passes", 0) + srfi64.getOrDefault("expected failures", 0), failing.subList(0, failed), true, "(srfi 64)");
        }
        Matcher m78 = SRFI_78_SUMMARY.matcher(output);
        Integer correct = null;
        int failed = 0;
        while (m78.find()) {
            correct = Integer.valueOf(m78.group(1));
            failed = Integer.parseInt(m78.group(2));
        }
        if (correct != null) {
            for (int i = 0; i < failed; i++) {
                failing.add(name);
            }
            return new Count(correct, failing, true, "(srfi 78)");
        }
        Integer larcenyPassed = null;
        int larcenyFailed = 0;
        for (int i = 0; i < lines.length; i++) {
            Matcher m = LARCENY_SUMMARY.matcher(lines[i]);
            if (m.matches()) {
                larcenyFailed = m.group(1) != null ? 0 : Integer.parseInt(m.group(2));
                larcenyPassed = m.group(1) != null ? Integer.parseInt(m.group(1)) : Integer.parseInt(m.group(3)) - larcenyFailed;
            } else if (lines[i].equals("Expression:") && i + 1 < lines.length) {
                failing.add(lines[i + 1].strip());
            }
        }
        if (larcenyPassed != null) {
            while (failing.size() < larcenyFailed) {
                failing.add(name);
            }
            return new Count(larcenyPassed, failing.subList(failing.size() - larcenyFailed, failing.size()), true, "(tests scheme test)");
        }
        boolean passed = message.equals("ok") || message.equals("exit 0");
        return new Count(passed ? 1 : 0, passed ? List.of() : List.of(name), true, BY_END);
    }

    /**
     * The files of a SRFI that run, in order: vendored.tsv's, then tests.tsv's, each with its number
     * of tests: tests.tsv's, else chibi's (vendored.tsv's chibi row), else one. A vendored file a
     * {@code parts} row names doesn't run whole: the part programs of ours the row names run it,
     * and their tests must add up to its own, where tests.tsv or chibi-scheme counts them (a
     * problem, added to {@code problems}, if not).
     */
    static List<TestFile> files(int number, Path vendored, Path ours, List<String> problems) throws IOException {
        Path tsv = ours.resolve("tests.tsv");
        Map<String, Integer> totals = new LinkedHashMap<>();
        Map<String, List<String>> parts = new LinkedHashMap<>();
        Map<String, Integer> mineTotals = new LinkedHashMap<>();
        List<TestFile> files = new ArrayList<>();
        List<String[]> mine = rows(tsv);
        for (String[] row : mine) {
            switch (row[0]) {
                case "tests" -> totals.put(row[1], Integer.valueOf(row[2]));
                case "file" -> mineTotals.put(row[1], Integer.valueOf(row[3]));
                case "parts" -> {
                    if (row.length < 3 || parts.put(row[1], List.of(row).subList(2, row.length)) != null) {
                        throw Launch.fail(tsv + ": a parts row names a vendored file once, and then its parts: " + String.join("\t", row));
                    }
                }
                default -> throw Launch.fail(tsv + ": unknown row " + String.join("\t", row));
            }
        }
        Map<String, Integer> chibi = new LinkedHashMap<>();
        List<String[]> theirs = rows(vendored.resolve("vendored.tsv"));
        for (String[] row : theirs) {
            if (row[0].equals("chibi") && row[3].matches("\\d+")) {
                chibi.put(row[1], Integer.valueOf(row[3]));
            }
        }
        List<String> vendoredFiles = new ArrayList<>();
        for (String[] row : theirs) {
            if (row[0].equals("file")) {
                vendoredFiles.add(row[1]);
            }
            if (row[0].equals("file") && DRIVERS.containsKey(row[4]) && !parts.containsKey(row[1])) {
                String from = totals.containsKey(row[1]) ? "tests/srfi-ours/" + number + "/tests.tsv"
                                : chibi.containsKey(row[1]) ? "chibi-scheme's count (vendored.tsv)" : "the default for a test counted by its end";
                int total = totals.containsKey(row[1]) ? totals.get(row[1]) : chibi.getOrDefault(row[1], 1);
                files.add(new TestFile(row[1], row[4], vendored.resolve(row[1]), total, from));
            }
        }
        for (Map.Entry<String, List<String>> e : parts.entrySet()) {
            String file = e.getKey();
            if (!vendoredFiles.contains(file)) {
                throw Launch.fail(tsv + ": parts of " + file + ", which tests/srfi/" + number + "/vendored.tsv doesn't name");
            }
            int sum = 0;
            for (String part : e.getValue()) {
                if (!mineTotals.containsKey(part)) {
                    throw Launch.fail(tsv + ": " + part + ", a part of " + file + ", has no file row");
                }
                sum += mineTotals.get(part);
            }
            Integer whole = totals.containsKey(file) ? totals.get(file) : chibi.get(file);
            if (whole != null && sum != whole) {
                problems.add("the parts of " + file + " give " + sum + " tests, where " + (totals.containsKey(file) ? "its tests row" : "chibi-scheme's count (vendored.tsv)") + " says " + whole);
            }
        }
        for (String[] row : mine) {
            if (row[0].equals("file")) {
                if (!DRIVERS.containsKey(row[2])) {
                    throw Launch.fail(ours.resolve("tests.tsv") + ": " + row[1] + " is a " + row[2] + ", which no driver runs (" + DRIVERS.keySet() + ")");
                }
                files.add(new TestFile(row[1], row[2], ours.resolve(row[1]), Integer.parseInt(row[3]), "tests/srfi-ours/" + number + "/tests.tsv"));
            }
        }
        return files;
    }

    private static List<String[]> rows(Path tsv) throws IOException {
        List<String[]> rows = new ArrayList<>();
        if (!Files.exists(tsv)) {
            return rows;
        }
        for (String line : Launch.read(tsv).split("\n")) {
            if (!line.isBlank() && !line.startsWith("#")) {
                rows.add(line.split("\t", -1));
            }
        }
        return rows;
    }

    /** The README's Exceptions table: | SRFI | `test` | upstream's result | the SRFI's text |. */
    static Map<Integer, List<String>> exceptions(Path readme) throws IOException {
        Map<Integer, List<String>> listed = new LinkedHashMap<>();
        boolean inTable = false;
        for (String line : Launch.read(readme).split("\n")) {
            if (line.startsWith("## ")) {
                inTable = line.strip().equals("## Exceptions");
            } else if (inTable && line.matches("^\\| \\d+ \\|.*")) {
                String[] cells = line.strip().replaceAll("^\\||\\|$", "").split(" \\| ");
                Integer number = Integer.valueOf(cells[0].strip());
                listed.putIfAbsent(number, new ArrayList<>());
                listed.get(number).add(cells[1].strip().replaceAll("^`|`$", "").replace("\\|", "|"));
            }
        }
        return listed;
    }
}
