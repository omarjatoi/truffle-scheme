package scheme.builtins;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.Capture;
import scheme.runtime.Continuation;
import scheme.runtime.DynEnv;
import scheme.runtime.MarkFrame;
import scheme.runtime.MarkSet;
import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
import scheme.runtime.PromptTag;
import scheme.runtime.SchemeContext;
import scheme.runtime.SchemeLanguage;
import scheme.runtime.TailCall;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SErrorObject;
import scheme.runtime.value.SPair;
import scheme.runtime.value.SString;
import scheme.runtime.value.SSymbol;

/**
 * The Java primitives of the SRFI group CTL (docs/srfi.md, "Groups and order"; AGENTS.md "Areas").
 * Each is named {@code %srfi-<N>-<name>}, for its SRFI's number, and its library renames it on
 * export (design.md D21). Leaves only, as every primitive (AGENTS.md rule 1).
 *
 * <p>SRFI 226's prompts and continuations (design.md D4, "SRFI 226 and 248"; plan.md M15-59) are the
 * runtime's, so most of these are requests to it, a {@link Capture} or a frame's mark; what calls a
 * program's procedure otherwise is Scheme (226/*.scm).
 */
final class SrfiCtlPrimitives {

    private SrfiCtlPrimitives() {
    }

    /** This group's primitives, as {@code Builtins} registers them. */
    static List<PrimitiveSpec> primitives() {
        List<PrimitiveSpec> specs = new ArrayList<>();
        for (Primitive primitive : Primitive.values()) {
            specs.add(primitive.spec);
        }
        return specs;
    }

    /** This group's primitives. */
    enum Primitive implements Supplier<PrimitiveNode> {
        // SRFI 226's &continuation violations
        MAKE_CONTINUATION_VIOLATION("%srfi-226-make-continuation-violation", 1, 1, Result.NEW_OBJECT),
        IS_CONTINUATION_VIOLATION("%srfi-226-continuation-violation?", 1, 1),
        CONTINUATION_VIOLATION_PROMPT_TAG("%srfi-226-continuation-violation-prompt-tag", 1, 1),
        USE_PROMPTS("%srfi-226-use-prompts!", 0, 0),
        // Prompts
        MAKE_PROMPT_TAG("%srfi-226-make-continuation-prompt-tag", 0, 1, Result.NEW_OBJECT),
        DEFAULT_PROMPT_TAG("%srfi-226-default-continuation-prompt-tag", 0, 0),
        IS_PROMPT_TAG("%srfi-226-continuation-prompt-tag?", 1, 1),
        BARRIER_TAG("%srfi-226-barrier-tag", 0, 0, Result.NEW_OBJECT),
        MARK_PROMPT("%srfi-226-mark-prompt", 2, 2, Result.TRANSFERS_CONTROL),
        ABORTED("%srfi-226-aborted", 1, 1),
        ABORT_ENV("%srfi-226-abort-env", 1, 1),
        ABORT("%srfi-226-abort", 3, 3, Result.TRANSFERS_CONTROL),
        // Continuations
        CALL_WITH_NON_COMPOSABLE("%srfi-226-call-with-non-composable-continuation", 1, 2, Result.TRANSFERS_CONTROL),
        CALL_WITH_COMPOSABLE("%srfi-226-call-with-composable-continuation", 1, 2, Result.TRANSFERS_CONTROL),
        CONTINUATION_OF("%srfi-226-continuation-of", 2, 2),
        CALL_IN("%srfi-226-call-in", 3, 3, Result.TRANSFERS_CONTROL),
        IS_PROMPT_AVAILABLE("%srfi-226-continuation-prompt-available?", 1, 2),
        IS_CONTINUATION("%srfi-226-continuation?", 1, 1),
        IS_NON_COMPOSABLE_CONTINUATION("%srfi-226-non-composable-continuation?", 1, 1),
        // Continuation marks
        CONTINUATION_MARKS("%srfi-226-continuation-marks", 1, 2),
        CURRENT_CONTINUATION_MARKS("%srfi-226-current-continuation-marks", 0, 1),
        IS_MARK_SET("%srfi-226-continuation-mark-set?", 1, 1),
        MARK_SET_TO_LIST("%srfi-226-continuation-mark-set->list", 2, 3, Result.NEW_OBJECT),
        MARK_SET_TO_VECTORS("%srfi-226-continuation-mark-set->list*", 2, 4, Result.NEW_OBJECT),
        MARK_SET_FIRST("%srfi-226-continuation-mark-set-first", 2, 4);

        final PrimitiveSpec spec;

        Primitive(String name, int minArgs, int maxArgs) {
            this(name, minArgs, maxArgs, Result.VALUE);
        }

        Primitive(String name, int minArgs, int maxArgs, Result result) {
            this.spec = new PrimitiveSpec(name, minArgs, maxArgs, this, result);
        }

        @Override
        public PrimitiveNode get() {
            return (PrimitiveNode) node();
        }

        /** The primitive's node, typed {@code Object} as the areas' are (CharStringPrimitives). */
        private Object node() {
            switch (this) {
                case USE_PROMPTS:
                    return new UsePrompts();
                case MARK_PROMPT:
                    return new MarkPrompt();
                case ABORT:
                    return new Abort();
                case CALL_WITH_NON_COMPOSABLE:
                    return new CallWithContinuation(false);
                case CALL_WITH_COMPOSABLE:
                    return new CallWithContinuation(true);
                case CALL_IN:
                    return new CallIn();
                default:
                    return new Leaf(this);
            }
        }
    }

    private static final String VIOLATION = "continuation-violation-prompt-tag";

    /** The car of what an aborted prompt returns, whose cdr is the abort's values: no program sees it. */
    private static final PromptTag ABORTED = PromptTag.create(null);

    /** {@code args[i]}, which must be a prompt tag, or the default one if there is no such argument. */
    static PromptTag tag(String who, Object[] args, int i) {
        if (i >= args.length) {
            return PromptTag.DEFAULT;
        }
        if (args[i] instanceof PromptTag tag) {
            return tag;
        }
        throw ControlPrimitives.notA(who, i, "continuation prompt tag", args[i]);
    }

    /** The primitives that only look: none is worth compiling into its caller. */
    static final class Leaf extends PrimitiveNode {
        private final Primitive primitive;

        Leaf(Primitive primitive) {
            this.primitive = primitive;
        }

        @Override
        public Object invoke(Object[] args) {
            return apply(primitive, args, SchemeContext.get(this));
        }

        @TruffleBoundary
        private static Object apply(Primitive primitive, Object[] args, SchemeContext context) {
            Object x = args.length > 1 ? args[1] : null;
            switch (primitive) {
                case MAKE_CONTINUATION_VIOLATION:
                    return new SErrorObject(SString.of("continuation violation"), new SPair(x, SConstant.EMPTY_LIST), SErrorObject.Kind.CONTINUATION);
                case IS_CONTINUATION_VIOLATION:
                    return x instanceof SErrorObject e && e.kind == SErrorObject.Kind.CONTINUATION;
                case CONTINUATION_VIOLATION_PROMPT_TAG:
                    if (x instanceof SErrorObject e && e.kind == SErrorObject.Kind.CONTINUATION) {
                        return ((SPair) e.irritants).car;
                    }
                    throw ControlPrimitives.notA(VIOLATION, 1, "continuation violation", x);
                case MAKE_PROMPT_TAG:
                    if (x != null && !(x instanceof SSymbol)) {
                        throw ControlPrimitives.notA("make-continuation-prompt-tag", 1, "symbol", x);
                    }
                    return PromptTag.create(x);
                case DEFAULT_PROMPT_TAG:
                    return PromptTag.DEFAULT;
                case IS_PROMPT_TAG:
                    return x instanceof PromptTag;
                case BARRIER_TAG:
                    return PromptTag.barrier();
                case ABORTED:
                    return x instanceof SPair p && p.car == ABORTED ? p.cdr : Boolean.FALSE;
                case ABORT_ENV:
                    return promptEnv("abort-current-continuation", tag("abort-current-continuation", args, 1), context.getDynamicEnv());
                case CONTINUATION_OF:
                    return continuation(((SSymbol) args[2]).toString(), 1, x, context);
                case IS_PROMPT_AVAILABLE:
                    PromptTag tag = tag("continuation-prompt-available?", args, 1);
                    if (args.length == 2) {
                        return Continuation.hasPrompt(tag, context.getDynamicEnv());
                    }
                    return continuation("continuation-prompt-available?", 2, args[2], context).hasPrompt(tag);
                case IS_CONTINUATION:
                    return Continuation.of(x, context) != null;
                case IS_NON_COMPOSABLE_CONTINUATION:
                    return Continuation.of(x, context) instanceof Continuation c && !c.composable;
                case CONTINUATION_MARKS:
                    return continuation("continuation-marks", 1, x, context).marks(tag("continuation-marks", args, 2));
                case CURRENT_CONTINUATION_MARKS:
                    DynEnv env = context.getDynamicEnv();
                    return MarkSet.of(env, promptEnv("current-continuation-marks", tag("current-continuation-marks", args, 1), env));
                case IS_MARK_SET:
                    return x instanceof MarkSet;
                case MARK_SET_TO_LIST: {
                    PromptTag end = tag("continuation-mark-set->list", args, 3);
                    return markSet("continuation-mark-set->list", x, end, context).values(args[2], end);
                }
                case MARK_SET_TO_VECTORS: {
                    PromptTag end = tag("continuation-mark-set->list*", args, 4);
                    Object[] keys = Lists.toArray("continuation-mark-set->list*", 2, args[2]);
                    return markSet("continuation-mark-set->list*", x, end, context).vectors(keys, args.length > 3 ? args[3] : Boolean.FALSE, end);
                }
                case MARK_SET_FIRST: {
                    PromptTag end = tag("continuation-mark-set-first", args, 4);
                    return markSet("continuation-mark-set-first", x, end, context).first(args[2], args.length > 3 ? args[3] : Boolean.FALSE, end);
                }
                default:
                    throw new IllegalStateException(primitive.name());
            }
        }
    }

    /** The continuation {@code x} is the procedure of, or an error about argument {@code i}. */
    private static Continuation continuation(String who, int i, Object x, SchemeContext context) {
        Continuation k = Continuation.of(x, context);
        if (k == null) {
            throw ControlPrimitives.notA(who, i, "continuation", x);
        }
        return k;
    }

    /** {@code x}, a mark set, or if it is #f, one of the current marks that serves up to {@code tag}'s prompt. */
    private static MarkSet markSet(String who, Object x, PromptTag tag, SchemeContext context) {
        if (x instanceof MarkSet set) {
            return set;
        }
        if (!Boolean.FALSE.equals(x)) {
            throw ControlPrimitives.notA(who, 1, "continuation mark set or #f", x);
        }
        DynEnv env = context.getDynamicEnv();
        return tag == PromptTag.DEFAULT ? MarkSet.all(env) : MarkSet.of(env, promptEnv(who, tag, env));
    }

    /** The environment {@code tag}'s nearest prompt was entered in, or a violation if there is none. */
    @TruffleBoundary
    private static DynEnv promptEnv(String who, PromptTag tag, DynEnv env) {
        DynEnv prompt = env.prompt(tag);
        if (prompt != null) {
            return prompt;
        }
        if (tag == PromptTag.DEFAULT) {
            return env.root();
        }
        throw Continuation.violation(who + ": the current continuation has no prompt with this tag", tag);
    }

    /** {@code (srfi 226 prompt)} has been loaded ({@link SchemeLanguage#usePrompts}). */
    static final class UsePrompts extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            SchemeLanguage.get(this).usePrompts();
            return SConstant.UNSPECIFIED;
        }
    }

    /**
     * {@code (%srfi-226-mark-prompt tag thunk)}: marks the current frame, {@code
     * call-with-continuation-prompt}'s, as the one that waits for {@code tag}'s prompt, and
     * tail-calls {@code thunk}, which installs the prompt.
     */
    static final class MarkPrompt extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            PromptTag tag = tag("call-with-continuation-prompt", new Object[]{null, null, args[1]}, 2);
            return new Object[]{MarkFrame.Request.MARK, MarkFrame.PROMPT, tag, args[2]};
        }
    }

    /**
     * {@code (%srfi-226-abort tag handler objs)}, in the dynamic environment {@code tag}'s nearest
     * prompt was entered in: aborts to it, which returns {@code objs} ({@code %srfi-226-aborted}); or
     * to the root prompt, which calls {@code handler} with them.
     */
    static final class Abort extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            DynEnv env = SchemeContext.get(this).getDynamicEnv();
            PromptTag tag = (PromptTag) args[1];
            return Capture.abort(tag, value(tag, args[2], args[3], env), env);
        }

        @TruffleBoundary
        private static Object value(PromptTag tag, Object handler, Object objs, DynEnv env) {
            if (promptEnv("abort-current-continuation", tag, env).outer() != null) {
                return new SPair(ABORTED, objs);
            }
            Object[] values = Lists.toArray("abort-current-continuation", 2, objs);
            Object[] call = new Object[values.length + 1];
            call[0] = handler;
            System.arraycopy(values, 0, call, 1, values.length);
            return new TailCall(handler, call);
        }
    }

    /**
     * {@code call-with-non-composable-continuation} and {@code call-with-composable-continuation}: as
     * {@code call/cc}, a {@link Capture} (rule 1), up to the nearest prompt with the tag.
     */
    static final class CallWithContinuation extends PrimitiveNode {
        private final boolean composable;

        CallWithContinuation(boolean composable) {
            this.composable = composable;
        }

        @Override
        public Object invoke(Object[] args) {
            String who = composable ? "call-with-composable-continuation" : "call-with-non-composable-continuation";
            if (!ControlPrimitives.isProcedure(args[1])) {
                throw ControlPrimitives.notA(who, 1, "procedure", args[1]);
            }
            PromptTag tag = tag(who, args, 2);
            DynEnv env = SchemeContext.get(this).getDynamicEnv();
            DynEnv prompt = promptEnv(who, tag, env);
            if (!composable) {
                return Capture.full(tag, args[1], env);
            }
            Continuation.checkNoBarrier(env, prompt, tag);
            return Capture.composable(tag, args[1], env);
        }
    }

    /**
     * {@code (%srfi-226-call-in k proc objs)}: as {@code %apply-continuation}, but in the reinstated
     * continuation, {@code proc} is called with {@code objs}.
     */
    static final class CallIn extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return request((Continuation) args[1], args[2], args[3], SchemeContext.get(this).getDynamicEnv());
        }

        @TruffleBoundary
        private static Object request(Continuation k, Object procedure, Object objs, DynEnv env) {
            Object[] values = Lists.toArray("call-in-continuation", 3, objs);
            Object[] call = new Object[values.length + 1];
            call[0] = procedure;
            System.arraycopy(values, 0, call, 1, values.length);
            TailCall value = new TailCall(procedure, call);
            return k.composable ? Capture.reinstate(k, value, env) : Capture.apply(k, value, env);
        }
    }
}
