package scheme.builtins;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
import scheme.runtime.SchemeError;
import scheme.runtime.value.SBigInteger;
import scheme.runtime.value.SBytevector;
import scheme.runtime.value.SChar;
import scheme.runtime.value.SComplex;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SPair;
import scheme.runtime.value.SRational;
import scheme.runtime.value.SString;
import scheme.runtime.value.SSymbol;
import scheme.runtime.value.SVector;

/**
 * The Java primitives of the SRFI group HASH (docs/srfi.md, "Groups and order"; AGENTS.md "Areas").
 * Each is named {@code %srfi-<N>-<name>}, for its SRFI's number, and its library renames it on
 * export (design.md D21). Leaves only, as every primitive (AGENTS.md rule 1).
 *
 * <p>
 * SRFI 128's hash functions (plan.md M15-21). Each value's hash is a function of what the
 * comparators compare, so that two values a comparator calls the same hash the same:
 * <ul>
 * <li>a number's, of its value: {@code =} numbers (1, 1.0 and 2/2; 1/2 and 0.5; -0.0 and 0; a
 * complex number with a zero imaginary part and its real part) hash the same, as the default
 * comparator compares numbers with {@code =}, and so do {@code eqv?} ones;</li>
 * <li>a character's, of its code point ({@code char=?}), or its simple case folding
 * ({@code char-foldcase}, {@code char-ci=?}); a string's, of its code points ({@code string=?}), or
 * its full case folding ({@code string-foldcase}, {@code string-ci=?}), the runtime's own folding
 * ({@link CharStringPrimitives#foldChar}, {@link CharStringPrimitives#foldString}); a symbol's, its
 * name's, as {@code string-hash} of {@code symbol->string};</li>
 * <li>a pair's, of its car's and its cdr's hashes; a vector's and a bytevector's, of their elements'
 * hashes; so {@code equal?} structures hash the same;</li>
 * <li>any other value (a record, a procedure, ...): one hash, as the default comparator calls all
 * such values the same unless a comparator is registered for them; with one, (srfi 128)'s
 * {@code default-hash} gives this walk their hashes ({@link DefaultHash}).</li>
 * </ul>
 * A pair or a vector is walked with an explicit stack (AGENTS.md rule 4), and only its first
 * {@link #BUDGET} nodes, in the walk's order, a preorder of the structure as a tree: so the walk ends
 * on a circular structure and on a deep one, and two {@code equal?} structures, whose trees are the
 * same however they share their nodes (equal?'s coinductive reading, design.md D9), hash the same.
 * The hashes are below {@link #HASH_BOUND}, {@code (hash-bound)}, and depend on the salt,
 * {@code (hash-salt)}, which is fixed: the same in every run, so that a program's hashes, and the
 * order of a hash table's entries, are too (SRFI 128 lets an implementation say so).
 */
final class SrfiHashPrimitives {

    private SrfiHashPrimitives() {
    }

    /** This group's primitives, as {@code Builtins} registers them. */
    static List<PrimitiveSpec> primitives() {
        List<PrimitiveSpec> specs = new ArrayList<>();
        for (Primitive primitive : Primitive.values()) {
            specs.add(primitive.spec);
        }
        return specs;
    }

    /**
     * This group's primitives. Each hash function takes an optional bound, a positive exact integer,
     * below which it returns the hash's remainder (as SRFI 69's hash functions do, which SRFI 128
     * asks hash functions to accept); {@code #f} is none.
     */
    enum Primitive implements Supplier<PrimitiveNode> {
        // SRFI 128, Comparators (reduced)
        BOOLEAN_HASH("%srfi-128-boolean-hash", 1, 2),
        CHAR_HASH("%srfi-128-char-hash", 1, 2),
        CHAR_CI_HASH("%srfi-128-char-ci-hash", 1, 2),
        STRING_HASH("%srfi-128-string-hash", 1, 2),
        STRING_CI_HASH("%srfi-128-string-ci-hash", 1, 2),
        SYMBOL_HASH("%srfi-128-symbol-hash", 1, 2),
        NUMBER_HASH("%srfi-128-number-hash", 1, 2),
        DEFAULT_HASH("%srfi-128-default-hash", 1, 3),
        DEFAULT_HASH_LEAVES("%srfi-128-default-hash-leaves", 1, 1, Result.NEW_LIST);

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
                case BOOLEAN_HASH:
                    return new TypedHash("boolean-hash", TypedHash.BOOLEAN);
                case CHAR_HASH:
                    return new TypedHash("char-hash", TypedHash.CHAR);
                case CHAR_CI_HASH:
                    return new TypedHash("char-ci-hash", TypedHash.CHAR_CI);
                case STRING_HASH:
                    return new TypedHash("string-hash", TypedHash.STRING);
                case STRING_CI_HASH:
                    return new TypedHash("string-ci-hash", TypedHash.STRING_CI);
                case SYMBOL_HASH:
                    return new TypedHash("symbol-hash", TypedHash.SYMBOL);
                case NUMBER_HASH:
                    return new TypedHash("number-hash", TypedHash.NUMBER);
                case DEFAULT_HASH:
                    return new DefaultHash();
                case DEFAULT_HASH_LEAVES:
                    return new DefaultHashLeaves();
                default:
                    throw new IllegalStateException(name());
            }
        }
    }

    // ---- The hashes ------------------------------------------------------------------------------

    /** {@code (hash-bound)}: every hash is below it. (srfi 128)'s {@code hash-bound} gives the same. */
    static final long HASH_BOUND = 1L << 31;

    /** {@code (hash-salt)}, below the bound. (srfi 128)'s {@code hash-salt} gives the same. */
    static final long SALT = 16064047;

    /** The nodes of a structure that a hash looks at, pairs, vectors and the values in them. */
    static final int BUDGET = 1 << 14;

    // A seed for each kind of value, from the salt, so that kinds hash apart.
    private static final long NULL = seed(1);
    private static final long FALSE = seed(2);
    private static final long TRUE = seed(3);
    private static final long CHAR = seed(4);
    private static final long STRING = seed(5);
    private static final long INTEGER = seed(6);
    private static final long BIG_INTEGER = seed(7);
    private static final long RATIONAL = seed(8);
    private static final long COMPLEX = seed(9);
    private static final long NAN = seed(10);
    private static final long POSITIVE_INFINITY = seed(11);
    private static final long NEGATIVE_INFINITY = seed(12);
    private static final long PAIR = seed(13);
    private static final long VECTOR = seed(14);
    private static final long BYTEVECTOR = seed(15);
    private static final long OTHER = seed(16);
    /** What a node past the budget adds to its parent's hash. */
    private static final long CUTOFF = seed(17);

    private static long seed(int kind) {
        return mix(SALT ^ ((long) kind << 32));
    }

    /** MurmurHash3's 64-bit finalizer: every bit of the result depends on every bit of {@code k}. */
    private static long mix(long k) {
        long h = k;
        h ^= h >>> 33;
        h *= 0xff51afd7ed558ccdL;
        h ^= h >>> 33;
        h *= 0xc4ceb9fe1a85ec53L;
        h ^= h >>> 33;
        return h;
    }

    /** Adds {@code value} to the state {@code h} of a hash being computed. */
    private static long combine(long h, long value) {
        return h * 0x100000001b3L + value;
    }

    /** A hash's value: the state, mixed, below {@link #HASH_BOUND}. */
    private static long finish(long h) {
        return mix(h) & (HASH_BOUND - 1);
    }

    static long booleanHash(boolean b) {
        return finish(b ? TRUE : FALSE);
    }

    static long charHash(int codePoint) {
        return finish(combine(CHAR, codePoint));
    }

    @TruffleBoundary
    static long stringHash(SString s) {
        long h = STRING;
        int n = s.length();
        for (int i = 0; i < n; i++) {
            h = combine(h, s.codePointAt(i));
        }
        return finish(h);
    }

    /** {@code string-hash} of a string with these characters: of a symbol's name, of a folded string. */
    @TruffleBoundary
    static long stringHash(String s) {
        long h = STRING;
        for (int i = 0; i < s.length();) {
            int cp = s.codePointAt(i);
            h = combine(h, cp);
            i += Character.charCount(cp);
        }
        return finish(h);
    }

    @TruffleBoundary
    static long stringCiHash(SString s) {
        return stringHash(CharStringPrimitives.foldString(s));
    }

    @TruffleBoundary
    static long symbolHash(SSymbol s) {
        return stringHash(s.toString());
    }

    static boolean isNumber(Object x) {
        return x instanceof Long || x instanceof Double || x instanceof SBigInteger || x instanceof SRational || x instanceof SComplex;
    }

    /** The hash of a number, a function of its value: {@code =} numbers hash the same. */
    @TruffleBoundary
    static long numberHash(Object x) {
        if (x instanceof Long l) {
            return integerHash(l);
        }
        if (x instanceof Double d) {
            return flonumHash(d);
        }
        if (x instanceof SBigInteger b) {
            return integerHash(b.value);
        }
        if (x instanceof SRational r) {
            return rationalHash(integerHash(r.numerator), integerHash(r.denominator));
        }
        SComplex z = (SComplex) x;
        if (z.imag instanceof Double d && d == 0) {
            // = to its real part (an exact zero imaginary part makes the number real already).
            return numberHash(z.real);
        }
        return finish(combine(combine(COMPLEX, numberHash(z.real)), numberHash(z.imag)));
    }

    private static long integerHash(long value) {
        return finish(combine(INTEGER, value));
    }

    private static long integerHash(BigInteger value) {
        if (value.bitLength() < 64) {
            return integerHash(value.longValue());
        }
        long h = BIG_INTEGER;
        for (byte b : value.toByteArray()) {
            h = combine(h, b);
        }
        return finish(h);
    }

    private static long rationalHash(long numerator, long denominator) {
        return finish(combine(combine(RATIONAL, numerator), denominator));
    }

    /** A flonum's hash: its exact value's (an integer's, or a ratio's with a power of two below). */
    private static long flonumHash(double d) {
        if (Double.isNaN(d)) {
            return finish(NAN);
        }
        if (Double.isInfinite(d)) {
            return finish(d > 0 ? POSITIVE_INFINITY : NEGATIVE_INFINITY);
        }
        if (d == Math.rint(d)) {
            if (d >= -0x1p63 && d < 0x1p63) {
                return integerHash((long) d);
            }
            return integerHash(new java.math.BigDecimal(d).toBigIntegerExact());
        }
        // Not an integer, so |d| < 2^52 and d = mantissa * 2^exponent with exponent < 0.
        long bits = Double.doubleToRawLongBits(d);
        int biased = (int) ((bits >>> 52) & 0x7ff);
        long mantissa = bits & 0xfffffffffffffL;
        int exponent;
        if (biased == 0) {
            exponent = -1074;
        } else {
            mantissa |= 1L << 52;
            exponent = biased - 1075;
        }
        int shift = Long.numberOfTrailingZeros(mantissa);
        mantissa >>= shift;
        exponent += shift;
        // Odd over 2^-exponent: in lowest terms, as an exact rational's numerator and denominator.
        long numerator = d < 0 ? -mantissa : mantissa;
        long denominator = exponent >= -62 ? integerHash(1L << -exponent) : integerHash(BigInteger.ONE.shiftLeft(-exponent));
        return rationalHash(integerHash(numerator), denominator);
    }

    static long bytevectorHash(SBytevector v) {
        long h = BYTEVECTOR;
        for (byte b : v.bytes) {
            h = combine(h, integerHash(b & 0xff));
        }
        return finish(h);
    }

    /**
     * The hash of a value that is no pair or vector, as {@code default-hash} gives it, or -1 for a
     * value of no type SRFI 128 names.
     */
    @TruffleBoundary
    static long leafHash(Object x) {
        if (x == SConstant.EMPTY_LIST) {
            return finish(NULL);
        }
        if (x instanceof Boolean b) {
            return booleanHash(b);
        }
        if (x instanceof SChar c) {
            return charHash(c.codePoint);
        }
        if (x instanceof SString s) {
            return stringHash(s);
        }
        if (x instanceof SSymbol s) {
            return symbolHash(s);
        }
        if (isNumber(x)) {
            return numberHash(x);
        }
        if (x instanceof SBytevector v) {
            return bytevectorHash(v);
        }
        return -1;
    }

    /**
     * {@code default-hash}'s walk of {@code root}, which hashes each value of no type SRFI 128 names
     * (an "other" value) as {@code others} gives, if it isn't null: the next of its exact integers,
     * which {@code default-hash} computed from the values {@link #others} listed, in the same order;
     * else as one constant. With {@code collect}, it adds them to it instead (its result is then of
     * no use). The walk: a pair's hash is of its car's and its cdr's, a vector's of its elements', in
     * order; a stack of the pairs and vectors whose hashes are being computed (AGENTS.md rule 4); at
     * most {@link #BUDGET} nodes, after which a pair or vector adds {@link #CUTOFF} for what remains.
     */
    @TruffleBoundary
    static long defaultHash(Object root, Object[] others, List<Object> collect) {
        int[] next = {0};
        if (!(root instanceof SPair || root instanceof SVector)) {
            return leaf(root, others, next, collect);
        }
        Object[] nodes = new Object[16];
        int[] index = new int[16];
        long[] state = new long[16];
        int sp = 0;
        nodes[0] = root;
        state[0] = start(root);
        sp = 1;
        int budget = BUDGET - 1;
        while (true) {
            int top = sp - 1;
            Object node = nodes[top];
            int i = index[top];
            int n = node instanceof SPair ? 2 : ((SVector) node).length;
            if (i == n) {
                long h = finish(state[top]);
                nodes[top] = null;
                sp = top;
                if (sp == 0) {
                    return h;
                }
                state[sp - 1] = combine(state[sp - 1], h);
                index[sp - 1]++;
                continue;
            }
            if (budget <= 0) {
                state[top] = combine(state[top], CUTOFF);
                index[top] = n;
                continue;
            }
            budget--;
            Object child = node instanceof SPair p ? (i == 0 ? p.car : p.cdr) : ((SVector) node).get(i);
            if (child instanceof SPair || child instanceof SVector) {
                if (sp == nodes.length) {
                    nodes = java.util.Arrays.copyOf(nodes, sp * 2);
                    index = java.util.Arrays.copyOf(index, sp * 2);
                    state = java.util.Arrays.copyOf(state, sp * 2);
                }
                nodes[sp] = child;
                index[sp] = 0;
                state[sp] = start(child);
                sp++;
                continue;
            }
            state[top] = combine(state[top], leaf(child, others, next, collect));
            index[top]++;
        }
    }

    private static long start(Object node) {
        return node instanceof SVector v ? combine(VECTOR, v.length) : PAIR;
    }

    private static long leaf(Object x, Object[] others, int[] next, List<Object> collect) {
        long h = leafHash(x);
        if (h >= 0) {
            return h;
        }
        if (collect != null) {
            collect.add(x);
            return 0;
        }
        if (others == null) {
            return finish(OTHER);
        }
        if (next[0] >= others.length) {
            throw SchemeError.of("default-hash: fewer hashes than values of registered types", x);
        }
        Object given = others[next[0]++];
        if (given instanceof Long l) {
            return integerHash(l);
        }
        if (given instanceof SBigInteger b) {
            return integerHash(b.value);
        }
        throw SchemeError.of("default-hash: a registered comparator's hash function returned no exact integer", given, x);
    }

    /** The remainder of {@code hash} below {@code bound}, a positive exact integer, or {@code #f} for none. */
    static long bounded(String who, int position, long hash, Object bound) {
        if (bound instanceof Long b && b > 0) {
            return hash % b;
        }
        if (bound instanceof SBigInteger b && b.value.signum() > 0) {
            return hash;
        }
        if (bound instanceof Boolean b && !b) {
            return hash;
        }
        throw ControlPrimitives.notA(who, position, "positive exact integer", bound);
    }

    // ---- The primitives --------------------------------------------------------------------------

    /** {@code (boolean-hash obj [bound])} and the other hash functions of one type. */
    static final class TypedHash extends PrimitiveNode {
        static final int BOOLEAN = 0;
        static final int CHAR = 1;
        static final int CHAR_CI = 2;
        static final int STRING = 3;
        static final int STRING_CI = 4;
        static final int SYMBOL = 5;
        static final int NUMBER = 6;

        private final String name;
        private final int type;

        TypedHash(String name, int type) {
            this.name = name;
            this.type = type;
        }

        @Override
        public Object invoke(Object[] args) {
            long h = hash(args[1]);
            return args.length > 2 ? bounded(name, 2, h, args[2]) : h;
        }

        private long hash(Object x) {
            switch (type) {
                case BOOLEAN:
                    if (x instanceof Boolean b) {
                        return booleanHash(b);
                    }
                    throw ControlPrimitives.notA(name, 1, "boolean", x);
                case CHAR:
                    if (x instanceof SChar c) {
                        return charHash(c.codePoint);
                    }
                    throw ControlPrimitives.notA(name, 1, "character", x);
                case CHAR_CI:
                    if (x instanceof SChar c) {
                        return charHash(CharStringPrimitives.foldChar(c.codePoint));
                    }
                    throw ControlPrimitives.notA(name, 1, "character", x);
                case STRING:
                    if (x instanceof SString s) {
                        return stringHash(s);
                    }
                    throw ControlPrimitives.notA(name, 1, "string", x);
                case STRING_CI:
                    if (x instanceof SString s) {
                        return stringCiHash(s);
                    }
                    throw ControlPrimitives.notA(name, 1, "string", x);
                case SYMBOL:
                    if (x instanceof SSymbol s) {
                        return symbolHash(s);
                    }
                    throw ControlPrimitives.notA(name, 1, "symbol", x);
                default:
                    if (isNumber(x)) {
                        return numberHash(x);
                    }
                    throw ControlPrimitives.notA(name, 1, "number", x);
            }
        }
    }

    /**
     * {@code (%srfi-128-default-hash obj [bound [hashes]])}: {@code default-hash}'s value of any
     * object, {@code hashes} a list of the hashes of the values of no type SRFI 128 names that
     * {@code obj} holds, in the order {@link DefaultHashLeaves} lists them, which (srfi 128)'s
     * {@code default-hash} computes with the registered comparators. Without it, each such value
     * hashes the same.
     */
    static final class DefaultHash extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            Object[] others = args.length > 3 ? others(args[3]) : null;
            long h = defaultHash(args[1], others, null);
            return args.length > 2 ? bounded("default-hash", 2, h, args[2]) : h;
        }

        @TruffleBoundary
        private static Object[] others(Object list) {
            List<Object> out = new ArrayList<>();
            Object rest = list;
            while (rest instanceof SPair p) {
                out.add(p.car);
                rest = p.cdr;
            }
            if (rest != SConstant.EMPTY_LIST) {
                throw ControlPrimitives.notA("default-hash", 3, "list", list);
            }
            return out.toArray();
        }
    }

    /**
     * {@code (%srfi-128-default-hash-leaves obj)}: the values of no type SRFI 128 names that
     * {@code default-hash}'s walk of {@code obj} meets, in its order, as a new list.
     */
    static final class DefaultHashLeaves extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return leaves(args[1]);
        }

        @TruffleBoundary
        private static Object leaves(Object x) {
            List<Object> out = new ArrayList<>();
            defaultHash(x, null, out);
            Object list = SConstant.EMPTY_LIST;
            for (int i = out.size() - 1; i >= 0; i--) {
                list = new SPair(out.get(i), list);
            }
            return list;
        }
    }
}
