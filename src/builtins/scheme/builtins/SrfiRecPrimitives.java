package scheme.builtins;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
import scheme.runtime.SchemeError;
import scheme.runtime.value.SBox;
import scheme.runtime.value.SConstant;

/**
 * The Java primitives of the SRFI group REC (docs/srfi.md, "Groups and order"; AGENTS.md "Areas").
 * Each is named {@code %srfi-<N>-<name>}, for its SRFI's number, and its library renames it on
 * export (design.md D21). Leaves only, as every primitive (AGENTS.md rule 1).
 *
 * <p>
 * SRFI 111's and SRFI 195's boxes (plan.md M15-52; design.md D21, "Boxes"), {@link SBox}es: (srfi
 * 111) and (srfi 195) export the same {@code box}, {@code box?}, {@code unbox} and
 * {@code set-box!}, which SRFI 195 makes aware of multiple values, and (srfi 195) its
 * {@code box-arity}, {@code unbox-value} and {@code set-box-value!}. A box's number of values never
 * changes: {@code set-box!} with another number is an error, as SRFI 195 says.
 */
final class SrfiRecPrimitives {

    private SrfiRecPrimitives() {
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
        // SRFI 111, Boxes, with SRFI 195's multiple values
        BOX("%srfi-111-box", 0, -1, Result.NEW_OBJECT),
        IS_BOX("%srfi-111-box?", 1, 1),
        UNBOX("%srfi-111-unbox", 1, 1),
        SET_BOX("%srfi-111-set-box!", 1, -1),
        // SRFI 195, Multiple-value boxes
        BOX_ARITY("%srfi-195-box-arity", 1, 1),
        UNBOX_VALUE("%srfi-195-unbox-value", 2, 2),
        SET_BOX_VALUE("%srfi-195-set-box-value!", 3, 3);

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
                case BOX:
                    return new MakeBox();
                case IS_BOX:
                    return new IsBox();
                case UNBOX:
                    return new Unbox();
                case SET_BOX:
                    return new SetBox();
                case BOX_ARITY:
                    return new BoxArity();
                case UNBOX_VALUE:
                    return new UnboxValue();
                case SET_BOX_VALUE:
                    return new SetBoxValue();
                default:
                    throw new IllegalStateException(name());
            }
        }
    }

    // ---- SRFI 111 and 195: boxes -----------------------------------------------------------------

    /** {@code x}, argument 1 of {@code who}, as a box. */
    static SBox box(String who, Object x) {
        if (x instanceof SBox b) {
            return b;
        }
        throw ControlPrimitives.notA(who, 1, "box", x);
    }

    /**
     * {@code index}, argument 2 of {@code who}, as an index of the box's values: an exact integer
     * below its arity (SRFI 195: "It is an error if i is not an exact integer between 0 and n - 1").
     */
    static int index(String who, SBox box, Object index) {
        if (index instanceof Long i && i >= 0 && i < box.arity()) {
            return (int) (long) i;
        }
        throw outOfRange(who, box, index);
    }

    @TruffleBoundary
    private static SchemeError outOfRange(String who, SBox box, Object index) {
        return SchemeError.argument(who, 2, SchemeError.index(0, box.arity() - 1L), index);
    }

    /** {@code (box value ...)}: a new box of the values (SRFI 111, SRFI 195). */
    static final class MakeBox extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return SBox.of(args, 1);
        }
    }

    /** {@code (box? obj)}. */
    static final class IsBox extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return args[1] instanceof SBox;
        }
    }

    /** {@code (unbox box)}: the box's values. */
    static final class Unbox extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return box("unbox", args[1]).unbox();
        }
    }

    /** {@code (set-box! box value ...)}: as many values as the box holds (SRFI 195). */
    static final class SetBox extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            SBox box = box("set-box!", args[1]);
            if (args.length - 2 != box.arity()) {
                throw arityMismatch(box, args.length - 2);
            }
            box.set(args, 2);
            return SConstant.UNSPECIFIED;
        }

        @TruffleBoundary
        private static SchemeError arityMismatch(SBox box, int count) {
            int arity = box.arity();
            return SchemeError.of("set-box!: the box holds " + arity + (arity == 1 ? " value" : " values") + ", not " + count, box);
        }
    }

    /** {@code (box-arity box)}: the number of values in the box (SRFI 195). */
    static final class BoxArity extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return (long) box("box-arity", args[1]).arity();
        }
    }

    /** {@code (unbox-value box i)}: the box's value at i (SRFI 195). */
    static final class UnboxValue extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            SBox box = box("unbox-value", args[1]);
            return box.get(index("unbox-value", box, args[2]));
        }
    }

    /** {@code (set-box-value! box i obj)}: sets the box's value at i (SRFI 195). */
    static final class SetBoxValue extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            SBox box = box("set-box-value!", args[1]);
            box.set(index("set-box-value!", box, args[2]), args[3]);
            return SConstant.UNSPECIFIED;
        }
    }
}
