package scheme.driver;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;

/**
 * What the test drivers share: their options, and running a JVM of the language (the launcher, or
 * the conformance runner) as a child process of the same JDK, as tests/harness/harness.py's
 * Runtime does.
 */
final class Launch {

    /** Truffle on JDK 25 uses restricted native access and sun.misc.Unsafe; so does JLine. */
    static final List<String> TRUFFLE_VM_ARGS = List.of(
                    "--enable-native-access=org.graalvm.truffle,org.graalvm.shadowed.jline",
                    "--sun-misc-unsafe-memory-access=allow");
    /**
     * Compile immediately; compilation failures are errors. No on-stack replacement: with
     * synchronous compilation, Truffle 25.6's OSR deadlocks when it splits a call in the loop
     * (docs/upstream.md, UpstreamOsrSplitDeadlockTest). No return-type speculation: a target
     * compiled before any call of it returned in the interpreter never checks its profile, which
     * such a call can still set (docs/upstream.md, UpstreamUncheckedReturnProfileTest). A deopt
     * may repeat once: a recursion that deopts at a level it inlined is compiled again,
     * synchronously, into the same graph before its interpreter reaches the profile (docs/upstream.md,
     * UpstreamRecursiveDeoptCycleTest). No argument type speculation: a type only compiled code
     * passes, at a call in a level it inlined, is never profiled, and every compilation takes the
     * same trap (docs/upstream.md, UpstreamUnprofiledArgumentTest).
     */
    static final List<String> COMPILE_VM_ARGS = List.of(
                    "-Dpolyglot.engine.AllowExperimentalOptions=true",
                    "-Dpolyglot.engine.CompileImmediately=true",
                    "-Dpolyglot.engine.BackgroundCompilation=false",
                    "-Dpolyglot.engine.CompilationFailureAction=Throw",
                    "-Dpolyglot.engine.OSR=false",
                    "-Dpolyglot.engine.ReturnTypeSpeculation=false",
                    "-Dpolyglot.compiler.DeoptCycleDetectionAllowedRepeats=1",
                    "-Dpolyglot.engine.ArgumentTypeSpeculation=false");
    /**
     * The compile and torture modes' assertions: Java's, and Truffle's expensive ones, which since
     * GraalVM 25.6 only {@code truffle.DetailedAssertions} turns on (GR-80770): among them, that a
     * context reference is read with a node of its own language, and that a Bytecode DSL root's
     * bytecode is valid each time it is built. Measured on the executors, they cost the conformance
     * and diff tests no time beyond the runs' noise, and the space programs run in every mode a few
     * seconds each (plan.md M13-13).
     */
    static final List<String> ASSERTION_VM_ARGS = List.of("-ea", "-Dtruffle.DetailedAssertions=true");
    /** Interpreter only. */
    static final List<String> INTERPRETER_VM_ARGS = List.of(
                    "-Dpolyglot.engine.AllowExperimentalOptions=true",
                    "-Dpolyglot.engine.Compilation=false");
    /** Torture: the constant option scheme.Torture (design.md D17, "Constant options"). */
    static final String TORTURE_VM_ARG = "-Dpolyglot.scheme.Torture=shared";
    /** Torture whose captures stay owned, so their frames are resumed in place (design.md "Owned segments"). */
    static final String TORTURE_OWNED_VM_ARG = "-Dpolyglot.scheme.Torture=owned";
    static final String LAUNCHER_MAIN = "scheme.launcher/scheme.launcher.SchemeMain";

    final String modulePath;
    final List<String> rest = new ArrayList<>();
    final Map<String, String> options = new java.util.HashMap<>();
    /** The `--env=NAME=VALUE` options, repeated: a child's whole environment, where a driver uses it. */
    final Map<String, String> programEnv = new java.util.TreeMap<>();

    /** Reads `--name=value` options (paths are runfiles paths), `--env=NAME=VALUE` and the other arguments. */
    Launch(String[] args) {
        for (String arg : args) {
            int eq = arg.indexOf('=');
            if (arg.startsWith("--env=")) {
                String binding = arg.substring("--env=".length());
                int bindingEq = binding.indexOf('=');
                if (bindingEq <= 0) {
                    throw fail("expected --env=NAME=VALUE: " + arg);
                }
                programEnv.put(binding.substring(0, bindingEq), binding.substring(bindingEq + 1));
            } else if (arg.startsWith("--") && eq > 0) {
                options.put(arg.substring(2, eq), arg.substring(eq + 1));
            } else {
                rest.add(arg);
            }
        }
        this.modulePath = classPath("module-path");
    }

    /** A `:`-separated list of runfiles paths, as absolute paths. */
    String classPath(String name) {
        List<String> jars = new ArrayList<>();
        for (String jar : options.getOrDefault(name, "").split(":")) {
            if (!jar.isEmpty()) {
                jars.add(runfile(jar).toString());
            }
        }
        return String.join(":", jars);
    }

    String option(String name) {
        String value = options.get(name);
        if (value == null) {
            throw fail("missing option --" + name);
        }
        return value;
    }

    /** A runfiles path, as `$(rlocationpath ...)` gives it. */
    static Path runfile(String path) {
        return Path.of(System.getenv("TEST_SRCDIR"), path);
    }

    static String read(Path path) throws IOException {
        return Files.readString(path, StandardCharsets.UTF_8);
    }

    /**
     * The JVM options of a mode: interpreted unless compiled, and under {@code torture}: null (none),
     * "torture" (every capture shared) or "torture_owned" (captures owned, resumed in place). The
     * compile and torture modes run with {@link #ASSERTION_VM_ARGS}.
     */
    static List<String> vmArgs(boolean compile, String torture) {
        List<String> args = new ArrayList<>(compile ? COMPILE_VM_ARGS : INTERPRETER_VM_ARGS);
        if (compile || torture != null) {
            args.addAll(ASSERTION_VM_ARGS);
        }
        if (torture != null) {
            args.add(switch (torture) {
                case "torture" -> TORTURE_VM_ARG;
                case "torture_owned" -> TORTURE_OWNED_VM_ARG;
                default -> throw fail("unknown torture mode " + torture);
            });
        }
        return args;
    }

    /** A child JVM's exit status, stdout and stderr. */
    record Result(int status, String out, String err) {
    }

    /** Runs a tool's main class in a child JVM of this JDK on a class path; its output is this test's. */
    static int runTool(List<String> jvmArgs, String classPath, String main, List<String> args) throws IOException, InterruptedException {
        List<String> command = new ArrayList<>();
        command.add(Path.of(System.getProperty("java.home"), "bin", "java").toString());
        command.add("-Djava.io.tmpdir=" + System.getenv("TEST_TMPDIR"));
        command.addAll(jvmArgs);
        command.addAll(List.of("-cp", classPath, main));
        command.addAll(args);
        log(String.join(" ", command));
        return new ProcessBuilder(command).inheritIO().start().waitFor();
    }

    /**
     * Runs `main` (module/class) in a child JVM of this JDK with the module path: in `env` and no
     * other variable, or in this test's environment when `env` is null.
     */
    Result run(List<String> jvmArgs, String main, List<String> args, Path dir, Map<String, String> env, long timeoutSeconds)
                    throws IOException, InterruptedException {
        return run(jvmArgs, main, args, dir, env, timeoutSeconds, null);
    }

    /**
     * {@link #run}, giving each line of the child's stdout, as it comes and without its line break,
     * to {@code onLine} (when not null).
     */
    Result run(List<String> jvmArgs, String main, List<String> args, Path dir, Map<String, String> env, long timeoutSeconds, Consumer<String> onLine)
                    throws IOException, InterruptedException {
        List<String> command = new ArrayList<>();
        command.add(Path.of(System.getProperty("java.home"), "bin", "java").toString());
        command.add("-Djava.io.tmpdir=" + System.getenv("TEST_TMPDIR"));
        command.addAll(jvmArgs);
        command.addAll(List.of("-p", modulePath, "--add-modules", "ALL-MODULE-PATH"));
        command.addAll(TRUFFLE_VM_ARGS);
        command.addAll(List.of("-m", main));
        command.addAll(args);
        ProcessBuilder builder = new ProcessBuilder(command).redirectInput(ProcessBuilder.Redirect.from(new java.io.File("/dev/null")));
        if (dir != null) {
            builder.directory(dir.toFile());
        }
        if (env != null) {
            builder.environment().clear();
            builder.environment().putAll(env);
        }
        Process process = builder.start();
        CompletableFuture<String> out = onLine == null ? drain(process.getInputStream()) : drainLines(process.getInputStream(), onLine);
        CompletableFuture<String> err = drain(process.getErrorStream());
        if (!process.waitFor(timeoutSeconds, TimeUnit.SECONDS)) {
            process.destroyForcibly();
            throw fail("timed out after " + timeoutSeconds + " s: " + String.join(" ", command));
        }
        return new Result(process.exitValue(), out.join(), err.join());
    }

    private static CompletableFuture<String> drain(InputStream in) {
        return CompletableFuture.supplyAsync(() -> {
            try (in) {
                return new String(in.readAllBytes(), StandardCharsets.UTF_8);
            } catch (IOException e) {
                return "(" + e + ")";
            }
        });
    }

    private static CompletableFuture<String> drainLines(InputStream in, Consumer<String> onLine) {
        return CompletableFuture.supplyAsync(() -> {
            StringBuilder all = new StringBuilder();
            StringBuilder line = new StringBuilder();
            try (java.io.Reader reader = new java.io.InputStreamReader(in, StandardCharsets.UTF_8)) {
                char[] buffer = new char[8192];
                for (int n = reader.read(buffer); n >= 0; n = reader.read(buffer)) {
                    all.append(buffer, 0, n);
                    for (int i = 0; i < n; i++) {
                        if (buffer[i] == '\n') {
                            onLine.accept(line.toString());
                            line.setLength(0);
                        } else {
                            line.append(buffer[i]);
                        }
                    }
                }
                return all.toString();
            } catch (IOException e) {
                return all + "(" + e + ")";
            }
        });
    }

    /** The last lines of a text, indented. */
    static String tail(String text, int lines) {
        String[] all = text.strip().split("\n");
        StringBuilder b = new StringBuilder();
        for (int i = Math.max(0, all.length - lines); i < all.length; i++) {
            b.append("    ").append(all[i]).append('\n');
        }
        return b.toString();
    }

    /** Where two texts first differ, line by line. */
    static String firstDifference(String expected, String actual, String expectedName, String actualName) {
        String[] e = expected.split("\n", -1);
        String[] a = actual.split("\n", -1);
        for (int i = 0; i < Math.max(e.length, a.length); i++) {
            String el = i < e.length ? e[i] : "(end)";
            String al = i < a.length ? a[i] : "(end)";
            if (!el.equals(al)) {
                return "  line " + (i + 1) + ":\n    " + expectedName + ": " + el + "\n    " + actualName + ": " + al;
            }
        }
        return "  (the same lines)";
    }

    static RuntimeException fail(String message) {
        System.err.println(message);
        System.exit(1);
        return new IllegalStateException(message);
    }

    static void log(String message) {
        System.out.println(message);
    }
}
