package scheme.test.upstream;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;

import org.graalvm.polyglot.Context;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import com.oracle.truffle.api.CallTarget;
import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.Truffle;
import com.oracle.truffle.api.TruffleLanguage;
import com.oracle.truffle.api.TruffleLanguage.LanguageReference;
import com.oracle.truffle.api.frame.VirtualFrame;
import com.oracle.truffle.api.nodes.DirectCallNode;
import com.oracle.truffle.api.nodes.LoopNode;
import com.oracle.truffle.api.nodes.Node;
import com.oracle.truffle.api.nodes.RepeatingNode;
import com.oracle.truffle.api.nodes.RootNode;

/**
 * Truffle 25.6 bug: with {@code engine.BackgroundCompilation=false}, the on-stack replacement of a
 * {@link LoopNode} deadlocks when the OSR compilation splits a call in the loop's body
 * (docs/upstream.md, "On-stack replacement that splits a call, with synchronous compilation").
 * {@code OptimizedOSRLoopNode.compileLoop} compiles the loop inside {@code Node.atomic}, holding
 * the root's lock, and waits for the compilation; the compiler thread, preparing it
 * ({@code TruffleSplittingStrategy.splitForCompilation}), installs the split's call target with
 * {@code OptimizedDirectCallNode.installClonedCallTarget}, which takes the same lock. The
 * fuzzer's compile mode found it (tests/fuzz/README.md, M14-12): a program hangs when a
 * trampoline's loop (scheme.runtime.Trampoline), running in the interpreter, reaches the OSR
 * threshold while a procedure it calls needs splitting. Our workaround: the compile modes run
 * without on-stack replacement ({@code engine.OSR=false}: bazel/junit.bzl, tests/driver's
 * {@code Launch.COMPILE_VM_ARGS}, tests/harness/harness.py's {@code COMPILE_VM_ARGS}).
 *
 * <p>Each case runs {@link #main} in a child JVM on this one's module path, with none of this
 * JVM's engine options. Inverted, like every test in this package: it passes while the bug is
 * there. When a Truffle upgrade fixes the bug, it fails; then remove this test and its entry in
 * docs/upstream.md.
 */
public class UpstreamOsrSplitDeadlockTest {

    /** How long the deadlocked child gets: the control cases finish in about a second. */
    private static final long TIMEOUT_SECONDS = 20;
    private static final String DUMP_END = "--- end of thread dump ---";
    private static final LanguageReference<UpstreamLanguage> LANGUAGE = LanguageReference.create(UpstreamLanguage.class);

    @Rule public TemporaryFolder folder = new TemporaryFolder();

    private record Child(Process process, Path outFile, Path errFile) {
        String out() throws IOException {
            return Files.readString(outFile, StandardCharsets.UTF_8);
        }

        String err() throws IOException {
            return Files.readString(errFile, StandardCharsets.UTF_8);
        }
    }

    /** {@link #main} in a child JVM, with {@code args}: its engine options. */
    private Child start(String... args) throws IOException {
        String java = ProcessHandle.current().info().command().orElseThrow();
        String modulePath = System.getProperty("jdk.module.path");
        assertNotNull("the tests run on the module path", modulePath);
        List<String> command = new ArrayList<>(List.of(java, "--module-path", modulePath, "--add-modules", "ALL-MODULE-PATH", "--enable-native-access=org.graalvm.truffle",
                        "--sun-misc-unsafe-memory-access=allow", "-m", "scheme.test/" + UpstreamOsrSplitDeadlockTest.class.getName()));
        command.addAll(List.of(args));
        Path out = folder.newFile().toPath();
        Path err = folder.newFile().toPath();
        Process process = new ProcessBuilder(command).redirectOutput(out.toFile()).redirectError(err.toFile()).start();
        return new Child(process, out, err);
    }

    private void finishes(String... options) throws IOException, InterruptedException {
        Child child = start(options);
        child.process().getOutputStream().close();
        if (!child.process().waitFor(TIMEOUT_SECONDS, TimeUnit.SECONDS)) {
            child.process().destroyForcibly().waitFor();
            throw new AssertionError("the control case timed out: " + child.out() + child.err());
        }
        assertEquals(child.err(), 0, child.process().exitValue());
        assertEquals(child.err(), "42\n", child.out());
    }

    /** The control case: background compilation. */
    @Test
    public void withBackgroundCompilationTheLoopFinishes() throws IOException, InterruptedException {
        finishes("engine.BackgroundCompilation=true");
    }

    /** The other control case: synchronous compilation, without splitting. */
    @Test
    public void withoutSplittingTheLoopFinishes() throws IOException, InterruptedException {
        finishes("engine.BackgroundCompilation=false", "engine.Splitting=false");
    }

    /**
     * Synchronous compilation and splitting: the child never finishes the loop. Its thread dump
     * shows the main thread compiling the loop by OSR, waiting for the compilation, and the
     * compiler thread splitting the loop's call, waiting for the lock the main thread holds.
     */
    @Test
    public void osrThatSplitsACallDeadlocksWithSynchronousCompilation() throws IOException, InterruptedException {
        Child child = start("engine.BackgroundCompilation=false");
        String dump;
        try {
            // Expected: like the control cases, 42 and exit status 0.
            assertFalse("the child finished: " + child.out() + child.err(), child.process().waitFor(TIMEOUT_SECONDS, TimeUnit.SECONDS));
            try (OutputStream in = child.process().getOutputStream()) {
                in.write("dump\n".getBytes(StandardCharsets.UTF_8));
            }
            long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(TIMEOUT_SECONDS);
            while (!child.out().contains(DUMP_END)) {
                assertTrue("no thread dump: " + child.out() + child.err(), System.nanoTime() < deadline);
                Thread.sleep(50);
            }
            dump = child.out();
        } finally {
            child.process().destroyForcibly().waitFor();
        }
        Map<String, String> threads = threads(dump);
        String main = threads.get("main");
        assertNotNull(dump, main);
        // The main thread: compiling the loop by OSR inside Node.atomic, which holds the loop
        // root's lock, and waiting for the compilation.
        assertTrue(main, main.contains("at com.oracle.truffle.runtime.OptimizedOSRLoopNode.compileLoop"));
        assertTrue(main, main.contains("at com.oracle.truffle.api.nodes.Node.atomic"));
        assertTrue(main, main.contains("at com.oracle.truffle.runtime.OptimizedTruffleRuntime.finishCompilation"));
        // The compiler thread: preparing that compilation, splitting the loop body's call, and
        // waiting for the same lock to install the split.
        String compiler = threads.entrySet().stream().filter(e -> e.getKey().startsWith("TruffleCompilerThread")).map(Map.Entry::getValue).findFirst().orElse(null);
        assertNotNull(dump, compiler);
        assertTrue(compiler, compiler.contains("at com.oracle.truffle.api.nodes.Node.atomic"));
        assertTrue(compiler, compiler.contains("at com.oracle.truffle.runtime.OptimizedDirectCallNode.installClonedCallTarget"));
        assertTrue(compiler, compiler.contains("at com.oracle.truffle.runtime.TruffleSplittingStrategy.splitForCompilation"));
    }

    /** {@link #dumpThreads}'s output, by thread name. */
    private static Map<String, String> threads(String dump) {
        Map<String, String> threads = new HashMap<>();
        for (String thread : dump.substring(0, dump.indexOf(DUMP_END)).split("\n\n")) {
            if (thread.startsWith("\"")) {
                threads.put(thread.substring(1, thread.indexOf('"', 1)), thread);
            }
        }
        return threads;
    }

    /** Every thread's name, state and whole stack, on stdout. */
    private static void dumpThreads() {
        StringBuilder dump = new StringBuilder();
        for (Map.Entry<Thread, StackTraceElement[]> entry : Thread.getAllStackTraces().entrySet()) {
            dump.append('"').append(entry.getKey().getName()).append("\" ").append(entry.getKey().getState()).append('\n');
            for (StackTraceElement frame : entry.getValue()) {
                dump.append("\tat ").append(frame.getClassName()).append('.').append(frame.getMethodName()).append('(').append(frame.getFileName()).append(':').append(frame.getLineNumber()).append(
                                ")\n");
            }
            dump.append('\n');
        }
        System.out.print(dump.append(DUMP_END).append('\n'));
        System.out.flush();
    }

    /**
     * Reports a polymorphic specialization on its first few calls, as a node does that rewrites
     * itself to a polymorphic state: then its call target needs splitting, once two call sites
     * know it.
     */
    static final class Polymorphic extends Node {
        private int reports;

        void execute() {
            if (CompilerDirectives.inInterpreter() && reports < 3) {
                reports++;
                reportPolymorphicSpecialize();
            }
        }
    }

    /** The callee, which may be split. */
    static final class CalleeRoot extends RootNode {
        @Child private Polymorphic polymorphic = new Polymorphic();

        CalleeRoot(TruffleLanguage<?> language) {
            super(language);
        }

        @Override
        public Object execute(VirtualFrame frame) {
            polymorphic.execute();
            return 1;
        }

        @Override
        public boolean isCloningAllowed() {
            return true;
        }

        @Override
        public String toString() {
            return "callee";
        }
    }

    /** A root that calls the callee once: its second call site. */
    static final class CallerRoot extends RootNode {
        @Child private DirectCallNode call;

        CallerRoot(TruffleLanguage<?> language, CallTarget callee) {
            super(language);
            this.call = DirectCallNode.create(callee);
        }

        @Override
        public Object execute(VirtualFrame frame) {
            return call.call();
        }

        @Override
        public String toString() {
            return "caller";
        }
    }

    /** The loop's body: calls the callee, {@code remaining} times. */
    static final class Body extends Node implements RepeatingNode {
        @Child private DirectCallNode call;
        int remaining;

        Body(CallTarget callee) {
            this.call = DirectCallNode.create(callee);
        }

        @Override
        public boolean executeRepeating(VirtualFrame frame) {
            call.call();
            return --remaining > 0;
        }
    }

    /** A root whose loop calls the callee {@code n} times (its argument), then returns 42. */
    static final class LoopRoot extends RootNode {
        private final Body body;
        @Child private LoopNode loop;

        LoopRoot(TruffleLanguage<?> language, CallTarget callee) {
            super(language);
            this.body = new Body(callee);
            this.loop = Truffle.getRuntime().createLoopNode(body);
        }

        @Override
        public Object execute(VirtualFrame frame) {
            body.remaining = (Integer) frame.getArguments()[0];
            loop.execute(frame);
            return 42;
        }

        @Override
        public String toString() {
            return "loop";
        }
    }

    /**
     * The child: dumps its threads when a line arrives on stdin; with the engine options in
     * {@code args} ({@code name=value}), calls the callee from a second call site, so that it
     * needs splitting, then runs the loop past the OSR threshold, and prints 42.
     */
    public static void main(String[] args) {
        Thread dumper = new Thread(() -> {
            try {
                if (new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8)).readLine() != null) {
                    dumpThreads();
                }
            } catch (IOException e) {
                throw new AssertionError(e);
            }
        }, "dumper");
        dumper.setDaemon(true);
        dumper.start();
        Context.Builder builder = Context.newBuilder(UpstreamLanguage.ID).allowExperimentalOptions(true).option("engine.OSRCompilationThreshold", "100");
        for (String arg : args) {
            int eq = arg.indexOf('=');
            builder.option(arg.substring(0, eq), arg.substring(eq + 1));
        }
        try (Context context = builder.build()) {
            context.initialize(UpstreamLanguage.ID);
            context.enter();
            try {
                TruffleLanguage<?> language = LANGUAGE.get(null);
                CallTarget callee = new CalleeRoot(language).getCallTarget();
                CallTarget caller = new CallerRoot(language, callee).getCallTarget();
                CallTarget loop = new LoopRoot(language, callee).getCallTarget();
                caller.call();
                caller.call();
                caller.call();
                System.out.println(loop.call(10_000));
            } finally {
                context.leave();
            }
        }
    }
}
