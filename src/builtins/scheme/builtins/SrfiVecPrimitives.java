package scheme.builtins;

import static scheme.runtime.value.SNumericVector.U8;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
import scheme.runtime.SchemeError;
import scheme.runtime.value.SBytevector;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SNumericVector;
import scheme.runtime.value.SPair;
import scheme.runtime.value.SVector;

/**
 * The Java primitives of the SRFI group VEC (docs/srfi.md, "Groups and order"; AGENTS.md "Areas").
 * Each is named {@code %srfi-<N>-<name>}, for its SRFI's number, and its library renames it on
 * export (design.md D21). Leaves only, as every primitive (AGENTS.md rule 1).
 *
 * <p>
 * <b>SRFI 160's homogeneous numeric vectors</b> (design.md D21, "Homogeneous numeric vectors"):
 * for each type, {@link SNumericVector}'s eleven and {@code u8} (a bytevector), the leaves of
 * {@link Op}, each a primitive of its own, {@code %srfi-160-s16vector-ref} and so on, so that a
 * message names the procedure the program called. The {@code u8} ones are those R7RS's bytevector
 * procedures don't already give ({@link Op#u8}). A node holds its type in a final field, which
 * partial evaluation folds, so that its switches over the type ({@link SNumericVector#get},
 * {@link SNumericVector#set}) compile to one case: a type check, an index check and an unboxed
 * array access. A type's primitive takes its type's vectors only, and its elements only: an
 * invalid one is an error, never converted (SRFI 160: "it is an error").
 */
final class SrfiVecPrimitives {

    private SrfiVecPrimitives() {
    }

    /** The types, in the order their primitives are registered: SNumericVector's, then u8. */
    private static final int[] TYPES = {SNumericVector.S8, U8, SNumericVector.U16, SNumericVector.S16, SNumericVector.U32, SNumericVector.S32, SNumericVector.U64,
                    SNumericVector.S64, SNumericVector.F32, SNumericVector.F64, SNumericVector.C64, SNumericVector.C128};

    /** This group's primitives, as {@code Builtins} registers them. */
    static List<PrimitiveSpec> primitives() {
        List<PrimitiveSpec> specs = new ArrayList<>();
        for (int type : TYPES) {
            for (Op op : Op.values()) {
                if (type != U8 || op.u8) {
                    specs.add(new PrimitiveSpec("%srfi-160-" + op.name(type), op.minArgs, op.maxArgs, new Factory(op, type), op.result));
                }
            }
        }
        return specs;
    }

    /**
     * SRFI 160's leaves, for every type: {@code @} in a name is the type's tag. {@code u8}: whether
     * {@code (srfi 160 u8)} has one of its own, as R7RS's bytevectors have none.
     */
    enum Op {
        MAKE("make-@vector", 1, 2, Result.NEW_OBJECT, false),
        VECTOR("@vector", 0, -1, Result.NEW_OBJECT, false),
        IS("@vector?", 1, 1, Result.VALUE, false),
        LENGTH("@vector-length", 1, 1, Result.VALUE, false),
        REF("@vector-ref", 2, 2, Result.VALUE, false),
        SET("@vector-set!", 3, 3, Result.VALUE, false),
        TO_LIST("@vector->list", 1, 3, Result.NEW_LIST, true),
        FROM_LIST("list->@vector", 1, 1, Result.NEW_OBJECT, true),
        COPY("@vector-copy", 1, 3, Result.NEW_OBJECT, false),
        COPY_INTO("@vector-copy!", 3, 5, Result.VALUE, false),
        FILL("@vector-fill!", 2, 4, Result.VALUE, true),
        APPEND("@vector-append", 0, -1, Result.NEW_OBJECT, false),
        TO_VECTOR("@vector->vector", 1, 3, Result.NEW_OBJECT, true),
        FROM_VECTOR("vector->@vector", 1, 3, Result.NEW_OBJECT, true),
        VALID("@?", 1, 1, Result.VALUE, true);

        final String pattern;
        final int minArgs;
        final int maxArgs;
        final Result result;
        final boolean u8;

        Op(String pattern, int minArgs, int maxArgs, Result result, boolean u8) {
            this.pattern = pattern;
            this.minArgs = minArgs;
            this.maxArgs = maxArgs;
            this.result = result;
            this.u8 = u8;
        }

        /** The procedure's name for the type: {@code s16vector-ref}, ... */
        String name(int type) {
            return pattern.replace("@", SNumericVector.tag(type));
        }
    }

    /**
     * A primitive's factory: its operation and type. One class for every primitive, not a lambda
     * each (design.md D17, "The primitives' registry").
     */
    private static final class Factory implements Supplier<PrimitiveNode> {
        private final Op op;
        private final int type;

        Factory(Op op, int type) {
            this.op = op;
            this.type = type;
        }

        @Override
        public PrimitiveNode get() {
            return (PrimitiveNode) node();
        }

        /** The node, typed {@code Object} as the areas' are (BytevectorPrimitives). */
        private Object node() {
            switch (op) {
                case MAKE:
                    return new Make(type, op.name(type));
                case VECTOR:
                    return new Of(type, op.name(type));
                case IS:
                    return new Is(type, op.name(type));
                case LENGTH:
                    return new Length(type, op.name(type));
                case REF:
                    return new Ref(type, op.name(type));
                case SET:
                    return new Set(type, op.name(type));
                case TO_LIST:
                    return new ToList(type, op.name(type));
                case FROM_LIST:
                    return new FromList(type, op.name(type));
                case COPY:
                    return new Copy(type, op.name(type));
                case COPY_INTO:
                    return new CopyInto(type, op.name(type));
                case FILL:
                    return new Fill(type, op.name(type));
                case APPEND:
                    return new Append(type, op.name(type));
                case TO_VECTOR:
                    return new ToVector(type, op.name(type));
                case FROM_VECTOR:
                    return new FromVector(type, op.name(type));
                case VALID:
                    return new Valid(type, op.name(type));
                default:
                    throw new IllegalStateException(op.name());
            }
        }
    }

    /**
     * A node of one type's primitive: the type, a constant of compiled code, and the checks every
     * operation shares, each naming the argument it checks (design.md D8, "Messages").
     */
    abstract static class TypedNode extends PrimitiveNode {
        /** SNumericVector's S8 to C128, or U8. */
        final int type;
        /** The procedure's name, for messages: SRFI 160's ({@code s16vector-ref}, ...). */
        final String who;

        TypedNode(int type, String who) {
            this.type = type;
            this.who = who;
        }

        /** The storage of {@code v} if it is a vector of this type, else null. */
        final Object storageOf(Object v) {
            if (type == U8) {
                return v instanceof SBytevector b ? b.bytes : null;
            }
            return v instanceof SNumericVector n && n.type == type ? n.storage : null;
        }

        /** The storage of argument {@code position}, a vector of this type. */
        final Object storage(int position, Object v) {
            Object s = storageOf(v);
            if (s == null) {
                throw notA(position, v);
            }
            return s;
        }

        /** The storage of argument {@code position}, a mutable vector of this type. */
        final Object mutableStorage(int position, Object v) {
            Object s = storage(position, v);
            if (type == U8 ? ((SBytevector) v).immutable : ((SNumericVector) v).immutable) {
                throw immutable(position, v);
            }
            return s;
        }

        /** A new mutable vector of this type over {@code storage}. */
        final Object wrap(Object storage) {
            if (type == U8) {
                return new SBytevector(CompilerDirectives.castExact(storage, byte[].class));
            }
            return new SNumericVector(type, storage, false);
        }

        /** The index {@code k}, argument {@code position}, below {@code length}. */
        final int index(int position, Object k, int length) {
            if (k instanceof Long i && i >= 0 && i < length) {
                return (int) (long) i;
            }
            throw badIndex(position, k, 0, length - 1L);
        }

        /** The optional start argument at {@code args[i]}: 0 when absent. */
        final int start(Object[] args, int i, int length) {
            if (args.length <= i) {
                return 0;
            }
            if (args[i] instanceof Long k && k >= 0 && k <= length) {
                return (int) (long) k;
            }
            throw badIndex(i, args[i], 0, length);
        }

        /** The optional end argument at {@code args[i]}: {@code length} when absent. */
        final int end(Object[] args, int i, int start, int length) {
            if (args.length <= i) {
                return length;
            }
            if (args[i] instanceof Long k && k >= start && k <= length) {
                return (int) (long) k;
            }
            throw badIndex(i, args[i], start, length);
        }

        /** The longest vector of this type: an array of at most Integer.MAX_VALUE - 8 elements. */
        final int maxLength() {
            return SNumericVector.isComplex(type) ? (Integer.MAX_VALUE - 8) / 2 : Integer.MAX_VALUE - 8;
        }

        @TruffleBoundary
        final SchemeError notA(int position, Object value) {
            return SchemeError.argument(who, position, vectorName(type), value);
        }

        @TruffleBoundary
        final SchemeError immutable(int position, Object value) {
            return SchemeError.argument(who, position, "mutable " + vectorName(type).substring(vectorName(type).indexOf(' ') + 1) + " (it is a literal)", value);
        }

        @TruffleBoundary
        final SchemeError badElement(int position, Object value) {
            return SchemeError.argument(who, position, elementName(type), value);
        }

        @TruffleBoundary
        final SchemeError badElementIn(int position, Object element) {
            return SchemeError.element(who, position, elementName(type), element);
        }

        @TruffleBoundary
        final SchemeError badIndex(int position, Object value, long min, long max) {
            return SchemeError.argument(who, position, SchemeError.index(min, max), value);
        }

        @TruffleBoundary
        final SchemeError tooLong(int position, Object value) {
            return SchemeError.argument(who, position, "length of " + vectorName(type) + " (an exact integer from 0 to " + maxLength() + ")", value);
        }
    }

    /** "an s16vector", "a u16vector", "a bytevector" (u8), ... */
    static String vectorName(int type) {
        if (type == U8) {
            return "a bytevector";
        }
        String tag = SNumericVector.tag(type);
        return (tag.charAt(0) == 's' || tag.charAt(0) == 'f' ? "an " : "a ") + tag + "vector";
    }

    /** "an s16 value (an exact integer from -32768 to 32767)", ... */
    static String elementName(int type) {
        String tag = SNumericVector.tag(type);
        return (tag.charAt(0) == 's' || tag.charAt(0) == 'f' ? "an " : "a ") + tag + " value (" + SNumericVector.elementDescription(type) + ")";
    }

    /** {@code (make-@vector size [fill])}: zeros when {@code fill} is absent. */
    static final class Make extends TypedNode {
        Make(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            if (!(args[1] instanceof Long k) || k < 0 || k > maxLength()) {
                throw tooLong(1, args[1]);
            }
            int n = (int) (long) k;
            Object s = SNumericVector.newStorage(type, n);
            if (args.length > 2) {
                if (!SNumericVector.isValid(type, args[2])) {
                    throw badElement(2, args[2]);
                }
                SNumericVector.fill(type, s, 0, n, args[2]);
            }
            return wrap(s);
        }
    }

    /** {@code (@vector value ...)}. */
    static final class Of extends TypedNode {
        Of(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object s = SNumericVector.newStorage(type, args.length - 1);
            for (int i = 1; i < args.length; i++) {
                if (!SNumericVector.set(type, s, i - 1, args[i])) {
                    throw badElement(i, args[i]);
                }
            }
            return wrap(s);
        }
    }

    /** {@code (@vector? obj)}. */
    static final class Is extends TypedNode {
        Is(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            return storageOf(args[1]) != null;
        }
    }

    /** {@code (@vector-length vec)}. */
    static final class Length extends TypedNode {
        Length(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            return (long) SNumericVector.length(type, storage(1, args[1]));
        }
    }

    /** {@code (@vector-ref vec i)}. */
    static final class Ref extends TypedNode {
        Ref(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object s = storage(1, args[1]);
            int i = index(2, args[2], SNumericVector.length(type, s));
            return SNumericVector.get(type, s, i);
        }
    }

    /** {@code (@vector-set! vec i value)}. */
    static final class Set extends TypedNode {
        Set(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object s = mutableStorage(1, args[1]);
            int i = index(2, args[2], SNumericVector.length(type, s));
            if (!SNumericVector.set(type, s, i, args[3])) {
                throw badElement(3, args[3]);
            }
            return SConstant.UNSPECIFIED;
        }
    }

    /** {@code (@vector->list vec [start [end]])}: a fresh list. */
    static final class ToList extends TypedNode {
        ToList(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object s = storage(1, args[1]);
            int length = SNumericVector.length(type, s);
            int start = start(args, 2, length);
            int end = end(args, 3, start, length);
            return list(type, s, start, end);
        }

        @TruffleBoundary
        private static Object list(int type, Object s, int start, int end) {
            Object list = SConstant.EMPTY_LIST;
            for (int i = end - 1; i >= start; i--) {
                list = new SPair(SNumericVector.get(type, s, i), list);
            }
            return list;
        }
    }

    /** {@code (list->@vector proper-list)}. */
    static final class FromList extends TypedNode {
        FromList(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            return fromList(args[1]);
        }

        @TruffleBoundary
        private Object fromList(Object list) {
            Object[] elements = Lists.toArray(who, 1, list);
            if (elements.length > maxLength()) {
                throw SchemeError.argument(who, 1, "list of at most " + maxLength() + " elements", list);
            }
            Object s = SNumericVector.newStorage(type, elements.length);
            for (int i = 0; i < elements.length; i++) {
                if (!SNumericVector.set(type, s, i, elements[i])) {
                    throw badElementIn(1, elements[i]);
                }
            }
            return wrap(s);
        }
    }

    /** {@code (@vector-copy vec [start [end]])}: a fresh mutable copy. */
    static final class Copy extends TypedNode {
        Copy(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object s = storage(1, args[1]);
            int length = SNumericVector.length(type, s);
            int start = start(args, 2, length);
            int end = end(args, 3, start, length);
            return wrap(SNumericVector.copyOfRange(type, s, start, end));
        }
    }

    /**
     * {@code (@vector-copy! to at from [start [end]])}: as if through a temporary when {@code to}
     * and {@code from} are one vector (SRFI 133's {@code vector-copy!}, as R7RS's).
     */
    static final class CopyInto extends TypedNode {
        CopyInto(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object to = mutableStorage(1, args[1]);
            Object from = storage(3, args[3]);
            int fromLength = SNumericVector.length(type, from);
            int start = start(args, 4, fromLength);
            int end = end(args, 5, start, fromLength);
            int count = end - start;
            int room = SNumericVector.length(type, to) - count;
            if (!(args[2] instanceof Long at) || at < 0 || at > room) {
                throw tooShort(args[2], room, count);
            }
            SNumericVector.copy(type, to, (int) (long) at, from, start, end);
            return SConstant.UNSPECIFIED;
        }

        @TruffleBoundary
        private SchemeError tooShort(Object at, int room, int count) {
            return SchemeError.argument(who, 2, SchemeError.index(0, room) + ", at which the " + count + " elements fit", at);
        }
    }

    /** {@code (@vector-fill! vec fill [start [end]])}. */
    static final class Fill extends TypedNode {
        Fill(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object s = mutableStorage(1, args[1]);
            if (!SNumericVector.isValid(type, args[2])) {
                throw badElement(2, args[2]);
            }
            int length = SNumericVector.length(type, s);
            int start = start(args, 3, length);
            int end = end(args, 4, start, length);
            SNumericVector.fill(type, s, start, end, args[2]);
            return SConstant.UNSPECIFIED;
        }
    }

    /** {@code (@vector-append vec ...)}: a fresh vector. */
    static final class Append extends TypedNode {
        Append(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            return append(args);
        }

        @TruffleBoundary
        private Object append(Object[] args) {
            long total = 0;
            for (int i = 1; i < args.length; i++) {
                total += SNumericVector.length(type, storage(i, args[i]));
            }
            if (total > maxLength()) {
                throw SchemeError.of(who + ": the result is longer than the longest " + SNumericVector.tag(type) + "vector, " + maxLength() + " elements");
            }
            Object s = SNumericVector.newStorage(type, (int) total);
            int at = 0;
            for (int i = 1; i < args.length; i++) {
                Object part = storageOf(args[i]);
                int n = SNumericVector.length(type, part);
                SNumericVector.copy(type, s, at, part, 0, n);
                at += n;
            }
            return wrap(s);
        }
    }

    /** {@code (@vector->vector vec [start [end]])}: a fresh vector. */
    static final class ToVector extends TypedNode {
        ToVector(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            Object s = storage(1, args[1]);
            int length = SNumericVector.length(type, s);
            int start = start(args, 2, length);
            int end = end(args, 3, start, length);
            return vector(type, s, start, end);
        }

        @TruffleBoundary
        private static SVector vector(int type, Object s, int start, int end) {
            Object[] elements = new Object[end - start];
            for (int i = start; i < end; i++) {
                elements[i - start] = SNumericVector.get(type, s, i);
            }
            return SVector.of(elements, false);
        }
    }

    /** {@code (vector->@vector vec [start [end]])}: each element must be valid. */
    static final class FromVector extends TypedNode {
        FromVector(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            if (!(args[1] instanceof SVector v)) {
                throw SchemeError.argument(who, 1, "vector", args[1]);
            }
            int start = start(args, 2, v.length);
            int end = end(args, 3, start, v.length);
            return fromVector(v, start, end);
        }

        @TruffleBoundary
        private Object fromVector(SVector v, int start, int end) {
            Object s = SNumericVector.newStorage(type, end - start);
            for (int i = start; i < end; i++) {
                Object x = v.get(i);
                if (!SNumericVector.set(type, s, i - start, x)) {
                    throw badElementIn(1, x);
                }
            }
            return wrap(s);
        }
    }

    /** {@code (@? obj)}: whether {@code obj} is a valid element. */
    static final class Valid extends TypedNode {
        Valid(int type, String who) {
            super(type, who);
        }

        @Override
        public Object invoke(Object[] args) {
            return SNumericVector.isValid(type, args[1]);
        }
    }
}
