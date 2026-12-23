package scheme.runtime;

import java.util.Arrays;
import java.util.Set;

import com.oracle.truffle.api.Assumption;
import com.oracle.truffle.api.CompilerAsserts;
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.HostCompilerDirectives.InliningCutoff;
import com.oracle.truffle.api.RootCallTarget;
import com.oracle.truffle.api.bytecode.BytecodeNode;
import com.oracle.truffle.api.bytecode.BytecodeRootNode;
import com.oracle.truffle.api.bytecode.ConstantOperand;
import com.oracle.truffle.api.bytecode.ContinuationRootNode;
import com.oracle.truffle.api.bytecode.GenerateBytecode;
import com.oracle.truffle.api.bytecode.LocalAccessor;
import com.oracle.truffle.api.bytecode.LocalRangeAccessor;
import com.oracle.truffle.api.bytecode.Operation;
import com.oracle.truffle.api.bytecode.OperationProxy;
import com.oracle.truffle.api.bytecode.ShortCircuitOperation.Operator;
import com.oracle.truffle.api.bytecode.ShortCircuitOperation;
import com.oracle.truffle.api.bytecode.StoreBytecodeIndex;
import com.oracle.truffle.api.bytecode.TagTreeNode;
import com.oracle.truffle.api.bytecode.Variadic;
import com.oracle.truffle.api.bytecode.Yield;
import com.oracle.truffle.api.dsl.Bind;
import com.oracle.truffle.api.dsl.Cached.Shared;
import com.oracle.truffle.api.dsl.Cached;
import com.oracle.truffle.api.dsl.Fallback;
import com.oracle.truffle.api.dsl.ReportPolymorphism;
import com.oracle.truffle.api.dsl.Specialization;
import com.oracle.truffle.api.frame.Frame;
import com.oracle.truffle.api.frame.FrameDescriptor;
import com.oracle.truffle.api.frame.FrameSlotKind;
import com.oracle.truffle.api.frame.MaterializedFrame;
import com.oracle.truffle.api.frame.VirtualFrame;
import com.oracle.truffle.api.nodes.ControlFlowException;
import com.oracle.truffle.api.nodes.DirectCallNode;
import com.oracle.truffle.api.nodes.ExplodeLoop;
import com.oracle.truffle.api.nodes.IndirectCallNode;
import com.oracle.truffle.api.nodes.Node;
import com.oracle.truffle.api.nodes.RootNode;
import com.oracle.truffle.api.profiles.InlinedBranchProfile;
import com.oracle.truffle.api.source.SourceSection;

import scheme.runtime.value.SClosure;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SPair;

/**
 * The Bytecode DSL root of every Scheme procedure and program (design.md "Calls and tail calls").
 * Frame argument 0 is the procedure itself; the arguments follow.
 *
 * <p>The compiler (scheme.compiler) emits these operations. Every non-tail call site comes from its
 * CallSiteEmitter (AGENTS.md rule 2): {@code CallSite(Call(...), Resumed(SuspendFrame()))}, the
 * call's value or, for a capture, the value the suspended frame is resumed with.
 *
 * <p>A call of one of the hottest primitives is an operation of its own instead ({@link Intrinsics},
 * plan.md M7-03), and boxing elimination keeps fixnums, flonums and booleans unboxed between
 * operations and in locals.
 *
 * <p>In a native image, each instruction's handler is a compilation of its own, and handlers
 * tail-call the next one ({@code enableTailCallHandlers}, design.md D17 "The native interpreter"):
 * the native launcher's interpreter takes 0.62 times as long. The JVM's host compiler doesn't
 * support it, and runs the usual interpreter.
 *
 * <p>Every root is tagged as a root by the Bytecode DSL, but its body by the compiler, after the
 * arguments are bound ({@code enableRootBodyTagging = false}, design.md D13 "Tools").
 */
@GenerateBytecode(languageClass = SchemeLanguage.class, storeBytecodeIndexInFrame = true, enableTagInstrumentation = true, enableRootBodyTagging = false, enableSerialization = true, //
                unwindExceptions = AbandonedFrames.class, //
                enableTailCallHandlers = true, //
                boxingEliminationTypes = {long.class, double.class, boolean.class}, tagTreeNodeLibrary = SchemeTagTreeNodeExports.class)
@OperationProxy(value = Intrinsics.Car.class, name = "Car")
@OperationProxy(value = Intrinsics.Cdr.class, name = "Cdr")
@OperationProxy(value = Intrinsics.Cons.class, name = "Cons")
@OperationProxy(value = Intrinsics.IsNull.class, name = "IsNull")
@OperationProxy(value = Intrinsics.IsPair.class, name = "IsPair")
@OperationProxy(value = Intrinsics.Eq.class, name = "Eq")
@OperationProxy(value = Intrinsics.Assoc.class, name = "Assoc")
@OperationProxy(value = Intrinsics.MemberChar.class, name = "MemberChar")
@OperationProxy(value = Intrinsics.Not.class, name = "Not")
@OperationProxy(value = Intrinsics.Add.class, name = "Add")
@OperationProxy(value = Intrinsics.Sub.class, name = "Sub")
@OperationProxy(value = Intrinsics.Mul.class, name = "Mul")
@OperationProxy(value = Intrinsics.Div.class, name = "Div")
@OperationProxy(value = Intrinsics.IntegerDivide.class, name = "IntegerDivide")
@OperationProxy(value = Intrinsics.Compare.class, name = "Compare")
@OperationProxy(value = Intrinsics.IsZero.class, name = "IsZero")
@OperationProxy(value = Intrinsics.VectorRef.class, name = "VectorRef")
@OperationProxy(value = Intrinsics.VectorSet.class, name = "VectorSet")
@OperationProxy(value = Intrinsics.VectorLength.class, name = "VectorLength")
@ShortCircuitOperation(name = "CallSite", operator = Operator.OR_RETURN_VALUE, booleanConverter = SchemeRootNode.IsValue.class, //
                javadoc = "A non-tail call site (CallSiteEmitter): Call's value, unless it is a Capture; then the frame suspends.")
public abstract class SchemeRootNode extends RootNode implements BytecodeRootNode {

    // Package-private: Bytecode DSL serialization saves these with the root (the prelude image,
    // design.md D13).

    /** The name of the variable the procedure is bound to, or null for an anonymous lambda. */
    String name;
    /**
     * The names of the captured variables by slot of {@link SClosure#captured}, null for one that
     * tools don't show (plan.md M6-05); null if none shows. Only {@link FrameVariables} reads it.
     */
    String[] capturedNames;
    /** The name of the fixed letrec* variable that is the running closure here, or null. */
    String selfName;
    /**
     * The top level the procedure was compiled in when it isn't the interaction environment: an
     * isolated program's (design.md D15), a library's (D7) or an immutable environment's (R7RS
     * §6.12, for code from {@code eval} and {@code load}), where code a debugger evaluates in its
     * frames resolves global names (plan.md M7-07). Opaque here: the compiler's, which saves it in
     * the prelude image as its own kind of value, so the standard libraries' restored roots have
     * theirs too.
     */
    Object topLevel;

    protected SchemeRootNode(SchemeLanguage language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    // ------------------------------------------------------------------------------------------
    // First descents (plan.md M9-01, design.md "Stack-depth spill")

    /**
     * As many interpreted frames waiting in calls from one site that has never returned as hold off
     * the compilation of the procedure the site is in. More than one, so that a procedure whose
     * first call wraps a whole program ({@code dynamic-wind}'s, {@code with-exception-handler}'s)
     * still compiles; few enough that a recursion gets there long before a compilation threshold.
     */
    static final int FIRST_DESCENT_DEPTH = 8;
    /**
     * How long a spill of a first descent holds off compilation at most
     * ({@link Trampoline#leaveDescent}): long enough for the descent to go on from the frame that
     * spilled, past {@link #FIRST_DESCENT_DEPTH} frames again, even with a collection or a
     * synchronous compilation in between (100 ms wasn't, on a loaded CI executor). Anything else
     * that comes back through the site ends it.
     */
    static final long FIRST_DESCENT_HOLD_NANOS = 1_000_000_000L;

    private static final Trampoline[] NO_SITES = new Trampoline[0];
    /**
     * The call sites in this procedure that a first descent has gone deep into
     * ({@link Trampoline#enterDescent}), until one of their calls returns. Copied on write.
     */
    private transient volatile Trampoline[] firstDescents = NO_SITES;

    synchronized void registerFirstDescent(Trampoline site) {
        Trampoline[] sites = firstDescents;
        int live = 0;
        Trampoline[] next = new Trampoline[sites.length + 1];
        for (Trampoline s : sites) {
            if (!s.firstDescentOver()) {
                next[live++] = s;
            }
        }
        next[live++] = site;
        firstDescents = Arrays.copyOf(next, live);
    }

    /**
     * Not while a first descent is deep in this procedure (plan.md M9-01): a procedure compiled
     * while its first recursion descends has never run what follows the recursive call (the base
     * case's branch, the operation that takes the call's value, the call's return-type profile),
     * so the first return deoptimizes and invalidates the code, and every compiled frame still on
     * the stack deoptimizes, one by one, as it is returned to. Truffle retries the compilation
     * later, and the frames run in the interpreter meanwhile; once a call from the site has
     * returned, what follows it has run, and the procedure compiles. Inlining it waits too, but not
     * an on-stack replacement of a loop in it: that runs in an interpreted frame, and returns to
     * it, so it leaves no compiled frame on the stack (a loop at the bottom of a first descent
     * would otherwise run in the interpreter until it ends).
     */
    @Override
    protected boolean prepareForCompilation(boolean rootCompilation, int compilationTier, boolean lastTier) {
        Trampoline[] sites = firstDescents;
        if (sites.length != 0 && inFirstDescent(sites) && !compilingOnStackReplacement()) {
            return false;
        }
        return super.prepareForCompilation(rootCompilation, compilationTier, lastTier);
    }

    private static boolean inFirstDescent(Trampoline[] sites) {
        long now = System.nanoTime();
        for (Trampoline site : sites) {
            if (site.blocksCompilation(now)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Truffle prepares an OSR compilation's root, BaseOSRRootNode (internal to Truffle's runtime),
     * by preparing the root its loop is in: whether that is what calls this, a few frames up.
     */
    @TruffleBoundary
    private static boolean compilingOnStackReplacement() {
        return STACK_WALKER.walk(frames -> frames.limit(8).anyMatch(f -> OSR_ROOT.equals(f.getClassName())));
    }

    private static final StackWalker STACK_WALKER = StackWalker.getInstance();
    private static final String OSR_ROOT = "com.oracle.truffle.runtime.BaseOSRRootNode";

    public void setName(String name) {
        this.name = name;
    }

    /**
     * An {@link Intrinsics} operation raised an error in this frame, and {@code raise} came back with
     * a capture ({@link AbandonedFrame}): the root returns the capture, as a call site that suspends
     * would, but without a segment of this frame, which nothing can resume. Any other control-flow
     * exception (an escape, a continuation's invocation) goes on.
     */
    @Override
    public Object interceptControlFlowException(ControlFlowException ex, VirtualFrame frame, BytecodeNode bytecodeNode, int bci) throws Throwable {
        if (ex instanceof AbandonedFrame abandoned) {
            if (AbandonedFrames.unwinds(abandoned.capture, bytecodeNode, SchemeContext.get(this))) {
                // As at a call site (IsValue): the frame ends for the tools around it.
                throw AbandonedFrames.of(abandoned.capture);
            }
            return abandoned.capture;
        }
        throw ex;
    }

    /** See {@link #topLevel}. */
    public void setTopLevel(Object topLevel) {
        this.topLevel = topLevel;
    }

    /** See {@link #topLevel}. */
    public Object getTopLevel() {
        return topLevel;
    }

    /** What the scope shows besides the locals (plan.md M6-05): see {@link FrameVariables}. */
    public void setVariableNames(String[] captured, String self) {
        this.capturedNames = captured;
        this.selfName = self;
    }

    /**
     * The name of the variable the procedure is bound to, or null: what {@code write} shows of it
     * ({@code #<procedure name>}) and its interop executable name.
     */
    public String getProcedureName() {
        return name;
    }

    /**
     * A tool asks for {@code materializedTags} in this root: frames may have tags from now on
     * ({@link SchemeLanguage#noTags}). The Bytecode DSL's own override, which reparses the root with
     * them, calls this.
     */
    @Override
    protected void prepareForInstrumentation(Set<Class<?>> materializedTags) {
        getLanguage(SchemeLanguage.class).noTags.invalidate();
    }

    /**
     * What a tool sees of a tagged node: for a read or a write of a variable, an object that names
     * the variable ({@link VariableAccess}, design.md D13 "Variables' reads and writes"); for any
     * other, nothing. Only tools ask: the generated tag node's {@code getNodeObject} calls it.
     */
    @Override
    public Object getInstrumentationNodeObject(TagTreeNode node) {
        return VariableAccess.of(this, node);
    }

    /**
     * Whether two frames are one execution of this root, for a tool matching a frame's resumption
     * with its yield (the debugger's step over a call during which the frame suspended): the same
     * frame, or a copy of it that a prompt resumed (AGENTS.md rule 3). A copy shares its
     * original's arguments ({@code PromptDriver.copy}), which every call has its own of.
     */
    @Override
    protected boolean isSameFrame(Frame frame1, Frame frame2) {
        return frame1 == frame2 || frame1.getArguments() == frame2.getArguments();
    }

    /**
     * The name tools show (stack traces, the debugger, profilers): the procedure's name, or for an
     * anonymous lambda, where it is ({@code <lambda@file.scm:3:5>}).
     */
    @Override
    public String getName() {
        return name != null ? name : anonymousName();
    }

    @TruffleBoundary
    private String anonymousName() {
        SourceSection section = getSourceSection();
        if (section == null || !section.isAvailable()) {
            return "<lambda>";
        }
        return "<lambda@" + section.getSource().getName() + ":" + section.getStartLine() + ":" + section.getStartColumn() + ">";
    }

    @Override
    public String toString() {
        return getName();
    }

    // ------------------------------------------------------------------------------------------
    // Calls

    @TruffleBoundary
    static SchemeError notAProcedure(Object value) {
        return SchemeError.of("application: not a procedure", value);
    }

    /**
     * Torture mode (M2-06, AGENTS.md rules 2 and 3): after every non-tail call of a Scheme procedure
     * returns, capture up to the root prompt and resume from copies. A constant, so it costs nothing
     * when off ({@code scheme.Torture}, a constant option: {@link SchemeLanguage#TORTURE}). Primitive
     * calls are not tortured: they can't capture anything.
     */
    static final boolean TORTURE = SchemeLanguage.constant(SchemeLanguage.TORTURE) != SchemeLanguage.Torture.OFF;

    /**
     * Owned torture ({@code scheme.Torture=owned}): the frames a
     * torture capture suspends are owned by the root prompt's driver, as a spill's are, so it
     * resumes them in place, once, until something shares them (design.md "Owned segments"). Every
     * non-tail call then exercises the in-place resume, and every continuation the copy (with its
     * check) of the segments it shares. Plain torture shares every capture, so that every resume
     * is checked from copies.
     */
    static final boolean TORTURE_OWNED = SchemeLanguage.constant(SchemeLanguage.TORTURE) == SchemeLanguage.Torture.OWNED;

    static Object tortured(Object result, RootCallTarget callee, SchemeContext context) {
        if (TORTURE && !(result instanceof Capture) && !(callee.getRootNode() instanceof PrimitiveRootNode)) {
            return Capture.torture(result, context.getDynamicEnv());
        }
        return result;
    }

    /**
     * An error from the callee (a primitive, an arity or unbound-variable check, the trampoline) is
     * raised in this frame (design.md D8): this call's value is what calling Scheme {@code raise}
     * with the error object returns, so a capture in a handler (call/cc, guard) suspends this frame
     * like any other call. An uncaught error, or one before the prelude has installed raise, goes on.
     * A rare path, cut from the host's inlining of the interpreter (see {@link Call}).
     *
     * <p>The error left the frames this site's call made, but not their continuation frame, which
     * waits at this site ({@code frame}'s): {@code raise} runs in it, with its marks, and they go
     * once it has a value (design.md D4, "SRFI 226 and 248"), or if raise fails too.
     */
    @InliningCutoff
    static Object raiseHere(SchemeError e, SchemeContext context, Trampoline trampoline, VirtualFrame frame) {
        Object raise = context.raise;
        if (!e.isRaisable() || !(raise instanceof SClosure closure)) {
            throw e;
        }
        Object result;
        try {
            result = trampoline.runOther(frame, trampoline.executeCall(frame, closure, new Object[]{closure, e.getRaised()}));
        } catch (SchemeError failed) {
            if (!SchemeLanguage.get(trampoline).noMarks.isValid()) {
                MarkFrame.pop(context, frame.getArguments());
            }
            throw failed;
        }
        if (!SchemeLanguage.get(trampoline).noMarks.isValid() && !(result instanceof Capture)) {
            MarkFrame.pop(context, frame.getArguments());
        }
        return result;
    }

    /**
     * A non-tail call: calls the procedure, then runs the trampoline. When the nested calls would use
     * more Java stack than the thread has to spare ({@link StackBudget}), it returns a spill capture
     * instead of calling: that captures up to the root prompt, which makes the call on a fresh Java
     * stack (design.md "Continuations"). It stores the bytecode index: guest frames below it need
     * this call's location (design.md D13).
     *
     * <p>The arguments start at index 1 of the variadic array, and index 0 is set to the
     * procedure: the array is the callee's frame arguments as it is, without a copy.
     *
     * <p>A primitive that only returns values ({@link PrimitiveSpec#returnsValue()}) runs in place
     * (plan.md M5-09): the site caches a node of its own for it, so there is no Truffle call and
     * each site has its own type profile. The cache is keyed on the call target, so a global
     * redefined to another procedure fails the guard. The primitive neither counts toward the spill
     * depth (it doesn't nest) nor is tortured (it can't capture), and its errors are raised here, as
     * from a primitive that was called (design.md D8).
     *
     * <p>Each site has its own {@link Trampoline}, an inline cache of the procedures its callees
     * tail-call (plan.md M5-10). The site reports polymorphism through it when it goes megamorphic:
     * then Truffle may split the procedure it is in (map's loop, for instance) for each of its
     * callers, so that each copy's site sees fewer procedures and can inline them. Up to the cache
     * limit, the site inlines every procedure it has seen, and doesn't report (plan.md M7-01,
     * {@link Trampoline}): {@code doIndirect} is {@code @ReportPolymorphism.Megamorphic}. (Until
     * Truffle 25.6 the Bytecode DSL generated code that didn't compile for it on an operation, and
     * the cache initializer reported instead.)
     *
     * <p>A call of a procedure ({@code doDirect}, {@code doIndirect}) is an {@link InliningCutoff}:
     * HotSpot compiles the bytecode interpreter's {@code continueAt} with the handler of every
     * instruction a program has run inlined into it, and compiles it again whenever the program
     * reaches one it hadn't (design.md "The host compiler"). Inlined, a call's whole path (the stack
     * budget, the first descent's bookkeeping, Truffle's call and its argument profile, the
     * trampoline) was in every one of those compilations; cut, it is a method of its own, compiled
     * once, and each {@code continueAt} compilation takes about a quarter less time. A call costs an
     * interpreted call's work either way, so the Java call it adds doesn't show (design.md, "The
     * interpreter's first runs", M10-02). It is a hint to host inlining only: partial evaluation
     * still inlines the call into compiled Scheme code.
     */
    @Operation(storeBytecodeIndex = true)
    public static final class Call {
        @Specialization(guards = {"procedure.callTarget == cachedTarget", "primitive != null"}, limit = "4")
        static Object doPrimitive(SClosure procedure, @Variadic(startOffset = 1) Object[] arguments,
                        @Bind Node node,
                        @Shared @Cached Trampoline trampoline,
                        @Cached("procedure.callTarget") RootCallTarget cachedTarget,
                        @Cached("inPlace(cachedTarget)") PrimitiveSpec spec,
                        @Cached("createNode(spec)") PrimitiveNode primitive,
                        @Bind VirtualFrame frame) {
            arguments[0] = procedure;
            try {
                spec.checkArity(arguments.length - 1);
                return inPlaceResult(primitive.invoke(arguments));
            } catch (SchemeError e) {
                return raiseHere(e, SchemeContext.get(node), trampoline, frame);
            }
        }

        @Specialization(guards = "procedure.callTarget == cachedTarget", limit = "4")
        @InliningCutoff
        static Object doDirect(SClosure procedure, @Variadic(startOffset = 1) Object[] arguments,
                        @Bind Node node,
                        @Shared @Cached Trampoline trampoline,
                        @Cached("procedure.callTarget") RootCallTarget cachedTarget,
                        @Cached("create(cachedTarget)") DirectCallNode callNode,
                        @Bind SchemeRootNode caller,
                        @Bind VirtualFrame frame,
                        @Shared @Cached InlinedBranchProfile checked,
                        @Shared @Cached InlinedBranchProfile spilled) {
            arguments[0] = procedure;
            SchemeContext context = SchemeContext.get(node);
            int use = context.stackUse;
            int nested = use + StackBudget.callCost(context, caller.getFrameDescriptor().getNumberOfSlots());
            if (StackBudget.checks(context, nested) && spills(node, checked, spilled, use, nested, context)) {
                return Capture.spill(arguments, context.getDynamicEnv());
            }
            context.stackUse = nested;
            handOffArguments(context, arguments);
            boolean descent = trampoline.inFirstDescent();
            if (descent) {
                trampoline.enterDescent(caller);
            }
            Object result = null;
            try {
                result = trampoline.run(frame, callNode.call(arguments));
                return tortured(result, cachedTarget, context);
            } catch (SchemeError e) {
                return raiseHere(e, context, trampoline, frame);
            } finally {
                context.stackUse = use;
                if (descent) {
                    trampoline.leaveDescent(result);
                }
            }
        }

        @Specialization(replaces = "doDirect")
        @ReportPolymorphism.Megamorphic
        @InliningCutoff
        static Object doIndirect(SClosure procedure, @Variadic(startOffset = 1) Object[] arguments,
                        @Bind Node node,
                        @Shared @Cached Trampoline trampoline,
                        @Cached IndirectCallNode callNode,
                        @Bind SchemeRootNode caller,
                        @Bind VirtualFrame frame,
                        @Shared @Cached InlinedBranchProfile checked,
                        @Shared @Cached InlinedBranchProfile spilled) {
            arguments[0] = procedure;
            SchemeContext context = SchemeContext.get(node);
            int use = context.stackUse;
            int nested = use + StackBudget.callCost(context, caller.getFrameDescriptor().getNumberOfSlots());
            if (StackBudget.checks(context, nested) && spills(node, checked, spilled, use, nested, context)) {
                return Capture.spill(arguments, context.getDynamicEnv());
            }
            context.stackUse = nested;
            handOffArguments(context, arguments);
            boolean descent = trampoline.inFirstDescent();
            if (descent) {
                trampoline.enterDescent(caller);
            }
            Object result = null;
            try {
                result = trampoline.run(frame, callNode.call(procedure.callTarget, arguments));
                return tortured(result, procedure.callTarget, context);
            } catch (SchemeError e) {
                return raiseHere(e, context, trampoline, frame);
            } finally {
                context.stackUse = use;
                if (descent) {
                    trampoline.leaveDescent(result);
                }
            }
        }

        /**
         * A foreign executable is a procedure (design.md D20); anything else is not. The site's own
         * node calls it, with an inline cache of interop libraries ({@link ForeignNodes.CallNode}).
         * Cut from the host's inlining, as a closure's call is: most programs never take it, and
         * every {@code continueAt} compilation that inlined it would carry it.
         */
        @Specialization(guards = "!isClosure(procedure)")
        @InliningCutoff
        static Object doForeign(Object procedure, @Variadic(startOffset = 1) Object[] arguments,
                        @Cached ForeignNodes.CallNode foreign) {
            return foreign.execute(procedure, arguments);
        }

        static boolean isClosure(Object procedure) {
            return procedure instanceof SClosure;
        }

        /**
         * The call would take the stack use past the limit, or, in a native image, past half of
         * it ({@link StackBudget#checks}): whether it spills (returns a spill capture instead of
         * calling). Within the limit, only if the call is one that checks the stack's real depth
         * ({@link StackBudget#crosses}) and the stack below it is deeper than the limit
         * ({@link StackBudget#pastLimit}). Past it, unless this is the first time on the thread and
         * the thread's stack, once measured, has room ({@link StackBudget#extend}), and the stack
         * below isn't deeper than the new limit. The check is behind a branch profile
         * ({@code checked}), so that compiled code of a site that never checks has none of it, and a
         * spill behind another (plan.md M7-01): most call sites never spill, and in compiled code the
         * capture (with the argument array it materializes) was most of the code of every non-tail
         * call site, so every compilation was about three times the size, and compilation fell
         * behind.
         */
        private static boolean spills(Node node, InlinedBranchProfile checked, InlinedBranchProfile spilled, int use, int nested, SchemeContext context) {
            enter(checked, node);
            if (nested <= context.stackLimit ? !StackBudget.crosses(use, nested) || !StackBudget.pastLimit(context)
                            : StackBudget.extend(context, nested) && !StackBudget.pastLimit(context)) {
                return false;
            }
            enter(spilled, node);
            return true;
        }

        /**
         * Enters one of the spill check's profiles. Compiled code sets it first, behind a boundary,
         * and then leaves for the interpreter: were it left to the interpreter to set, as the
         * profile's own way is, the interpreter might never come here. Where this is the first call
         * of a level inlined into another, the interpreter goes on from the outer level, before a
         * call that had no side effect; and as a call costs it more of the stack
         * ({@link StackBudget#callCost}), it may be that call that spills. The code was then
         * compiled again as it was, and left here at the next spill, until Graal took it for a
         * deoptimization cycle (design.md "A deopt in an inlined level of a recursion").
         */
        private static void enter(InlinedBranchProfile profile, Node node) {
            if (CompilerDirectives.inCompiledCode() && !profile.wasEntered(node)) {
                enterFromCompiledCode(profile, node);
                CompilerDirectives.transferToInterpreterAndInvalidate();
                return;
            }
            profile.enter(node);
        }

        @TruffleBoundary
        private static void enterFromCompiledCode(InlinedBranchProfile profile, Node node) {
            profile.enter(node);
        }

        static PrimitiveSpec inPlace(RootCallTarget target) {
            return PrimitiveRootNode.inPlace(target);
        }

        static PrimitiveNode createNode(PrimitiveSpec spec) {
            return PrimitiveRootNode.createNode(spec);
        }
    }

    /**
     * A tail call: returns a request to the caller's trampoline instead of calling. The arguments
     * start at index 1, as in {@link Call}, and the array becomes the callee's frame arguments.
     * While no tool is attached, the array is the request ({@link TailCall#argumentsOf}): where it
     * crosses a call Truffle doesn't inline, one allocation instead of two (design.md "Calls
     * Truffle doesn't inline").
     *
     * <p>A primitive that only returns values runs in place instead, as at a non-tail call site
     * (plan.md M5-09), and its value is this procedure's. That is safe because it is a leaf
     * (AGENTS.md rule 1): it runs in constant space, and this frame has nothing left to do. Its error
     * leaves this frame for the call site that called it, which raises it (design.md D8): the site
     * whose trampoline would otherwise have called the primitive. Only that specialization stores
     * the bytecode index, so the frame's location is this call's while the primitive runs.
     */
    @Operation(storeBytecodeIndex = false)
    public static final class MakeTailCall {
        @Specialization(guards = {"procedure.callTarget == cachedTarget", "primitive != null"}, limit = "4")
        @StoreBytecodeIndex
        static Object doPrimitive(SClosure procedure, @Variadic(startOffset = 1) Object[] arguments,
                        @Cached("procedure.callTarget") RootCallTarget cachedTarget,
                        @Cached("inPlace(cachedTarget)") PrimitiveSpec spec,
                        @Cached("createNode(spec)") PrimitiveNode primitive) {
            arguments[0] = procedure;
            spec.checkArity(arguments.length - 1);
            return inPlaceResult(primitive.invoke(arguments));
        }

        @Specialization
        static Object doMake(Object procedure, @Variadic(startOffset = 1) Object[] arguments, @Bind Node node, @Bind VirtualFrame frame, @Bind BytecodeNode bytecode) {
            arguments[0] = procedure;
            if (SchemeLanguage.get(node).noTags.isValid()) {
                return arguments;
            }
            return withTools(new TailCall(procedure, arguments), node, frame.getArguments(), bytecode);
        }

        /**
         * With a tool attached, the tail call is returned, unless an internal prompt's driver called
         * this frame: then the frame ends by throwing it, for the driver to make (design.md D13, "A
         * tail call to a prompt").
         */
        @TruffleBoundary
        private static TailCall withTools(TailCall call, Node node, Object[] frameArguments, BytecodeNode bytecode) {
            if (AbandonedFrames.endsTailCall(frameArguments, bytecode, SchemeContext.get(node))) {
                throw AbandonedFrames.tailCall(call);
            }
            return call;
        }

        static PrimitiveSpec inPlace(RootCallTarget target) {
            return PrimitiveRootNode.inPlace(target);
        }

        static PrimitiveNode createNode(PrimitiveSpec spec) {
            return PrimitiveRootNode.createNode(spec);
        }
    }

    /** A primitive run in place returns a value: never a request for a trampoline or a prompt. */
    static Object inPlaceResult(Object result) {
        assert !TailCall.is(result) && !(result instanceof Capture);
        return result;
    }

    /** Identity test, used to turn a self tail call into a loop. */
    @Operation
    public static final class IsSame {
        @Specialization
        static boolean doCheck(Object a, Object b) {
            return a == b;
        }
    }

    /**
     * The boolean converter of {@code CallSite}: whether a call's result is a value, not a
     * {@link Capture}. A capture is handed to the {@link SuspendFrame} that runs next, through the
     * context ({@link SchemeContext#suspending}): the short circuit drops the operand it converted.
     * No Scheme code runs in between. In bytecode with tags, an abandoning capture is thrown instead
     * ({@link AbandonedFrames}), so that the tools see the frame end (design.md D13, "Ending an
     * escaped frame for tools"). A site that never sees a capture has only the first
     * specialization's type check, which return-type profiling folds in compiled code (M0-03). (An
     * {@code @Operation} only because the Truffle 25.5 DSL processor fails on a converter that
     * isn't one.)
     */
    @Operation(storeBytecodeIndex = false)
    public static final class IsValue {
        @Specialization
        static boolean doCapture(Capture capture, @Bind Node node, @Bind BytecodeNode bytecode) {
            SchemeContext context = SchemeContext.get(node);
            if (AbandonedFrames.unwinds(capture, bytecode, context)) {
                throw AbandonedFrames.of(capture);
            }
            context.suspending = capture;
            return false;
        }

        @Fallback
        static boolean doValue(@SuppressWarnings("unused") Object value) {
            return true;
        }
    }

    /**
     * Suspends this frame into the capture that {@link IsValue} has just handed over, and passes the
     * capture up (design.md "Continuations").
     */
    @Yield
    public static final class SuspendFrame {
        @Specialization
        static Object doSuspend(@Bind ContinuationRootNode root, @Bind MaterializedFrame frame, @Bind Node node) {
            SchemeContext context = SchemeContext.get(node);
            Capture capture = context.suspending;
            context.suspending = null;
            capture.addSegment(root, frame);
            return capture;
        }
    }

    /**
     * The value a suspended frame is resumed with: the value of its call. A {@link SchemeError}
     * instead is an uncaught error unwinding through the frame (plan.md M6-04, {@code PromptDriver}):
     * the frame throws it from its call site, so the error's guest stack trace has the frame. An
     * error is never a Scheme value, so no call returns one. The frame's location is its call's,
     * whose bytecode index the call stored. A prompt's driver passes the value in a
     * {@link Resumption}, which this empties.
     */
    @Operation(storeBytecodeIndex = false)
    public static final class Resumed {
        @Specialization
        static Object doResume(Resumption resumption) {
            return resumption.take();
        }

        @Specialization
        static Object doUnwind(SchemeError error) {
            throw error;
        }

        /**
         * A guard's capture left this frame for its prompt, in code with tools: the frames it called
         * end inside it, then it ends here, for the tags around its call site ({@link Ending}).
         */
        @Specialization
        static Object doEnd(Ending ending) {
            ending.endInner();
            throw ending.exception;
        }

        @Fallback
        static Object doValue(Object value) {
            return value;
        }
    }

    // ------------------------------------------------------------------------------------------
    // Procedures and arguments

    /** Makes no calls: binding the node (to report the allocation) needs no bytecode index stored. */
    @Operation(storeBytecodeIndex = false)
    @ConstantOperand(type = SchemeRootNode.class)
    public static final class MakeClosure {
        @Specialization
        static SClosure doMake(SchemeRootNode root, @Variadic Object[] captured, @Bind Node node) {
            SClosure closure = new SClosure(root.getCallTarget(), captured);
            Allocations.report(node, closure, Allocations.OBJECT);
            return closure;
        }
    }

    /**
     * {@code captured[index]} of the running closure (frame argument 0). Its operand's type is
     * checked, not cast, as {@link BoxRef}'s is.
     */
    @Operation
    @ConstantOperand(type = int.class)
    public static final class LoadCaptured {
        @Specialization
        static Object doLoad(int index, SClosure closure) {
            return closure.captured[index];
        }

        @Fallback
        static Object notAClosure(@SuppressWarnings("unused") int index, @SuppressWarnings("unused") Object closure) {
            throw CompilerDirectives.shouldNotReachHere("LoadCaptured of a non-closure");
        }
    }

    /**
     * Sets {@code captured[index]} of a closure that was made before the letrec* variable it
     * captures was initialized ("Fixing Letrec", plan.md M5-05): only between making the closures
     * of a group of lambdas and running any Scheme code, so no code sees the slot change, and
     * {@link SClosure#captured} can stay compilation-final (design.md D2).
     */
    @Operation
    @ConstantOperand(type = int.class)
    public static final class PatchCaptured {
        @Specialization
        static void doPatch(int index, SClosure closure, Object value) {
            closure.captured[index] = value;
        }

        @Fallback
        static void notAClosure(@SuppressWarnings("unused") int index, @SuppressWarnings("unused") Object closure, @SuppressWarnings("unused") Object value) {
            throw CompilerDirectives.shouldNotReachHere("PatchCaptured of a non-closure");
        }
    }

    /** Stores the bytecode index: its arity error names this location (design.md D13). */
    @Operation(storeBytecodeIndex = true)
    @ConstantOperand(type = int.class)
    @ConstantOperand(type = int.class)
    public static final class CheckArity {
        @Specialization
        static void doCheck(int required, int max, @Bind VirtualFrame frame, @Bind BytecodeNode bytecode) {
            int count = frame.getArguments().length - 1;
            if (count < required || (max >= 0 && count > max)) {
                throw arityError(bytecode.getRootNode(), required, max, count);
            }
        }
    }

    /**
     * The prologue of a procedure whose parameters are all required (plan.md M8-04): checks the
     * number of arguments, as {@link CheckArity} does, and stores each argument in its parameter's
     * local, in a {@link Box} if the parameter is assigned (design.md D2): one instruction on every
     * call, where {@code CheckArity} and a load and a store per parameter were 1 + 2n.
     * {@code boxed} has bit {@code i} set if parameter {@code i} is boxed. Each store goes through
     * the local's boxing-elimination profile, as a {@code StoreLocal} would, so a parameter that is
     * always a fixnum stays an unboxed {@code long}. Stores the bytecode index: its arity error names
     * this location (design.md D13).
     *
     * <p>It clears each argument once bound, and releases the caller's array
     * ({@link #releaseArguments}): the caller's Java frames (a call site, a trampoline, a prompt's
     * driver) may hold that until this procedure returns, and a tail loop in it may run for ever
     * (R7RS §3.5, design.md "Tail calls keep nothing alive"). Nothing reads an argument but the
     * closure after the prologue: tools read the parameters' locals.
     */
    @Operation(storeBytecodeIndex = true)
    @ConstantOperand(type = LocalRangeAccessor.class)
    @ConstantOperand(type = int.class)
    public static final class BindArguments {
        @Specialization
        @ExplodeLoop
        static void doBind(LocalRangeAccessor parameters, int boxed, @Bind VirtualFrame frame, @Bind BytecodeNode bytecode) {
            Object[] arguments = frame.getArguments();
            int n = parameters.getLength();
            // Unrolled: a compilation bails out if the bound isn't a constant (GraalVM's PartialEvaluation guide).
            CompilerAsserts.partialEvaluationConstant(n);
            CompilerAsserts.partialEvaluationConstant(boxed);
            if (arguments.length - 1 != n) {
                throw arityError(bytecode.getRootNode(), n, n, arguments.length - 1);
            }
            for (int i = 0; i < n; i++) {
                Object value = arguments[i + 1];
                parameters.setObject(bytecode, frame, i, (boxed & (1 << i)) != 0 ? new Box(value) : value);
                arguments[i + 1] = null;
            }
            if (CompilerDirectives.inCompiledCode()) {
                releaseArguments(SchemeContext.get(bytecode), arguments);
            }
        }
    }

    /**
     * The end of the prologue of a procedure that doesn't start with {@link BindArguments} (a rest
     * parameter, or more than 31 parameters): it clears the arguments, which are bound by now, and
     * releases the caller's array, as {@code BindArguments} does.
     */
    @Operation(storeBytecodeIndex = false)
    public static final class ReleaseArguments {
        @Specialization
        static void doRelease(@Bind VirtualFrame frame, @Bind Node node) {
            Object[] arguments = frame.getArguments();
            if (CompilerDirectives.inCompiledCode()) {
                releaseArguments(SchemeContext.get(node), arguments);
            }
            Arrays.fill(arguments, 1, arguments.length, null);
        }
    }

    /**
     * Hands {@code arguments} over to the callee's prologue ({@link #releaseArguments}), from a
     * call site or a trampoline about to call with them. Only from the interpreter: a compiled
     * caller's frame doesn't keep what it no longer uses, and storing the array would make it escape
     * where it can otherwise stay virtual (on {@code fib}, the store made every call allocate its
     * array: 2.4 times slower). A call with no arguments hands nothing over, and lets go of what an
     * earlier call left: its array holds only the procedure, which a prologue doesn't clear, and a
     * procedure with no parameters has no prologue that takes an array back
     * ({@code ReleaseArguments}), so the array would keep the procedure, and what it closes over,
     * until the next interpreted call (SRFI 45's leak test 7 compiled at once, M15-05).
     */
    static void handOffArguments(SchemeContext context, Object[] arguments) {
        if (CompilerDirectives.inInterpreter()) {
            context.callArguments = arguments.length > 1 ? arguments : null;
        }
    }

    /**
     * From compiled code: clears the caller's argument array of the call that is running
     * ({@link SchemeContext#callArguments}) but its procedure, if {@code arguments} were copied
     * from it. The arguments are bound, and nothing reads them again. The prologue clears
     * {@code arguments} itself, which in the interpreter is the caller's array: so only compiled
     * code releases. A call whose array no compiled prologue releases leaves a stale one, which the
     * next call replaces; one that isn't this call's is left alone (clearing a stale one is
     * harmless: its call is past its prologue).
     *
     * <p>Only in the root of a compilation: only an interpreted caller hands an array over, and its
     * call enters the callee's compiled code at its root. A prologue inlined into compiled code was
     * called from compiled code, whose arguments are its own, and its check of the hand-off would
     * be a load and a branch on every inlined call that the compiler can't remove: it made
     * {@code quicksort} 1.36 times and {@code triangl} 1.21 times slower (plan.md M9-02).
     */
    static void releaseArguments(SchemeContext context, Object[] arguments) {
        if (!CompilerDirectives.inCompilationRoot()) {
            return;
        }
        Object[] original = context.callArguments;
        if (original != null) {
            context.callArguments = null;
            if (original != arguments && original.length == arguments.length && original[0] == arguments[0]) {
                Arrays.fill(original, 1, original.length, null);
            }
        }
    }

    /** A call of {@code procedure}'s root with the wrong number of arguments: named as tools name it. */
    @TruffleBoundary
    static SchemeError arityError(RootNode procedure, int required, int max, int count) {
        return SchemeError.arity(procedure.getName(), required, max, count);
    }

    /** The arguments from {@code start} on, as a list (a rest parameter). */
    @Operation(storeBytecodeIndex = false)
    @ConstantOperand(type = int.class)
    public static final class RestList {
        @Specialization
        static Object doRest(int start, @Bind VirtualFrame frame, @Bind Node node) {
            Object[] arguments = frame.getArguments();
            Object list = SConstant.EMPTY_LIST;
            for (int i = arguments.length - 1; i >= start; i--) {
                list = new SPair(arguments[i], list);
            }
            Allocations.report(node, list, Allocations.LIST);
            return list;
        }
    }

    // ------------------------------------------------------------------------------------------
    // Variables

    /**
     * {@code value}, once {@code local} is cleared: the last operand of a non-tail call in tail
     * position of the let that binds {@code local} (design.md "Tail calls keep nothing alive"). The
     * call replaces the let's frame (R7RS §3.5), so nothing reads the variable after it, and the
     * value must not stay reachable while the call runs.
     */
    @Operation(storeBytecodeIndex = false)
    @ConstantOperand(type = LocalAccessor.class)
    public static final class ThenClear {
        @Specialization
        static Object doClear(LocalAccessor local, Object value, @Bind VirtualFrame frame, @Bind BytecodeNode bytecode) {
            local.clear(bytecode, frame);
            return value;
        }
    }

    /**
     * The condition of the {@code While} a self tail call or a contified loop loops in: true.
     * {@code argumentCount} is the length of the root's argument array, or -1 if it varies (a rest
     * parameter).
     *
     * <p>On-stack replacement enters the compiled loop here, with a copy of the interpreter's frame,
     * and Truffle keeps the original until the loop is done: its locals (the loop's variables when
     * it was entered) would keep what they refer to reachable for as long as the loop runs, which
     * a loop over a lazily built list can't afford (R7RS §3.5). The OSR frame's arguments end with
     * that frame ({@code BytecodeOSRNode#storeParentFrameInArguments}), so the first iteration
     * clears it and drops it from the arguments: Truffle restores it from the OSR frame when the
     * loop is done. A call's arguments are never a frame. With a materialized frame, OSR
     * runs in it, and there is no copy.
     */
    @Operation(storeBytecodeIndex = false)
    @ConstantOperand(type = int.class)
    public static final class LoopHead {
        @Specialization
        static boolean doHead(int argumentCount, @Bind VirtualFrame frame) {
            releaseOSRParent(argumentCount, frame);
            return true;
        }

        /** Clears and drops the frame on-stack replacement started from, if this is the first iteration of an OSR-compiled loop. */
        static void releaseOSRParent(int argumentCount, VirtualFrame frame) {
            Object[] arguments = frame.getArguments();
            int last = arguments.length - 1;
            if ((argumentCount < 0 ? last >= 0 : last == argumentCount) && arguments[last] instanceof MaterializedFrame parent) {
                arguments[last] = null;
                clearOSRParent(parent);
            }
        }

        @TruffleBoundary
        private static void clearOSRParent(MaterializedFrame parent) {
            int slots = parent.getFrameDescriptor().getNumberOfSlots();
            for (int i = 0; i < slots; i++) {
                if (parent.getTag(i) == FrameSlotKind.Object.tag) {
                    parent.clear(i);
                }
            }
        }
    }

    /**
     * The condition of the {@code While} of a loop whose body is an {@code if} with the loop's jumps
     * in one branch only (plan.md M8-04): the {@code if}'s test, so the loop goes on while it takes
     * that branch ({@code loopsWhen} is the test's truth for it), and leaves for the other, which
     * follows the loop. It replaces {@link LoopHead} and the {@code if}'s own branch: two
     * instructions fewer on every iteration and every call of a self-tail-calling procedure. It
     * releases the frame on-stack replacement started from, as {@code LoopHead} does.
     */
    @Operation(storeBytecodeIndex = false)
    @ConstantOperand(type = int.class)
    @ConstantOperand(type = boolean.class)
    public static final class LoopTest {
        @Specialization
        static boolean doBoolean(int argumentCount, boolean loopsWhen, boolean test, @Bind VirtualFrame frame) {
            LoopHead.releaseOSRParent(argumentCount, frame);
            return test == loopsWhen;
        }

        /** Anything but a boolean is true (Scheme truth, as {@link Truthy}). */
        @Fallback
        static boolean doOther(int argumentCount, boolean loopsWhen, @SuppressWarnings("unused") Object test, @Bind VirtualFrame frame) {
            LoopHead.releaseOSRParent(argumentCount, frame);
            return loopsWhen;
        }
    }

    @Operation
    public static final class MakeBox {
        @Specialization
        static Box doMake(Object value) {
            return new Box(value);
        }
    }

    /**
     * An assigned variable's value (design.md D2). The operand is always a {@link Box}, but its type
     * is checked ({@code instanceof}, with a fallback compiled code never reaches), not cast: with
     * one specialization and no fallback, the DSL casts the operand, and Graal compiles a cast that
     * no profile says is never null into a branch for null, on which the field read's null check
     * can only fail. That guard's condition is a constant, which speculative guard movement takes
     * for loop-invariant: it moved the guard out of a trampoline's loop of tail calls, to before
     * the loop, where it failed at once and invalidated the compiled root, once per call target
     * (M12-12, design.md D17 "The native launcher's steady state"; docs/upstream.md). The same holds
     * for {@link BoxSet}, {@link LoadCaptured} and {@link PatchCaptured}.
     *
     * <p>A box that holds a fixnum stored from an unboxed {@code long} ({@link Box#holdsLong}) is
     * read as one, so a counter in an assigned variable allocates nothing (design.md "Calls Truffle
     * doesn't inline": the counter of ecraven's sboyer).
     */
    @Operation
    public static final class BoxRef {
        @Specialization(guards = "box.holdsLong()")
        static long doLong(Box box) {
            return box.longValue;
        }

        @Specialization(guards = "!box.holdsLong()")
        static Object doRef(Box box) {
            return box.value;
        }

        @Fallback
        static Object notABox(@SuppressWarnings("unused") Object box) {
            throw CompilerDirectives.shouldNotReachHere("BoxRef of a non-box");
        }
    }

    /**
     * Assigns an assigned variable. Its operand's type is checked, not cast, as {@link BoxRef}'s is.
     * A {@code long} stays unboxed in the box, until a value of another type is assigned at this
     * site.
     */
    @Operation
    public static final class BoxSet {
        @Specialization
        static void doLong(Box box, long value) {
            box.setLong(value);
        }

        @Specialization(replaces = "doLong")
        static void doSet(Box box, Object value) {
            box.value = value;
        }

        @Fallback
        static void notABox(@SuppressWarnings("unused") Object box, @SuppressWarnings("unused") Object value) {
            throw CompilerDirectives.shouldNotReachHere("BoxSet of a non-box");
        }
    }

    /**
     * A global read: a compile-time constant while the cell's assumption holds (design.md D7). It
     * doesn't store the bytecode index: an unbound-variable error is raised in the calling frame
     * (D8), whose Call stores its own.
     */
    @Operation(storeBytecodeIndex = false)
    @ConstantOperand(type = GlobalCell.class)
    public static final class GlobalRef {
        @Specialization(assumptions = "stable", guards = "value != null")
        static Object doStable(@SuppressWarnings("unused") GlobalCell cell,
                        @SuppressWarnings("unused") @Cached(value = "cell.getStable()", neverDefault = true) Assumption stable,
                        @Cached(value = "cell.valueOrNull()", neverDefault = false) Object value) {
            return value;
        }

        @Specialization(replaces = "doStable")
        static Object doRead(GlobalCell cell) {
            return cell.read();
        }
    }

    @Operation
    @ConstantOperand(type = GlobalCell.class)
    public static final class GlobalSet {
        @Specialization
        static void doSet(GlobalCell cell, Object value) {
            cell.set(value);
        }
    }

    @Operation
    @ConstantOperand(type = GlobalCell.class)
    public static final class GlobalDefine {
        @Specialization
        static void doDefine(GlobalCell cell, Object value) {
            cell.define(value);
        }
    }

    // ------------------------------------------------------------------------------------------
    // Control

    /** Scheme truth: everything except #f is true. */
    @Operation
    public static final class Truthy {
        @Specialization
        static boolean doBoolean(boolean value) {
            return value;
        }

        @Fallback
        static boolean doOther(@SuppressWarnings("unused") Object value) {
            return true;
        }
    }
}
