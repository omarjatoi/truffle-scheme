package scheme.runtime.value;

import java.util.Arrays;

import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

import scheme.runtime.InteropValues;
import scheme.runtime.SchemeLanguage;

/**
 * A box of SRFI 111 and SRFI 195 (design.md D21, "Boxes"): a type of its own, holding the number of
 * values it was made with, which never changes. A box of one value, SRFI 111's, keeps it in a field;
 * a box of zero or several, SRFI 195's, in an array that no one else holds. Not D2's
 * {@link scheme.runtime.Box}, the storage of a variable, which no program sees.
 */
@ExportLibrary(InteropLibrary.class)
public final class SBox implements TruffleObject {

    /** The value of a box of one value. */
    private Object value;
    /** The values of a box of zero or several, or null for a box of one. */
    private final Object[] values;

    /** A box of one value. */
    public SBox(Object value) {
        this.value = value;
        this.values = null;
    }

    private SBox(Object[] values) {
        this.values = values;
    }

    /** A box of {@code args} from {@code from} on (a primitive's arguments). */
    public static SBox of(Object[] args, int from) {
        return args.length - from == 1 ? new SBox(args[from]) : new SBox(Arrays.copyOfRange(args, from, args.length));
    }

    /** The number of values in the box. */
    public int arity() {
        return values == null ? 1 : values.length;
    }

    /** The box's values, as {@code values} returns them: one as itself, else a new {@link MultipleValues}. */
    public Object unbox() {
        return values == null ? value : new MultipleValues(values.clone());
    }

    /**
     * Sets the box's values to {@code args} from {@code from} on, whose number is the box's
     * {@link #arity}.
     */
    public void set(Object[] args, int from) {
        if (values == null) {
            value = args[from];
        } else {
            System.arraycopy(args, from, values, 0, values.length);
        }
    }

    /** The value at {@code index}, below the box's {@link #arity}. */
    public Object get(int index) {
        return values == null ? value : values[index];
    }

    /** Sets the value at {@code index}, below the box's {@link #arity}. */
    public void set(int index, Object newValue) {
        if (values == null) {
            value = newValue;
        } else {
            values[index] = newValue;
        }
    }

    // Interop (design.md D10): an opaque value, of the meta object box.

    @ExportMessage
    boolean hasLanguageId() {
        return true;
    }

    @ExportMessage
    String getLanguageId() {
        return SchemeLanguage.ID;
    }

    @ExportMessage
    boolean hasMetaObject() {
        return true;
    }

    @ExportMessage
    Object getMetaObject() {
        return SchemeType.BOX;
    }

    @ExportMessage
    Object toDisplayString(@SuppressWarnings("unused") boolean allowSideEffects) {
        return InteropValues.display(this);
    }
}
