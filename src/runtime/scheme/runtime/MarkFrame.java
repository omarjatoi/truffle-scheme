package scheme.runtime;

import java.util.ArrayList;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.value.SConstant;
import scheme.runtime.value.SPair;

/**
 * PROTOTYPE (M15-58): the continuation marks of one continuation frame, and those of the frames
 * outside it ({@link #below}). Immutable: setting a mark makes a new {@code MarkFrame}.
 * {@link #owner} is the frame's identity: the arguments array of the frame whose call site the
 * continuation frame waits at (every copy of a suspended frame shares it), or that of the prompt
 * that stands in for it.
 */
public final class MarkFrame {

    public final Object owner;
    /** A Scheme alist of this frame's marks. */
    public final Object marks;
    public final MarkFrame below;

    MarkFrame(Object owner, Object marks, MarkFrame below) {
        this.owner = owner;
        this.marks = marks;
        this.below = below;
    }

    static MarkFrame push(Object owner, Object key, Object value, MarkFrame below) {
        return new MarkFrame(owner, new SPair(new SPair(key, value), SConstant.EMPTY_LIST), below);
    }

    @TruffleBoundary
    MarkFrame with(Object key, Object value) {
        Object rest = SConstant.EMPTY_LIST;
        for (Object l = marks; l instanceof SPair p; l = p.cdr) {
            SPair entry = (SPair) p.car;
            if (entry.car != key) {
                rest = new SPair(entry, rest);
            }
        }
        return new MarkFrame(owner, new SPair(new SPair(key, value), rest), below);
    }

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

    private static final Object NONE = new Object();

    /** The values for {@code key}, innermost frame first: {@code continuation-mark-set->list}. */
    @TruffleBoundary
    public static Object valuesOf(MarkFrame frames, Object key) {
        ArrayList<Object> values = new ArrayList<>();
        for (MarkFrame f = frames; f != null; f = f.below) {
            Object v = f.lookup(key, NONE);
            if (v != NONE) {
                values.add(v);
            }
        }
        Object list = SConstant.EMPTY_LIST;
        for (int i = values.size() - 1; i >= 0; i--) {
            list = new SPair(values.get(i), list);
        }
        return list;
    }

    /** How many frames have marks. */
    public static long depth(MarkFrame frames) {
        long n = 0;
        for (MarkFrame f = frames; f != null; f = f.below) {
            n++;
        }
        return n;
    }

    /**
     * What a {@code %mark-frame} or {@code %immediate-mark} tail call requests: element 0 of its
     * arguments, which only trampolines see (never a Scheme value).
     */
    public enum Request {
        MARK,
        IMMEDIATE
    }

    /**
     * Pops the innermost frame's marks if {@code owner} owns them: its call has returned (the
     * trampoline that pushed them got a value, or a driver resumes the frame).
     */
    static void popIfOwned(SchemeContext context, Object owner) {
        DynEnv env = context.getDynamicEnv();
        MarkFrame top = env.marks;
        if (top != null && top.owner == owner) {
            context.setDynamicEnv(env.withMarks(top.below));
        }
    }
}
