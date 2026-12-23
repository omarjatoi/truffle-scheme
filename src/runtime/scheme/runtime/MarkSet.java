package scheme.runtime;

import java.util.ArrayList;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

import scheme.runtime.value.SConstant;
import scheme.runtime.value.SPair;
import scheme.runtime.value.SVector;

/**
 * A continuation mark set of SRFI 226 (design.md D4, "SRFI 226 and 248"): the marks of a
 * continuation's frames, as they were when it was made, down to a prompt. The frames' nodes are
 * immutable ({@link MarkFrame}), so the set is where to start and to stop in their chain.
 */
@ExportLibrary(InteropLibrary.class)
public final class MarkSet implements TruffleObject {

    private final MarkFrame top;
    /** The first node outside the set, the frame's that waits for the prompt; or null, for a root prompt. */
    private final MarkFrame end;

    private MarkSet(MarkFrame top, MarkFrame end) {
        this.top = top;
        this.end = end;
    }

    /** The marks of the frames in {@code env}, inside the prompt that was entered in {@code prompt}. */
    public static MarkSet of(DynEnv env, DynEnv prompt) {
        return new MarkSet(env.marks, prompt.marks);
    }

    /**
     * The marks of every frame in {@code env}: for a search up to the nearest default prompt, which
     * stops there by itself, and needn't look for it first.
     */
    public static MarkSet all(DynEnv env) {
        return new MarkSet(env.marks, null);
    }

    /** {@code f}, or null if a search up to {@code tag}'s nearest prompt ends before it. */
    private MarkFrame inside(MarkFrame f, PromptTag tag) {
        return f == end || f == null || f.lookup(MarkFrame.PROMPT, null) == tag ? null : f;
    }

    /**
     * For each frame with a mark for one of {@code keys}, up to {@code tag}'s nearest prompt in the
     * set if there is one, innermost first: a new vector of its marks for them, {@code otherwise}
     * where it has none.
     */
    @TruffleBoundary
    public Object vectors(Object[] keys, Object otherwise, PromptTag tag) {
        ArrayList<Object> found = new ArrayList<>();
        for (MarkFrame f = inside(top, tag); f != null; f = inside(f.below, tag)) {
            Object[] values = new Object[keys.length];
            boolean any = false;
            for (int i = 0; i < keys.length; i++) {
                Object value = f.lookup(keys[i], MarkFrame.NONE);
                any |= value != MarkFrame.NONE;
                values[i] = value == MarkFrame.NONE ? otherwise : value;
            }
            if (any) {
                found.add(SVector.of(values, false));
            }
        }
        return list(found);
    }

    /** Each frame's mark for {@code key}, up to {@code tag}'s nearest prompt in the set, innermost first. */
    @TruffleBoundary
    public Object values(Object key, PromptTag tag) {
        ArrayList<Object> found = new ArrayList<>();
        for (MarkFrame f = inside(top, tag); f != null; f = inside(f.below, tag)) {
            Object value = f.lookup(key, MarkFrame.NONE);
            if (value != MarkFrame.NONE) {
                found.add(value);
            }
        }
        return list(found);
    }

    /** The first of {@link #values}, or {@code otherwise}. */
    @TruffleBoundary
    public Object first(Object key, Object otherwise, PromptTag tag) {
        for (MarkFrame f = inside(top, tag); f != null; f = inside(f.below, tag)) {
            Object value = f.lookup(key, MarkFrame.NONE);
            if (value != MarkFrame.NONE) {
                return value;
            }
        }
        return otherwise;
    }

    private static Object list(ArrayList<Object> elements) {
        Object list = SConstant.EMPTY_LIST;
        for (int i = elements.size() - 1; i >= 0; i--) {
            list = new SPair(elements.get(i), list);
        }
        return list;
    }

    // Interop (design.md D10): an opaque value.

    @ExportMessage
    boolean hasLanguageId() {
        return true;
    }

    @ExportMessage
    String getLanguageId() {
        return SchemeLanguage.ID;
    }

    @ExportMessage
    Object toDisplayString(@SuppressWarnings("unused") boolean allowSideEffects) {
        return InteropValues.display(this);
    }
}
