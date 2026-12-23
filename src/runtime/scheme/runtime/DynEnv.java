package scheme.runtime;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

import scheme.runtime.value.SConstant;

/**
 * The dynamic environment (design.md "Dynamic environment"): one immutable record per state, held in
 * a per-context slot ({@link SchemeContext#getDynamicEnv()}). Every continuation captures the
 * current one (M2-02); every change of control goes through {@code rewind} (M2-04).
 */
@ExportLibrary(InteropLibrary.class)
public final class DynEnv implements TruffleObject {

    public static final DynEnv INITIAL = new DynEnv(SConstant.EMPTY_LIST, SConstant.EMPTY_LIST, SConstant.EMPTY_LIST, null, null);

    /** A Scheme list: the dynamic-wind winders in effect, innermost first. */
    public final Object winders;
    /** A Scheme list: parameter bindings (parameterize). */
    public final Object parameterization;
    /** A Scheme list: exception handlers (with-exception-handler), innermost first. */
    public final Object handlers;
    /**
     * The continuation marks of the current continuation, innermost frame first, or null: a
     * {@link MarkFrame} per continuation frame that has marks (design.md D4, "SRFI 226 and 248").
     */
    public final MarkFrame marks;

    /**
     * The environment this one extends ({@link #outer()}), or for a composable continuation's copy
     * of an environment ({@link Continuation#onto}), a {@link Copied}; null for a root prompt's.
     */
    private final Object outer;

    /** What a copy extends, and the environment it is a copy of. */
    private record Copied(DynEnv outer, DynEnv origin) {
    }

    private DynEnv(Object winders, Object parameterization, Object handlers, MarkFrame marks, Object outer) {
        this.winders = winders;
        this.parameterization = parameterization;
        this.handlers = handlers;
        this.marks = marks;
        this.outer = outer;
    }

    /**
     * The environment that {@code dynamic-wind}, {@code with-exception-handler},
     * {@code parameterize} or a mark installed this one in, and goes back to when it returns: found
     * from the current one, not kept by the form's frame, because a composable continuation's copy
     * of the frame goes back to another ({@link Continuation#onto}). Null for a root prompt's.
     */
    public DynEnv outer() {
        return outer instanceof Copied c ? c.outer : (DynEnv) outer;
    }

    /** This environment, or if it is a copy, the one that was captured. */
    DynEnv origin() {
        return outer instanceof Copied c ? c.origin : this;
    }

    /** A form's environment, installed in this one. The frames' marks go on. */
    public DynEnv extend(Object newWinders, Object newParameterization, Object newHandlers) {
        return new DynEnv(newWinders, newParameterization, newHandlers, marks, this);
    }

    /** This environment with a frame's marks pushed: {@code newMarks}, over its own. */
    DynEnv push(MarkFrame newMarks) {
        return new DynEnv(winders, parameterization, handlers, newMarks, this);
    }

    /** This environment with {@code newMarks} in the place of its marks. */
    DynEnv replace(MarkFrame newMarks) {
        return new DynEnv(winders, parameterization, handlers, newMarks, outer);
    }

    /** A copy of {@code original}, which extended another environment, that extends this one. */
    DynEnv copy(DynEnv original, Object newWinders, Object newParameterization, Object newHandlers, MarkFrame newMarks) {
        return new DynEnv(newWinders, newParameterization, newHandlers, newMarks, new Copied(this, original.origin()));
    }

    /**
     * What a root prompt inside another one's extent starts in (a callback from foreign code, a
     * program an embedder runs in one): this environment with {@code newHandlers}, but none of the
     * marks and prompts outside it, which nothing inside can reach.
     */
    DynEnv root(Object newHandlers) {
        return outer == null && newHandlers == handlers ? this : new DynEnv(winders, parameterization, newHandlers, null, null);
    }

    /**
     * The environment {@code tag}'s nearest SRFI 226 prompt was entered in, looking outward from this
     * one, or null: the default prompt may then be the root prompt's (design.md D4, "SRFI 226 and
     * 248": a prompt is a mark on the frame that installed it).
     */
    @TruffleBoundary
    public DynEnv prompt(PromptTag tag) {
        for (DynEnv e = this; e.outer != null; e = e.outer()) {
            if (e.promptHere() == tag) {
                return e;
            }
        }
        return null;
    }

    /** The tag of the prompt entered in this environment, or null. */
    PromptTag promptHere() {
        return outer == null || marks == null || marks == outer().marks ? null : (PromptTag) marks.lookup(MarkFrame.PROMPT, null);
    }

    /** The root prompt's environment: the outermost. */
    @TruffleBoundary
    public DynEnv root() {
        DynEnv e = this;
        while (e.outer != null) {
            e = e.outer();
        }
        return e;
    }

    /** The nearest environment outward from this one that is a copy of {@code env}, or {@code env}. */
    @TruffleBoundary
    DynEnv copyOf(DynEnv env) {
        for (DynEnv e = this; e != null; e = e.outer()) {
            if (e.origin() == env.origin()) {
                return e;
            }
        }
        return env;
    }

    // Interop (design.md D10).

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
