package scheme.builtins;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
import scheme.runtime.Intrinsics;
import scheme.runtime.SchemeError;
import scheme.runtime.value.MultipleValues;
import scheme.runtime.value.SBigInteger;
import scheme.runtime.value.SBytevector;
import scheme.runtime.value.SChar;
import scheme.runtime.value.SComplex;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SHashTable;
import scheme.runtime.value.SNumericVector;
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
 *
 * <p>
 * SRFI 125's hash tables (plan.md M15-22; design.md D21, "Hash tables"), {@link SHashTable}s: the
 * built-in equivalences ({@link Equivalences}), which hash and compare keys calling nothing, and
 * the primitives (srfi 125)'s Scheme calls. These never call the hash function or the equality
 * predicate of a table over another equivalence: they read and change its entries once Scheme has
 * found the key (AGENTS.md rule 1).
 *
 * <p>
 * SRFI 126's and 250's tables are the same value (plan.md M15-23): their libraries call these
 * primitives too, and a few of their own, named for them: a table's weakness, its keys', values'
 * and entries' vectors, and 250's cursors, which are its entries' positions in their order, the
 * fixnum -1 at the end (design.md D21, "Hash tables").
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
        DEFAULT_HASH_LEAVES("%srfi-128-default-hash-leaves", 1, 1, Result.NEW_LIST),
        // SRFI 125, Intermediate hash tables
        MAKE_TABLE("%srfi-125-make", 5, 6, Result.NEW_OBJECT),
        IS_TABLE("%srfi-125-hash-table?", 1, 1),
        IS_USER_TABLE("%srfi-125-user?", 1, 1),
        REF("%srfi-125-builtin-ref", 3, 3),
        SET("%srfi-125-builtin-set!", 3, 3),
        ADD("%srfi-125-builtin-add!", 3, 3),
        DELETE("%srfi-125-builtin-delete!", 2, 2),
        CANDIDATES("%srfi-125-candidates", 2, 2, Result.NEW_LIST),
        STORED_REF("%srfi-125-stored-ref", 4, 4),
        STORED_SET("%srfi-125-stored-set!", 4, 4),
        STORED_DELETE("%srfi-125-stored-delete!", 3, 3),
        SIZE("%srfi-125-hash-table-size", 1, 1),
        IS_MUTABLE("%srfi-125-hash-table-mutable?", 1, 1),
        CLEAR("%srfi-125-hash-table-clear!", 1, 2),
        COPY("%srfi-125-copy", 3, 4, Result.NEW_OBJECT),
        ENTRIES("%srfi-125-entries", 1, 1, Result.NEW_OBJECT),
        KEYS("%srfi-125-hash-table-keys", 1, 1, Result.NEW_LIST),
        VALUES("%srfi-125-hash-table-values", 1, 1, Result.NEW_LIST),
        TO_ALIST("%srfi-125-hash-table->alist", 1, 1, Result.NEW_LIST),
        POP("%srfi-125-hash-table-pop!", 1, 1),
        EQUALITY("%srfi-125-equality", 1, 1),
        HASH_FUNCTION("%srfi-125-hash-function", 1, 1),
        TYPE_TEST("%srfi-125-type-test", 1, 1),
        EQ_HASH("%srfi-125-hash-by-identity", 1, 2),
        EQV_HASH("%srfi-125-eqv-hash", 1, 2),
        EQUAL_HASH("%srfi-125-equal-hash", 1, 2),
        HASH("%srfi-69-hash", 1, 2),
        // SRFI 126, R6RS-based hashtables
        WEAKNESS("%srfi-126-hashtable-weakness", 1, 1),
        HASHTABLE_KEYS("%srfi-126-hashtable-keys", 1, 1, Result.NEW_OBJECT),
        HASHTABLE_VALUES("%srfi-126-hashtable-values", 1, 1, Result.NEW_OBJECT),
        HASHTABLE_ENTRIES("%srfi-126-hashtable-entries", 1, 1, Result.NEW_OBJECT),
        // SRFI 250, Insertion-ordered hash tables
        ORDERED_KEYS("%srfi-250-hash-table-keys", 1, 1, Result.NEW_OBJECT),
        ORDERED_VALUES("%srfi-250-hash-table-values", 1, 1, Result.NEW_OBJECT),
        ORDERED_ENTRIES("%srfi-250-hash-table-entries", 1, 1, Result.NEW_OBJECT),
        REVERSE_ALIST("%srfi-250-hash-table->alist", 1, 1, Result.NEW_LIST),
        POP_LAST("%srfi-250-hash-table-pop!", 1, 1),
        CURSOR_FIRST("%srfi-250-hash-table-cursor-first", 1, 1),
        CURSOR_LAST("%srfi-250-hash-table-cursor-last", 1, 1),
        CURSOR_NEXT("%srfi-250-hash-table-cursor-next", 2, 2),
        CURSOR_PREVIOUS("%srfi-250-hash-table-cursor-previous", 2, 2),
        CURSOR_KEY("%srfi-250-hash-table-cursor-key", 2, 2),
        CURSOR_VALUE("%srfi-250-hash-table-cursor-value", 2, 2),
        CURSOR_KEY_VALUE("%srfi-250-hash-table-cursor-key+value", 2, 2),
        CURSOR_VALUE_SET("%srfi-250-hash-table-cursor-value-set!", 3, 3),
        CURSOR_AT_END("%srfi-250-hash-table-cursor-at-end?", 2, 2),
        BUILTIN_CURSOR("%srfi-250-builtin-cursor", 2, 2),
        STORED_CURSOR("%srfi-250-stored-cursor", 3, 3);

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
                case MAKE_TABLE:
                    return new MakeTable();
                case IS_TABLE:
                    return new TableQuery(false);
                case IS_USER_TABLE:
                    return new TableQuery(true);
                case REF:
                    return new Ref();
                case SET:
                    return new Put();
                case ADD:
                    return new Add();
                case DELETE:
                    return new Delete();
                case CANDIDATES:
                    return new Candidates();
                case STORED_REF:
                    return new StoredRef();
                case STORED_SET:
                    return new StoredSet();
                case STORED_DELETE:
                    return new StoredDelete();
                case SIZE:
                    return new Whole(Whole.SIZE);
                case IS_MUTABLE:
                    return new Whole(Whole.MUTABLE);
                case CLEAR:
                    return new Whole(Whole.CLEAR);
                case ENTRIES:
                    return new Whole(Whole.ENTRIES);
                case KEYS:
                    return new Whole(Whole.KEYS);
                case VALUES:
                    return new Whole(Whole.VALUES);
                case TO_ALIST:
                    return new Whole(Whole.ALIST);
                case POP:
                    return new Whole(Whole.POP);
                case EQUALITY:
                    return new Whole(Whole.EQUALITY);
                case HASH_FUNCTION:
                    return new Whole(Whole.HASH_FUNCTION);
                case TYPE_TEST:
                    return new Whole(Whole.TYPE_TEST);
                case COPY:
                    return new Copy();
                case EQ_HASH:
                    return new IdentityHash("hash-by-identity", false);
                case EQV_HASH:
                    return new IdentityHash("eqv-hash", true);
                case EQUAL_HASH:
                    return new EqualHash("equal-hash");
                case HASH:
                    return new EqualHash("hash");
                case WEAKNESS:
                    return new Whole(Whole.WEAKNESS);
                case HASHTABLE_KEYS:
                    return new Vectors("hashtable-keys", Vectors.KEYS);
                case HASHTABLE_VALUES:
                    return new Vectors("hashtable-values", Vectors.VALUES);
                case HASHTABLE_ENTRIES:
                    return new Vectors("hashtable-entries", Vectors.ENTRIES);
                case ORDERED_KEYS:
                    return new Vectors("hash-table-keys", Vectors.KEYS);
                case ORDERED_VALUES:
                    return new Vectors("hash-table-values", Vectors.VALUES);
                case ORDERED_ENTRIES:
                    return new Vectors("hash-table-entries", Vectors.ENTRIES);
                case REVERSE_ALIST:
                    return new Whole(Whole.REVERSE_ALIST);
                case POP_LAST:
                    return new Whole(Whole.POP_LAST);
                case CURSOR_FIRST:
                    return new Whole(Whole.CURSOR_FIRST);
                case CURSOR_LAST:
                    return new Whole(Whole.CURSOR_LAST);
                case CURSOR_NEXT:
                    return new Cursor("hash-table-cursor-next", Cursor.NEXT);
                case CURSOR_PREVIOUS:
                    return new Cursor("hash-table-cursor-previous", Cursor.PREVIOUS);
                case CURSOR_KEY:
                    return new Cursor("hash-table-cursor-key", Cursor.KEY);
                case CURSOR_VALUE:
                    return new Cursor("hash-table-cursor-value", Cursor.VALUE);
                case CURSOR_KEY_VALUE:
                    return new Cursor("hash-table-cursor-key+value", Cursor.KEY_VALUE);
                case CURSOR_VALUE_SET:
                    return new Cursor("hash-table-cursor-value-set!", Cursor.VALUE_SET);
                case CURSOR_AT_END:
                    return new Cursor("hash-table-cursor-at-end?", Cursor.AT_END);
                case BUILTIN_CURSOR:
                    return new BuiltinCursor();
                case STORED_CURSOR:
                    return new StoredCursor();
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
    /** SRFI 160's homogeneous vectors (M15-37), numbered apart from the kinds above. */
    private static final long NUMERIC_VECTOR = seed(32);
    /** What a node past the budget adds to its parent's hash. */
    private static final long CUTOFF = seed(17);
    private static final long IDENTITY = seed(18);
    private static final long FLONUM_BITS = seed(19);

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
     * An SRFI 160 vector's hash: its type's, then its elements' as numbers, as {@code equal?}
     * compares it (design.md D21, "Homogeneous numeric vectors").
     */
    static long numericVectorHash(SNumericVector v) {
        long h = combine(NUMERIC_VECTOR, v.type);
        for (int i = 0; i < v.length; i++) {
            h = combine(h, numberHash(v.get(i)));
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
        if (x instanceof SNumericVector v) {
            return numericVectorHash(v);
        }
        return -1;
    }

    /**
     * {@code default-hash}'s walk of {@code root}, which hashes each value of no type SRFI 128 names
     * (an "other" value) as {@code others} gives, if it isn't null: the next of its exact integers,
     * which {@code default-hash} computed from the values {@link DefaultHashLeaves} listed, in the same order;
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
        nodes[0] = root;
        state[0] = start(root);
        int sp = 1;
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
        if (others == BY_IDENTITY) {
            return identityHash(x);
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

    // ---- SRFI 125's hashes and equivalences ---------------------------------------------------------

    /** {@link #defaultHash}'s {@code others} for {@code equal?}'s hash: each "other" value by identity. */
    private static final Object[] BY_IDENTITY = new Object[0];

    /**
     * A value's hash by its identity hash code, which a collection never changes (design.md D21,
     * "Hash tables").
     */
    static long identityHash(Object x) {
        return finish(combine(IDENTITY, System.identityHashCode(x)));
    }

    /**
     * {@code eq?}'s hash: by value for what {@code eq?} compares by value (fixnums, flonums,
     * characters, booleans: design.md D1), by identity for the rest. With {@code eqv},
     * {@code eqv?}'s: the other numbers by value too.
     */
    static long identityHash(Object x, boolean eqv) {
        if (x instanceof Long l) {
            return integerHash(l);
        }
        if (x instanceof Double d) {
            // eq? and eqv? compare flonums' bits, every NaN the same (Intrinsics.sameDouble).
            return finish(combine(FLONUM_BITS, Double.doubleToLongBits(d)));
        }
        if (x instanceof SChar c) {
            return charHash(c.codePoint);
        }
        if (x instanceof Boolean b) {
            return booleanHash(b);
        }
        if (eqv && (x instanceof SBigInteger || x instanceof SRational || x instanceof SComplex)) {
            return numberHash(x);
        }
        return identityHash(x);
    }

    /**
     * {@code equal?}'s hash: {@code default-hash}'s walk, but each value {@code equal?} compares
     * with {@code eqv?} (a record, a procedure, ...) hashes by identity, where {@code default-hash}
     * gives all of them one hash.
     */
    @TruffleBoundary
    static long equalHash(Object x) {
        return defaultHash(x, BY_IDENTITY, null);
    }

    /** The equivalences a table compares its keys with in Java, calling nothing. */
    enum Equivalences implements SHashTable.Equivalence {
        EQ,
        EQV,
        EQUAL,
        STRING,
        STRING_CI;

        @Override
        public int hash(Object key) {
            switch (this) {
                case EQ:
                    return (int) identityHash(key, false);
                case EQV:
                    return (int) identityHash(key, true);
                case EQUAL:
                    return (int) equalHash(key);
                case STRING:
                    return (int) stringHash(string(key));
                default:
                    return (int) stringCiHash(string(key));
            }
        }

        private static SString string(Object key) {
            if (key instanceof SString s) {
                return s;
            }
            throw SchemeError.of("hash table: a key of a table over string=? or string-ci=? is not a string", key);
        }

        @Override
        public boolean same(Object stored, Object key) {
            switch (this) {
                case EQ:
                    return Intrinsics.eq(stored, key);
                case EQV:
                    return ControlPrimitives.Eqv.eqv(stored, key);
                case EQUAL:
                case STRING:
                    return ControlPrimitives.Equal.equal(stored, key);
                default:
                    return CharStringPrimitives.foldString((SString) stored).equals(CharStringPrimitives.foldString((SString) key));
            }
        }
    }

    /** The table {@code x}, the first argument of {@code who}, or an error. */
    static SHashTable table(String who, Object x) {
        if (x instanceof SHashTable t) {
            return t;
        }
        throw ControlPrimitives.notA(who, 1, "hash table", x);
    }

    /** The table {@code x}, which {@code who} changes: an error if it is immutable. */
    static SHashTable mutableTable(String who, Object x) {
        SHashTable t = table(who, x);
        if (!t.isMutable()) {
            throw tableError(who, ": the hash table is immutable", t);
        }
        return t;
    }

    /**
     * The table {@code x}, which must be over a built-in equivalence ({@code builtin}) or over
     * another ((srfi 125) calls each primitive only on its kind of table), and mutable if
     * {@code mutate}.
     */
    static SHashTable table(String who, Object x, boolean builtin, boolean mutate) {
        SHashTable t = mutate ? mutableTable(who, x) : table(who, x);
        if ((t.equivalence != null) != builtin) {
            throw tableError(who, builtin ? ": the hash table's equivalence is not built in" : ": the hash table's equivalence is built in", t);
        }
        return t;
    }

    @TruffleBoundary
    private static SchemeError tableError(String who, String what, Object irritant) {
        return SchemeError.of(who + what, irritant);
    }

    /** A hash function's result, an exact integer, as a table's hash. */
    static int userHash(Object h) {
        if (h instanceof Long l) {
            return Long.hashCode(l);
        }
        if (h instanceof SBigInteger b) {
            return bigHash(b);
        }
        throw SchemeError.of("hash table: the hash function returned no exact integer", h);
    }

    @TruffleBoundary
    private static int bigHash(SBigInteger b) {
        return b.value.hashCode();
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

    /**
     * {@code (%srfi-125-make kind equality hash type-test capacity)}: a new mutable table, over the
     * built-in equivalence {@code kind} (0 {@code eq?}, 1 {@code eqv?}, 2 {@code equal?}, 3
     * {@code string=?}, 4 {@code string-ci=?}) or, for 5, over {@code equality}, whose
     * {@code hash} and {@code type-test} ({@code #f} for none) (srfi 125)'s Scheme calls; with room
     * for {@code capacity} entries before it grows. {@code equality} and {@code hash} are kept for
     * reflection either way.
     */
    static final class MakeTable extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return make(args[1], args[2], args[3], args[4], args[5], args.length > 6 ? args[6] : 0L);
        }

        @TruffleBoundary
        private static SHashTable make(Object kind, Object equality, Object hash, Object typeTest, Object capacity, Object weakness) {
            if (!(kind instanceof Long k && k >= 0 && k <= 5)) {
                throw ControlPrimitives.notA("make-hash-table", 1, "kind of hash table, 0 to 5", kind);
            }
            if (!(capacity instanceof Long c && c >= 0)) {
                throw ControlPrimitives.notA("make-hash-table", 5, "non-negative fixnum", capacity);
            }
            SHashTable.Equivalence equivalence = k == 5 ? null : Equivalences.values()[(int) (long) k];
            return new SHashTable(equivalence, equality, hash, typeTest, (int) Math.min(c, 1 << 29), weakness("make-hash-table", 6, weakness));
        }
    }

    /**
     * A weakness as the libraries give it, an exact integer: 0 none, 1 weak keys, 2 weak values, 3
     * both ({@link SHashTable.Weakness}'s order). (srfi 126) and (srfi 125) turn SRFI 126's
     * symbols, and SRFI 125's options, into one, and raise the errors for the ephemeral ones.
     */
    static SHashTable.Weakness weakness(String who, int position, Object weakness) {
        if (weakness instanceof Long w && w >= 0 && w <= 3) {
            return SHashTable.Weakness.values()[(int) (long) w];
        }
        throw ControlPrimitives.notA(who, position, "weakness, 0 to 3", weakness);
    }

    /** {@code (%srfi-125-hash-table? obj)}, and {@code (%srfi-125-user? obj)}: a table over another equivalence. */
    static final class TableQuery extends PrimitiveNode {
        private final boolean user;

        TableQuery(boolean user) {
            this.user = user;
        }

        @Override
        public Object invoke(Object[] args) {
            return args[1] instanceof SHashTable t && (!user || t.equivalence == null);
        }
    }

    /** {@code (%srfi-125-builtin-ref table key default)}: a built-in table's value of key, or default. */
    static final class Ref extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return table("hash-table-ref", args[1], true, false).get(args[2], args[3]);
        }
    }

    /** {@code (%srfi-125-builtin-set! table key value)}: associates value with key in a built-in table. */
    static final class Put extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            table("hash-table-set!", args[1], true, true).put(args[2], args[3]);
            return SConstant.UNSPECIFIED;
        }
    }

    /**
     * {@code (%srfi-125-builtin-add! table key value)}: associates value with key in a built-in
     * table if key has no association; whether it had none.
     */
    static final class Add extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return table("hash-table-set!", args[1], true, true).putIfAbsent(args[2], args[3]);
        }
    }

    /** {@code (%srfi-125-builtin-delete! table key)}: deletes key's association; whether there was one. */
    static final class Delete extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return table("hash-table-delete!", args[1], true, true).remove(args[2]);
        }
    }

    /**
     * {@code (%srfi-125-candidates table hash)}: the keys a table over another equivalence holds
     * under {@code hash}, its hash function's result, as a new list, for (srfi 125) to compare
     * with the table's equality predicate.
     */
    static final class Candidates extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return table("hash-table-ref", args[1], false, false).candidates(userHash(args[2]));
        }
    }

    /** {@code (%srfi-125-stored-ref table key hash default)}: the value of the stored key key, or default. */
    static final class StoredRef extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return table("hash-table-ref", args[1], false, false).getStored(args[2], userHash(args[3]), args[4]);
        }
    }

    /**
     * {@code (%srfi-125-stored-set! table key hash value)}: associates value with the stored key
     * key, or adds key under hash, a key the equality predicate calls no stored key the same.
     */
    static final class StoredSet extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            table("hash-table-set!", args[1], false, true).putStored(args[2], userHash(args[3]), args[4]);
            return SConstant.UNSPECIFIED;
        }
    }

    /** {@code (%srfi-125-stored-delete! table key hash)}: deletes the stored key key's entry; whether there was one. */
    static final class StoredDelete extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return table("hash-table-delete!", args[1], false, true).removeStored(args[2], userHash(args[3]));
        }
    }

    /** The primitives on a whole table, of either kind, named after the procedures that call them. */
    static final class Whole extends PrimitiveNode {
        static final int SIZE = 0;
        static final int MUTABLE = 1;
        static final int CLEAR = 2;
        static final int ENTRIES = 3;
        static final int KEYS = 4;
        static final int VALUES = 5;
        static final int ALIST = 6;
        static final int POP = 7;
        static final int EQUALITY = 8;
        static final int HASH_FUNCTION = 9;
        static final int TYPE_TEST = 10;
        static final int WEAKNESS = 11;
        static final int REVERSE_ALIST = 12;
        static final int POP_LAST = 13;
        static final int CURSOR_FIRST = 14;
        static final int CURSOR_LAST = 15;

        private final int op;

        Whole(int op) {
            this.op = op;
        }

        @Override
        public Object invoke(Object[] args) {
            switch (op) {
                case SIZE:
                    return (long) table("hash-table-size", args[1]).size();
                case MUTABLE:
                    return table("hash-table-mutable?", args[1]).isMutable();
                case CLEAR:
                    clear(mutableTable("hash-table-clear!", args[1]), args);
                    return SConstant.UNSPECIFIED;
                case ENTRIES:
                    return table("hash-table-for-each", args[1]).entries();
                case KEYS:
                    return table("hash-table-keys", args[1]).list(SHashTable.Part.KEYS);
                case VALUES:
                    return table("hash-table-values", args[1]).list(SHashTable.Part.VALUES);
                case ALIST:
                    return table("hash-table->alist", args[1]).list(SHashTable.Part.PAIRS);
                case POP:
                    return pop(mutableTable("hash-table-pop!", args[1]));
                case EQUALITY:
                    return table("hash-table-equivalence-function", args[1]).equality;
                case HASH_FUNCTION:
                    return table("hash-table-hash-function", args[1]).hashFunction;
                case TYPE_TEST:
                    return table("hash-table-set!", args[1]).typeTest;
                case WEAKNESS:
                    return (long) table("hashtable-weakness", args[1]).weakness.ordinal();
                case REVERSE_ALIST:
                    return table("hash-table->alist", args[1]).reverseAlist();
                case POP_LAST:
                    return popLast(mutableTable("hash-table-pop!", args[1]));
                case CURSOR_FIRST:
                    return (long) table("hash-table-cursor-first", args[1]).firstPosition();
                default:
                    return (long) table("hash-table-cursor-last", args[1]).lastPosition();
            }
        }

        /** Clears a table, leaving room for the capacity, a non-negative fixnum, if one is given. */
        private static void clear(SHashTable t, Object[] args) {
            if (args.length < 3) {
                t.clear();
            } else if (args[2] instanceof Long c && c >= 0) {
                t.clear((int) Math.min(c, 1 << 29));
            } else {
                throw ControlPrimitives.notA("hashtable-clear!", 2, "non-negative fixnum", args[2]);
            }
        }

        private static Object popLast(SHashTable t) {
            Object[] entry = t.popLast();
            if (entry == null) {
                throw SchemeError.of("hash-table-pop!: the hash table is empty", t);
            }
            return new MultipleValues(entry);
        }

        private static Object pop(SHashTable t) {
            Object[] entry = t.pop();
            if (entry == null) {
                throw SchemeError.of("hash-table-pop!: the hash table is empty", t);
            }
            return new MultipleValues(entry);
        }
    }

    /**
     * {@code (%srfi-125-copy table mutable? empty? [weakness])}: a new table with table's
     * equivalence, its weakness or the one given, and its entries unless empty?.
     */
    static final class Copy extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            SHashTable t = table("hash-table-copy", args[1]);
            SHashTable.Weakness w = args.length > 4 ? weakness("hash-table-copy", 4, args[4]) : t.weakness;
            return t.copy(args[2] != Boolean.FALSE, args[3] != Boolean.FALSE, w);
        }
    }

    /**
     * {@code (%srfi-126-hashtable-keys table)} and the others that give vectors, SRFI 126's and SRFI
     * 250's: the keys, the values, or both as two values, new vectors in the table's order.
     */
    static final class Vectors extends PrimitiveNode {
        static final int KEYS = 0;
        static final int VALUES = 1;
        static final int ENTRIES = 2;

        private final String name;
        private final int part;

        Vectors(String name, int part) {
            this.name = name;
            this.part = part;
        }

        @Override
        public Object invoke(Object[] args) {
            SHashTable t = table(name, args[1]);
            switch (part) {
                case KEYS:
                    return t.vector(SHashTable.Part.KEYS);
                case VALUES:
                    return t.vector(SHashTable.Part.VALUES);
                default:
                    return entries(t);
            }
        }

        @TruffleBoundary
        private static Object entries(SHashTable t) {
            SVector all = t.entries();
            int n = all.length / 2;
            Object[] keys = new Object[n];
            Object[] values = new Object[n];
            for (int i = 0; i < n; i++) {
                keys[i] = all.get(2 * i);
                values[i] = all.get(2 * i + 1);
            }
            return new MultipleValues(new Object[]{new SVector(keys), new SVector(values)});
        }
    }

    /**
     * SRFI 250's cursors on a table, {@code (%srfi-250-hash-table-cursor-next table cursor)} and the
     * rest: a cursor is an entry's position, a fixnum, or -1 at the end (design.md D21, "Hash
     * tables"). A cursor that is no entry's position in this table, one past its time, is an error,
     * where SRFI 250 makes it undefined.
     */
    static final class Cursor extends PrimitiveNode {
        static final int NEXT = 0;
        static final int PREVIOUS = 1;
        static final int KEY = 2;
        static final int VALUE = 3;
        static final int KEY_VALUE = 4;
        static final int VALUE_SET = 5;
        static final int AT_END = 6;

        private final String name;
        private final int op;

        Cursor(String name, int op) {
            this.name = name;
            this.op = op;
        }

        @Override
        public Object invoke(Object[] args) {
            SHashTable t = op == VALUE_SET ? mutableTable(name, args[1]) : table(name, args[1]);
            if (op == AT_END) {
                if (args[2] instanceof Long c && c == -1) {
                    return true;
                }
                position(t, args[2]);
                return false;
            }
            int c = position(t, args[2]);
            switch (op) {
                case NEXT:
                    return (long) t.nextPosition(c);
                case PREVIOUS:
                    return (long) t.previousPosition(c);
                case KEY:
                    return live(t.keyAt(c), args[2]);
                case VALUE:
                    return live(t.valueAt(c), args[2]);
                case KEY_VALUE:
                    return new MultipleValues(new Object[]{live(t.keyAt(c), args[2]), live(t.valueAt(c), args[2])});
                default:
                    t.setValueAt(c, args[3]);
                    return SConstant.UNSPECIFIED;
            }
        }

        /** The position {@code cursor} is, an entry's in {@code t}. */
        private int position(SHashTable t, Object cursor) {
            if (cursor instanceof Long c && c >= 0 && c < Integer.MAX_VALUE && t.isPosition((int) (long) c)) {
                return (int) (long) c;
            }
            throw notACursor(name, cursor);
        }

        private Object live(Object x, Object cursor) {
            if (x == null) {
                throw notACursor(name, cursor);
            }
            return x;
        }

        @TruffleBoundary
        private static SchemeError notACursor(String who, Object cursor) {
            return SchemeError.of(who + ": not a cursor of an entry of the hash table", cursor);
        }
    }

    /** {@code (%srfi-250-builtin-cursor table key)}: the cursor of key's entry in a built-in table, or -1. */
    static final class BuiltinCursor extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return (long) table("hash-table-cursor-for-key", args[1], true, false).position(args[2]);
        }
    }

    /** {@code (%srfi-250-stored-cursor table key hash)}: the cursor of the stored key key's entry, or -1. */
    static final class StoredCursor extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return (long) table("hash-table-cursor-for-key", args[1], false, false).positionStored(args[2], userHash(args[3]));
        }
    }

    /** {@code (hash-by-identity obj [bound])}, {@code eq?}'s hash, and {@code eqv?}'s. */
    static final class IdentityHash extends PrimitiveNode {
        private final String name;
        private final boolean eqv;

        IdentityHash(String name, boolean eqv) {
            this.name = name;
            this.eqv = eqv;
        }

        @Override
        public Object invoke(Object[] args) {
            long h = hash(args[1], eqv);
            return args.length > 2 ? bounded(name, 2, h, args[2]) : h;
        }

        @TruffleBoundary
        private static long hash(Object x, boolean eqv) {
            return identityHash(x, eqv);
        }
    }

    /**
     * {@code (equal-hash obj [bound])}, and SRFI 69's {@code hash}: {@code equal?}'s hash
     * ({@link #equalHash}).
     */
    static final class EqualHash extends PrimitiveNode {
        private final String name;

        EqualHash(String name) {
            this.name = name;
        }

        @Override
        public Object invoke(Object[] args) {
            long h = equalHash(args[1]);
            return args.length > 2 ? bounded(name, 2, h, args[2]) : h;
        }
    }
}
