package scheme.runtime;

import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

/**
 * A continuation prompt tag of SRFI 226 (design.md D4, "SRFI 226 and 248"): an opaque value, equal
 * only to itself. {@code name} is a symbol for printing it, or null.
 */
@ExportLibrary(InteropLibrary.class)
public final class PromptTag implements TruffleObject {

    /** {@code (default-continuation-prompt-tag)}: the root prompt's, and {@code call/cc}'s. */
    public static final PromptTag DEFAULT = new PromptTag(null, false);

    public final Object name;
    /**
     * Whether its prompt is {@code call-with-continuation-barrier}'s, which has a tag of its own: no
     * continuation that contains it can be reinstated.
     */
    final boolean barrier;

    private PromptTag(Object name, boolean barrier) {
        this.name = name;
        this.barrier = barrier;
    }

    /** A new tag; {@code name} may be null. */
    public static PromptTag create(Object name) {
        return new PromptTag(name, false);
    }

    /** The tag of a new continuation barrier: no program sees it. */
    public static PromptTag barrier() {
        return new PromptTag(null, true);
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
