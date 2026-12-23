package scheme.runtime;

import java.util.List;

import com.oracle.truffle.api.TruffleStackTraceElement;
import com.oracle.truffle.api.frame.Frame;
import com.oracle.truffle.api.frame.VirtualFrame;
import com.oracle.truffle.api.nodes.Node;
import com.oracle.truffle.api.nodes.RootNode;

import scheme.runtime.value.SConstant;

/**
 * A Scheme procedure called through interop ({@code InteropLibrary.execute}: an embedder, another
 * language, a tool), design.md D10. The arguments are {@code [procedure, arg...]}, already Scheme
 * values ({@link InteropValues#toScheme}).
 *
 * <p>The call runs under a root prompt of its own, as a program or a REPL input does (D6), so it
 * never hands a {@code TailCall} or a {@code Capture} to its caller, and:
 *
 * <ul>
 * <li>{@code call/cc} inside the call captures up to this prompt, and its continuation can be
 * re-entered any number of times, during the call or in a later one: invoked later (from Java or
 * from Scheme), it runs the rest of the call that captured it, and the later call returns what that
 * rest returns, as a continuation captured in one REPL input does in another;</li>
 * <li>an error the call doesn't handle leaves it as a {@link SchemeError} (a guest exception to the
 * embedder, whose guest object is the raised object) once the after-thunks it skips have run
 * ({@link PromptDriver#leave}, D8), and {@code exit} as an exit (D13);</li>
 * <li>however the call ends, the dynamic environment is the caller's again afterwards.</li>
 * </ul>
 *
 * Hand-written, like {@link PromptRootNode}: it is a driver loop, not Scheme code. It is not a
 * builtin (rule 1). Scheme frames sit below it only when foreign code that Scheme called calls back
 * (a callback, design.md D20): its prompt delimits every capture inside, a continuation can't cross
 * the foreign frames ({@link Continuation#checkInvocable}), and it starts with no exception
 * handlers, so an error leaves it for the foreign call's site.
 */
final class InteropCallRootNode extends RootNode {

    @Child private PromptDriver driver;

    InteropCallRootNode(SchemeLanguage language) {
        super(language, PromptDriver.frameDescriptor());
        this.driver = new PromptDriver(language);
    }

    @Override
    public Object execute(VirtualFrame frame) {
        Object[] arguments = frame.getArguments();
        SchemeContext context = SchemeContext.get(this);
        DynEnv caller = context.getDynamicEnv();
        if (context.foreignDepth > 0 && caller.handlers != SConstant.EMPTY_LIST) {
            // A callback from foreign code (design.md D20): in the foreign call's dynamic
            // environment, but with no handlers, so that a raise it doesn't handle leaves it, through
            // the foreign frames, and is raised again at the foreign call's site.
            context.setDynamicEnv(new DynEnv(caller.winders, caller.parameterization, SConstant.EMPTY_LIST));
        }
        StackBudget.enterRoot(context);
        try {
            DynEnv promptEnv = context.getDynamicEnv();
            Object first = driver.callWithProcedure(frame, arguments[0], arguments);
            return driver.run(frame, Capture.ROOT_TAG, first, null, promptEnv, context);
        } catch (SchemeError e) {
            return driver.leave(frame, e, caller, context);
        } finally {
            context.setDynamicEnv(caller);
            // Back to the caller: the output so far is written (design.md D10, "Standard output").
            context.flushOutput();
        }
    }

    /** The frames pending in this prompt, on the heap (plan.md M6-04): tools show them after it. */
    @Override
    protected List<TruffleStackTraceElement> findAsynchronousFrames(Frame frame) {
        return PromptDriver.pendingFrames(frame);
    }

    /**
     * No instrumentable node: so a debugger lists this frame (it skips a frame whose call node isn't
     * in instrumented code), and finds the frames pending in it (plan.md M6-04).
     */
    @Override
    protected Node findInstrumentableCallNode(Node callNode, Frame frame, int bytecodeIndex) {
        return null;
    }

    @Override
    public String getName() {
        return "<interop-call>";
    }

    @Override
    public String toString() {
        return "<interop-call>";
    }
}
