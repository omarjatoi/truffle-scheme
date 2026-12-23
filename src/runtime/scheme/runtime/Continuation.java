package scheme.runtime;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.IdentityHashMap;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

import scheme.runtime.value.SClosure;
import scheme.runtime.value.SErrorObject;
import scheme.runtime.value.SPair;

/**
 * A captured continuation: its segments and flattened prompts (innermost first) and the dynamic
 * environment at capture time. A full continuation (call/cc) reaches the program's root prompt and
 * replaces the current continuation when invoked; a composable one (delimited capture, D4) ends at a
 * prompt and is pushed onto the current continuation when invoked, returning to the caller.
 *
 * <p>A continuation's segments are shared: they are never resumed in place, every resume copies
 * the frame (design.md "Continuations", AGENTS.md rule 3), so a continuation can be invoked any
 * number of times. Making one ({@link #capture}) therefore makes every segment there is shared.
 */
@ExportLibrary(InteropLibrary.class)
public final class Continuation implements TruffleObject {

    public final SegmentList segments;
    public final DynEnv dynEnv;
    public final boolean composable;
    /** How many foreign calls were on the stack when it was captured (design.md D20). */
    private final int foreignDepth;

    /**
     * The SRFI 226 prompt it was captured up to, or null: a full continuation's, the root prompt; a
     * {@code guard}'s, invoked only in the dynamic environment it was captured in.
     */
    private final Delimiter delimiter;

    /** A prompt's tag, and the dynamic environment it was entered in. */
    record Delimiter(PromptTag tag, DynEnv env) {
    }

    private Continuation(SegmentList segments, DynEnv dynEnv, boolean composable, int foreignDepth, Delimiter delimiter) {
        this.segments = segments;
        this.dynEnv = dynEnv;
        this.composable = composable;
        this.foreignDepth = foreignDepth;
        this.delimiter = delimiter;
    }

    /** The tag of the prompt it was captured up to: the default one, unless SRFI 226 gave another. */
    PromptTag tag() {
        return delimiter == null ? PromptTag.DEFAULT : delimiter.tag;
    }

    /**
     * The continuation a {@code %receive}'s procedure reinstates (control.scm's
     * {@code %receive}, the one kind of procedure that is a continuation), or null.
     */
    public static Continuation of(Object procedure, SchemeContext context) {
        return procedure instanceof SClosure c && c.callTarget == context.continuationTarget ? (Continuation) c.captured[0] : null;
    }

    /**
     * This continuation, as it is to be reinstated in {@code context}'s current dynamic environment
     * (design.md D4, "SRFI 226 and 248"): itself, in the environment it was captured in, unless SRFI
     * 226 is in use. Then a composable continuation goes onto the current environment, and a full one
     * onto that of its tag's nearest prompt, where it was captured inside another. Raises a
     * {@code &continuation} violation if there is no such prompt, or a continuation barrier would be
     * reinstated.
     */
    @TruffleBoundary
    public Continuation here(SchemeContext context) {
        checkInvocable(context);
        DynEnv current = context.getDynamicEnv();
        if (composable) {
            return delimiter == null ? this : onto(current);
        }
        PromptTag tag = tag();
        DynEnv prompt = current.prompt(tag);
        if (prompt == null && tag != PromptTag.DEFAULT) {
            throw violation("the current continuation has no prompt with the continuation's tag", tag);
        }
        boolean samePrompt = prompt == (delimiter == null ? null : delimiter.env);
        for (DynEnv e = dynEnv; e != null && (delimiter == null || e != delimiter.env); e = e.outer()) {
            PromptTag barrier = e.promptHere();
            if (barrier != null && barrier.barrier && !(samePrompt && current.prompt(barrier) != null)) {
                throw violation("the continuation would reinstate a continuation barrier", tag);
            }
        }
        return samePrompt ? this : onto(prompt != null ? prompt : current.root());
    }

    /**
     * Whether the continuation in {@code env}, up to its nearest default prompt (where
     * {@code call/cc}'s ends), has {@code tag}'s prompt: {@code continuation-prompt-available?}.
     */
    @TruffleBoundary
    public static boolean hasPrompt(PromptTag tag, DynEnv env) {
        for (DynEnv e = env; e.outer() != null; e = e.outer()) {
            PromptTag here = e.promptHere();
            if (here == tag || here == PromptTag.DEFAULT) {
                return here == tag;
            }
        }
        return tag == PromptTag.DEFAULT;
    }

    /** Whether this continuation has {@code tag}'s prompt, or is a full one captured up to it. */
    @TruffleBoundary
    public boolean hasPrompt(PromptTag tag) {
        if (!composable && tag() == tag) {
            return true;
        }
        for (DynEnv e = dynEnv; e != null && (delimiter == null || e != delimiter.env); e = e.outer()) {
            if (e.promptHere() == tag) {
                return true;
            }
        }
        return false;
    }

    /**
     * The marks of this continuation's frames, up to {@code tag}'s nearest prompt in it, or to the one
     * it was captured up to. Raises a violation if neither is there.
     */
    @TruffleBoundary
    public MarkSet marks(PromptTag tag) {
        DynEnv end = delimiter == null ? dynEnv.root() : delimiter.env;
        DynEnv e = dynEnv;
        for (; e != end && e.outer() != null; e = e.outer()) {
            if (e.promptHere() == tag) {
                return MarkSet.of(dynEnv, e);
            }
        }
        if (tag() != tag) {
            throw violation("continuation-marks: the continuation has no prompt with this tag", tag);
        }
        // Not come to: captured in an after-thunk that a jump out of the prompt runs (onto).
        return MarkSet.of(dynEnv, e == end ? end : dynEnv);
    }

    /**
     * Raises a violation if a continuation barrier is between {@code env} and {@code prompt}, which
     * a composable continuation would then reinstate wherever it is applied.
     */
    @TruffleBoundary
    public static void checkNoBarrier(DynEnv env, DynEnv prompt, PromptTag tag) {
        for (DynEnv e = env; e != prompt; e = e.outer()) {
            PromptTag here = e.promptHere();
            if (here != null && here.barrier) {
                throw violation("call-with-composable-continuation: the continuation contains a continuation barrier", tag);
            }
        }
    }

    /** A {@code &continuation} violation (design.md D8) about the prompt with {@code tag}. */
    @TruffleBoundary
    public static SchemeError violation(String message, PromptTag tag) {
        return SchemeError.of(SErrorObject.Kind.CONTINUATION, message, tag);
    }

    /**
     * A copy of this continuation whose dynamic environment extends {@code target} instead of its
     * prompt's: each environment installed between the prompt and the capture, outermost first, is
     * installed again over it, with the winders, parameterization, handlers and marks it added; and
     * its frames are other activations ({@link Capture.Segment#again}), which own the marks' copies.
     * So a continuation applied within its own extent, or in another one, leaves each environment to
     * the frame that installed its copy ({@link DynEnv#outer}), and its last frame leaves
     * {@code target} to the application. No Java recursion (AGENTS.md rule 4).
     */
    private Continuation onto(DynEnv target) {
        ArrayDeque<DynEnv> installed = new ArrayDeque<>();
        DynEnv end = delimiter == null ? null : delimiter.env;
        DynEnv from = dynEnv;
        for (; from != end && from.outer() != null; from = from.outer()) {
            installed.push(from);
        }
        if (end != null && from != end) {
            // Captured in an after-thunk that a jump out of the prompt runs: nothing is installed in
            // the prompt any more.
            installed.clear();
            from = dynEnv;
        }
        IdentityHashMap<Object, Object> owners = new IdentityHashMap<>();
        IdentityHashMap<DynEnv, DynEnv> copies = new IdentityHashMap<>();
        ArrayList<Object> items = new ArrayList<>();
        for (SegmentList l = segments; l != null; l = l.tail) {
            if (l.head instanceof Capture.Segment segment) {
                Capture.Segment copy = segment.again();
                owners.put(segment.arguments(), copy.arguments());
                items.add(copy);
            } else {
                owners.put(PromptDriver.ownerOf(l.head), new Object());
                items.add(l.head);
            }
        }
        // The marks of a frame that isn't in the continuation: the prompt's, whose body set them in
        // tail position. The frame that has the prompt's place owns them (the marker added below).
        Object body = null;
        copies.put(from, target);
        DynEnv outer = from;
        DynEnv outerCopy = target;
        while (!installed.isEmpty()) {
            DynEnv env = installed.pop();
            MarkFrame marks = outerCopy.marks;
            if (env.marks != outer.marks) {
                Object owner = owners.get(env.marks.owner);
                if (owner == null) {
                    body = body == null ? new Object() : body;
                    owner = body;
                }
                marks = new MarkFrame(owner, env.marks.marks, env.marks.below == outer.marks ? outerCopy.marks : env.marks.below);
            }
            // One that changes nothing is a parameterize's without bindings, which installs the whole
            // parameterization all the same, as SRFI 226's mark holds it.
            boolean unchanged = env.winders == outer.winders && env.handlers == outer.handlers && env.marks == outer.marks;
            outerCopy = outerCopy.extend(env.winders == outer.winders ? outerCopy.winders : winders(env.winders, outer, outerCopy),
                            env.parameterization == outer.parameterization && !unchanged ? outerCopy.parameterization : env.parameterization,
                            env.handlers == outer.handlers ? outerCopy.handlers : env.handlers, marks);
            outer = env;
            copies.put(outer, outerCopy);
        }
        SegmentList list = body == null ? null : new SegmentList(new Capture.PromptMarker(new Object(), target, false, body), null);
        for (int i = items.size() - 1; i >= 0; i--) {
            Object item = items.get(i);
            if (item instanceof Capture.PromptMarker marker) {
                item = new Capture.PromptMarker(marker.tag(), copies.getOrDefault(marker.dynEnv(), marker.dynEnv()), marker.raisesInside(), owners.get(PromptDriver.ownerOf(marker)));
            }
            list = new SegmentList(item, list);
        }
        return new Continuation(list, outerCopy, composable, foreignDepth, delimiter);
    }

    /** {@code winders}, one winder over {@code outer}'s, over {@code copy}'s instead (control.scm: (before after . outer)). */
    private static Object winders(Object winders, DynEnv outer, DynEnv copy) {
        if (winders instanceof SPair l && l.cdr == outer.winders && l.car instanceof SPair winder && winder.cdr instanceof SPair rest) {
            return new SPair(new SPair(winder.car, new SPair(rest.car, copy)), copy.winders);
        }
        return winders;
    }

    /**
     * Raises the error unless this continuation can be invoked here (design.md D20, "Continuations
     * across foreign frames"): with another number of foreign calls on the stack than when it was
     * captured, it would escape through foreign frames, or resume a callback whose foreign call has
     * returned. Checked before the rewind, so no {@code dynamic-wind} thunk runs first.
     */
    public void checkInvocable(SchemeContext context) {
        if (foreignDepth != context.foreignDepth) {
            throw crossesForeignFrame(foreignDepth < context.foreignDepth);
        }
    }

    @TruffleBoundary
    private static SchemeError crossesForeignFrame(boolean outward) {
        return new SchemeError(outward ? "continuation would escape through a foreign frame: it was captured outside the foreign call that this code runs in"
                        : "continuation would resume a foreign frame that has returned: it was captured in a callback from foreign code");
    }

    /**
     * A continuation of {@code segments}: the only way to make one, so that no segment a driver
     * resumes in place is ever reachable from a continuation (design.md "Owned segments").
     */
    static Continuation capture(SegmentList segments, DynEnv dynEnv, boolean composable, Delimiter delimiter, SchemeContext context) {
        context.shareSegments();
        return new Continuation(segments, dynEnv, composable, context.foreignDepth, delimiter);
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
        return "#<continuation>";
    }
}
