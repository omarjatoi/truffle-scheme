package scheme.runtime;

import com.oracle.truffle.api.Assumption;
import com.oracle.truffle.api.CompilerDirectives.CompilationFinal;
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.Truffle;

import scheme.runtime.value.SSymbol;

/**
 * A global variable (design.md D7). Compiled code treats the value as a constant while
 * {@link #getStable()} holds; any redefinition or {@code set!} invalidates it for good, after which
 * reads go through the field.
 */
public final class GlobalCell {

    public final SSymbol name;
    /** null while unbound. */
    private Object value;
    private final Assumption stable;
    /**
     * The value while {@link #stable} holds, a constant in compiled code; null while unbound, and
     * once the assumption is invalid, so that nothing keeps the old value (design.md D7).
     */
    @CompilationFinal private Object stableValue;
    /** See {@link #isFixed()}. */
    private boolean fixed;

    GlobalCell(SSymbol name) {
        this.name = name;
        this.stable = Truffle.getRuntime().createAssumption("global " + name);
    }

    public Assumption getStable() {
        return stable;
    }

    /**
     * Whether the cell's value can never change: a primitive's own cell, in the primitives'
     * namespace (r7rs %primitives), bound when the context starts. Programs, libraries and the REPL
     * import it but can't assign it (a syntax error) or redefine it (a definition makes a new
     * variable, design.md D15), so the compiler may compile a call of it to an operation of its own
     * (plan.md M7-03, {@code Intrinsics}). Defining or assigning it is an internal error.
     */
    public boolean isFixed() {
        return fixed;
    }

    /** Makes the bound cell {@linkplain #isFixed() fixed}. */
    void fix() {
        assert value != null;
        fixed = true;
    }

    /** The value if the variable is bound and {@link #getStable()} is valid, a compile-time constant; else null. */
    Object stableValue() {
        return stableValue;
    }

    /** The value, or null if unbound. */
    public Object valueOrNull() {
        return value;
    }

    public Object read() {
        Object v = value;
        if (v == null) {
            throw unbound();
        }
        return v;
    }

    @TruffleBoundary
    public void define(Object newValue) {
        if (fixed) {
            throw fixedChanged();
        }
        if (value == null) {
            // Unbound, so nothing has read a stable value yet: a variable that is bound stays bound.
            stableValue = newValue;
        } else {
            invalidate("redefined");
        }
        value = newValue;
    }

    /**
     * {@code set!}. Not a boundary: in compiled code an assignment is a store to the field, and only
     * invalidating the assumption is runtime code, behind its {@code isValid} test, which compiled
     * code reads as a constant (design.md D7). The first assignment
     * invalidates the code that assumed the value, this code too if it reads the variable, and code
     * compiled after it has no call left. As a boundary, every {@code set!} of a global in compiled
     * code was a call into the runtime.
     */
    public void set(Object newValue) {
        if (value == null) {
            throw unbound();
        }
        if (fixed) {
            throw fixedChanged();
        }
        if (stable.isValid()) {
            invalidate("assigned");
        }
        value = newValue;
    }

    @TruffleBoundary
    private void invalidate(String reason) {
        stable.invalidate(reason);
        stableValue = null;
    }

    /** An internal error, never a Scheme one (design.md D8): the expander lets no code change it. */
    @TruffleBoundary
    private IllegalStateException fixedChanged() {
        return new IllegalStateException("the primitive " + name + " can't be redefined or assigned");
    }

    @TruffleBoundary
    private SchemeError unbound() {
        return SchemeError.of("unbound variable", name);
    }
}
