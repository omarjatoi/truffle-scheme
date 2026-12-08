package scheme.test.upstream;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.graalvm.polyglot.Context;
import org.junit.Assume;
import org.junit.Test;

import com.oracle.truffle.api.CallTarget;
import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.CompilerDirectives.CompilationFinal;
import com.oracle.truffle.api.TruffleLanguage;
import com.oracle.truffle.api.TruffleLanguage.LanguageReference;
import com.oracle.truffle.api.frame.VirtualFrame;
import com.oracle.truffle.api.nodes.DirectCallNode;
import com.oracle.truffle.api.nodes.RootNode;

/**
 * Truffle 25.6 bug: a call target compiled before any of its calls has returned in the interpreter
 * never checks its return-type profile, and the profile can still be set afterwards, by a call
 * that returns in the interpreter (docs/upstream.md, "A return-type profile set after its
 * callee's compilation"). {@code OptimizedCallTarget.profileReturnValue} doesn't profile in
 * compiled code while the profile is uninitialized ("we only profile return values in the
 * interpreter as we don't want to deoptimize for immediate compiles"), and the profile is a
 * compilation-final field, so that code never profiles; a call that was already running in the
 * interpreter then initializes it to its value's class, without invalidating that code. A caller
 * compiled afterwards casts what the callee returns to that class ({@code injectReturnValueProfile},
 * an exact, non-null unsafe cast), and the compiled callee returns another: compiled code then
 * treats a value as an instance of a class it isn't. The fuzzer's compile mode found it
 * (tests/fuzz/README.md, M14-12): guard's {@code %call-with-prompt}, whose prompt ran in the
 * interpreter while it was compiled, returned a continuation's capture there, and a later guard's
 * empty list was taken for a capture. Our workaround: design.md "Calls and tail calls", "A return-type profile
 * set after its callee's compilation".
 *
 * <p>The callee returns a {@link B}, except on its first call, which leaves compiled code, calls
 * the callee again (which compiles it, its profile still uninitialized) and returns an {@link A}
 * in the interpreter. The caller, compiled after that, calls the callee and tells whether what it
 * returned is an {@code A}. Inverted, like every test in this package: it passes while the bug is
 * there. When a Truffle upgrade fixes the bug, it fails; then remove this test and its entry in
 * docs/upstream.md, and the workaround may go.
 */
public class UpstreamUncheckedReturnProfileTest {

    private static final LanguageReference<UpstreamLanguage> LANGUAGE = LanguageReference.create(UpstreamLanguage.class);

    /** What the callee's first call returns. */
    static final class A {
    }

    /** What the callee's other calls return. */
    static final class B {
    }

    /** {@link A} on its first call, after calling itself; {@link B} on the others. */
    static final class CalleeRoot extends RootNode {
        @CompilationFinal private boolean called;
        @Child private DirectCallNode self;

        CalleeRoot(TruffleLanguage<?> language) {
            super(language);
        }

        @Override
        public Object execute(VirtualFrame frame) {
            if (!called) {
                // Compiled at its first call (CompileImmediately): leave compiled code, which
                // invalidates it, and go on in the interpreter.
                CompilerDirectives.transferToInterpreterAndInvalidate();
                called = true;
                self = insert(DirectCallNode.create(getCallTarget()));
                // Compiles the callee again: no call has returned, so its return-type profile is
                // uninitialized, and its code doesn't profile. That call returns a B, unprofiled.
                self.call();
                // Returns in the interpreter: initializes the profile to A.
                return new A();
            }
            return new B();
        }

        @Override
        public String toString() {
            return "callee";
        }
    }

    /** Calls the callee: whether its value is an {@link A}, and the value. */
    static final class CallerRoot extends RootNode {
        @Child private DirectCallNode call;

        CallerRoot(TruffleLanguage<?> language, CallTarget callee) {
            super(language);
            this.call = DirectCallNode.create(callee);
        }

        @Override
        public Object execute(VirtualFrame frame) {
            Object value = call.call();
            return new Object[]{value instanceof A, value};
        }

        @Override
        public String toString() {
            return "caller";
        }
    }

    /** The caller's result, compiling every call target at its first call, with {@code returnTypeSpeculation}. */
    private static Object[] run(boolean returnTypeSpeculation) {
        Context.Builder builder = Context.newBuilder(UpstreamLanguage.ID).allowExperimentalOptions(true);
        builder.option("engine.Compilation", "true").option("engine.CompileImmediately", "true").option("engine.BackgroundCompilation", "false");
        builder.option("engine.OSR", "false").option("engine.CompilationFailureAction", "Throw");
        // The callee isn't inlined into the caller: the profile is used at a call.
        builder.option("compiler.Inlining", "false");
        builder.option("engine.ReturnTypeSpeculation", Boolean.toString(returnTypeSpeculation));
        Context context;
        try {
            context = builder.build();
        } catch (IllegalArgumentException e) {
            Assume.assumeNoException("no optimizing Truffle runtime", e);
            throw e;
        }
        try (context) {
            context.initialize(UpstreamLanguage.ID);
            context.enter();
            try {
                TruffleLanguage<?> language = LANGUAGE.get(null);
                CallTarget callee = new CalleeRoot(language).getCallTarget();
                assertTrue(callee.call() instanceof A);
                return (Object[]) new CallerRoot(language, callee).getCallTarget().call();
            } finally {
                context.leave();
            }
        }
    }

    @Test
    public void aCompiledCallerTakesTheCalleesValueForTheClassItsProfileWasSetToAfterItsCompilation() {
        Object[] result = run(true);
        assertEquals(B.class, result[1].getClass());
        // Expected: false, as the value is a B. Actual: the compiled caller's instanceof A is
        // folded to true by the cast to the profile's class.
        assertTrue((Boolean) result[0]);
    }

    @Test
    public void withoutReturnTypeSpeculationItDoesNot() {
        Object[] result = run(false);
        assertEquals(B.class, result[1].getClass());
        assertFalse((Boolean) result[0]);
    }
}
