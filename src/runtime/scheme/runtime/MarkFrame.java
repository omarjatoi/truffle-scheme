package scheme.runtime;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.value.SConstant;
import scheme.runtime.value.SPair;

/**
 * The continuation marks of one continuation frame (SRFI 226), and through {@link #below} those of
 * the frames outside it: a node of the persistent chain {@link DynEnv#marks} heads (design.md D4,
 * "SRFI 226 and 248"). Immutable: setting a mark makes a new node, so a capture that records the
 * dynamic environment records its frames' marks, and a shared segment's marks are shared too
 * (AGENTS.md rule 3).
 *
 * <p>{@link #owner} is the frame's identity: the arguments array of the frame that waits at the
 * non-tail call site whose trampoline makes the frame's tail calls, which every copy of a suspended
 * frame shares ({@code PromptDriver.copy}); or, for a prompt's driver, that of the frame pending
 * first, or of the prompt's own frame ({@code PromptDriver.owner}). A frame has at most one node:
 * the one its call site's loop pushed, which goes when a value comes back to it.
 */
public final class MarkFrame {

    final Object owner;
    /** A Scheme association list, newest first: this frame's marks. */
    final Object marks;
    final MarkFrame below;
    /**
     * The dynamic environment this node was pushed onto, whose marks are {@link #below}: what
     * popping it goes back to, the same object, so that what compares environments by identity
     * ({@code %call/ec}'s escape, design.md "Continuations") sees no change.
     */
    final DynEnv under;

    private MarkFrame(Object owner, Object marks, MarkFrame below, DynEnv under) {
        this.owner = owner;
        this.marks = marks;
        this.below = below;
        this.under = under;
    }

    /** {@code env} with a node of {@code owner}'s on top, its one mark {@code key} to {@code value}. */
    static DynEnv push(DynEnv env, Object owner, Object key, Object value) {
        return env.withMarks(new MarkFrame(owner, new SPair(new SPair(key, value), SConstant.EMPTY_LIST), env.marks, env));
    }

    /** {@code env}, whose top node is this one, with {@code key}'s mark of this frame replaced by {@code value}. */
    DynEnv set(DynEnv env, Object key, Object value) {
        return env.withMarks(new MarkFrame(owner, assoc(marks, key, value), below, under));
    }

    @TruffleBoundary
    private static Object assoc(Object marks, Object key, Object value) {
        Object rest = SConstant.EMPTY_LIST;
        for (Object l = marks; l instanceof SPair p; l = p.cdr) {
            SPair entry = (SPair) p.car;
            if (entry.car != key) {
                rest = new SPair(entry, rest);
            }
        }
        return new SPair(new SPair(key, value), rest);
    }

    /** The value of this frame's mark for {@code key}, or {@code otherwise}. Keys compare with eq?. */
    @TruffleBoundary
    Object lookup(Object key, Object otherwise) {
        for (Object l = marks; l instanceof SPair p; l = p.cdr) {
            SPair entry = (SPair) p.car;
            if (entry.car == key) {
                return entry.cdr;
            }
        }
        return otherwise;
    }

    /**
     * A value has come back to {@code owner}'s frame: its node, if it has one on top, goes. Back to
     * the environment it was pushed onto if nothing else changed since, else to the current one
     * without it.
     */
    static void pop(SchemeContext context, Object owner) {
        DynEnv env = context.getDynamicEnv();
        MarkFrame top = env.marks;
        if (top != null && top.owner == owner) {
            DynEnv under = top.under;
            context.setDynamicEnv(under.winders == env.winders && under.parameterization == env.parameterization && under.handlers == env.handlers ? under : env.withMarks(top.below));
        }
    }

    /** What {@link #lookup} finds for a frame with no mark for a key: never a Scheme value. */
    private static final Object NONE = new Object();

    /** The values of {@code frames}' marks for {@code key}, innermost frame first. */
    @TruffleBoundary
    public static Object values(MarkFrame frames, Object key) {
        SPair head = null;
        SPair last = null;
        for (MarkFrame f = frames; f != null; f = f.below) {
            Object v = f.lookup(key, NONE);
            if (v != NONE) {
                SPair cell = new SPair(v, SConstant.EMPTY_LIST);
                if (last == null) {
                    head = cell;
                } else {
                    last.cdr = cell;
                }
                last = cell;
            }
        }
        return head == null ? SConstant.EMPTY_LIST : head;
    }

    /** How many frames of {@code frames} have marks. */
    @TruffleBoundary
    public static long depth(MarkFrame frames) {
        long n = 0;
        for (MarkFrame f = frames; f != null; f = f.below) {
            n++;
        }
        return n;
    }

    /**
     * What a {@code %mark-frame} or {@code %immediate-mark} tail call requests: element 0 of its
     * arguments, for the trampoline or driver that makes the current frame's tail calls
     * ({@code Trampoline.mark}). Never a Scheme value.
     */
    public enum Request {
        /** {@code (%mark-frame key value thunk)}: marks the frame, then tail-calls thunk. */
        MARK,
        /** {@code (%immediate-mark key default proc)}: tail-calls proc with the frame's mark, or default. */
        IMMEDIATE
    }
}
