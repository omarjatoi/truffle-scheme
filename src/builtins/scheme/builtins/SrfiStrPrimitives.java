package scheme.builtins;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
import scheme.runtime.SchemeError;
import scheme.runtime.value.SBigInteger;
import scheme.runtime.value.SBytevector;
import scheme.runtime.value.SChar;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SPair;
import scheme.runtime.value.SString;

/**
 * The Java primitives of the SRFI group STR (docs/srfi.md, "Groups and order"; AGENTS.md "Areas").
 * Each is named {@code %srfi-<N>-<name>}, for its SRFI's number, and its library renames it on
 * export (design.md D21). Leaves only, as every primitive (AGENTS.md rule 1).
 *
 * <p>
 * <b>SRFI 14's char-sets</b> are inversion lists: the sorted bounds {@code [start0, end0, start1,
 * end1, ...]} of the set's ranges of code points, each range half-open, as an immutable bytevector
 * of big-endian 32-bit integers (the <em>bits</em> of a set). {@code (srfi 14)} wraps the bits in a
 * record of its own, so a char-set is a value of a type of its own that every part of the runtime
 * already prints, compares and serializes, and these primitives take and return the bits. A set
 * holds characters only, so never a surrogate code point; the empty set's bits are empty. Its
 * standard sets come from the JDK's Unicode tables (design.md D9), the same ones {@code (scheme
 * char)}'s classifications read (CharStringPrimitives), so that, for instance,
 * {@code char-set:letter} holds exactly the characters {@code char-alphabetic?} accepts: SRFI 14's
 * Post-finalization note 1, which takes the sets' definitions from Unicode's properties.
 *
 * <p>
 * <b>SRFI 129's titlecase</b> is the JDK's: its titlecase letters (category Lt) and simple titlecase
 * mapping, and {@code string-titlecase}'s full mappings derived from its full upper and lower case
 * ({@link #fullTitlecase}), as the JDK has no full titlecase mapping of its own.
 */
final class SrfiStrPrimitives {

    private SrfiStrPrimitives() {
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
     * This group's primitives: the one list to add to. A constant has the primitive's name and
     * arity, and {@link #node} makes its node when it is first called (design.md D17, "The
     * primitives' registry").
     */
    enum Primitive implements Supplier<PrimitiveNode> {
        // SRFI 14: the bits of char-sets (the class comment).
        CS_ADJOIN("%srfi-14-adjoin", 4, 4, Result.NEW_OBJECT),
        CS_DELETE("%srfi-14-delete", 4, 4, Result.NEW_OBJECT),
        CS_STRING("%srfi-14-string", 2, 2, Result.NEW_OBJECT),
        CS_RANGE("%srfi-14-range", 3, 3, Result.NEW_OBJECT),
        CS_CONTAINS("%srfi-14-contains?", 2, 2),
        CS_SIZE("%srfi-14-size", 1, 1),
        CS_UNION("%srfi-14-union", 2, 2, Result.NEW_OBJECT),
        CS_INTERSECTION("%srfi-14-intersection", 2, 2, Result.NEW_OBJECT),
        CS_DIFFERENCE("%srfi-14-difference", 2, 2, Result.NEW_OBJECT),
        CS_XOR("%srfi-14-xor", 2, 2, Result.NEW_OBJECT),
        CS_COMPLEMENT("%srfi-14-complement", 1, 1, Result.NEW_OBJECT),
        CS_SUBSET("%srfi-14-subset?", 2, 2),
        CS_HASH("%srfi-14-hash", 1, 1),
        CS_TO_LIST("%srfi-14-list", 1, 1, Result.NEW_LIST),
        CS_TO_STRING("%srfi-14-string-of", 1, 1, Result.NEW_OBJECT),
        CS_NEXT("%srfi-14-next", 2, 2),
        CS_STANDARD("%srfi-14-standard", 1, 1, Result.NEW_OBJECT),
        // SRFI 129
        CHAR_TITLE_CASE("%srfi-129-char-title-case?", 1, 1),
        CHAR_TITLECASE("%srfi-129-char-titlecase", 1, 1),
        STRING_TITLECASE("%srfi-129-string-titlecase", 1, 1, Result.NEW_OBJECT);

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

        /**
         * The primitive's node: a {@code return} in each case, typed {@code Object}, so that the
         * JVM's verifier needn't load every node class to check what is returned.
         */
        private Object node() {
            switch (this) {
                case CS_ADJOIN:
                    return new CharSetChars(false);
                case CS_DELETE:
                    return new CharSetChars(true);
                case CS_STRING:
                    return new CharSetString();
                case CS_RANGE:
                    return new CharSetRange();
                case CS_CONTAINS:
                    return new CharSetContains();
                case CS_SIZE:
                    return new CharSetUnary(CharSetUnary.SIZE);
                case CS_UNION:
                    return new CharSetAlgebra(CharSetAlgebra.UNION);
                case CS_INTERSECTION:
                    return new CharSetAlgebra(CharSetAlgebra.INTERSECTION);
                case CS_DIFFERENCE:
                    return new CharSetAlgebra(CharSetAlgebra.DIFFERENCE);
                case CS_XOR:
                    return new CharSetAlgebra(CharSetAlgebra.XOR);
                case CS_COMPLEMENT:
                    return new CharSetUnary(CharSetUnary.COMPLEMENT);
                case CS_SUBSET:
                    return new CharSetSubset();
                case CS_HASH:
                    return new CharSetUnary(CharSetUnary.HASH);
                case CS_TO_LIST:
                    return new CharSetUnary(CharSetUnary.LIST);
                case CS_TO_STRING:
                    return new CharSetUnary(CharSetUnary.STRING);
                case CS_NEXT:
                    return new CharSetNext();
                case CS_STANDARD:
                    return new CharSetStandard();
                case CHAR_TITLE_CASE:
                    return new CharTitle(true);
                case CHAR_TITLECASE:
                    return new CharTitle(false);
                case STRING_TITLECASE:
                    return new StringTitlecase();
            }
            throw new AssertionError(this);
        }
    }

    // ---- SRFI 14: inversion lists -------------------------------------------------------------

    /** One past the last code point. */
    static final int LIMIT = Character.MAX_CODE_POINT + 1;

    /** Every character: the code points but the surrogates. */
    private static final int[] FULL = {0, Character.MIN_SURROGATE, Character.MAX_SURROGATE + 1, LIMIT};

    /** The number of bounds in {@code bits}. */
    static int count(byte[] bits) {
        return bits.length >> 2;
    }

    /** The {@code i}th bound of {@code bits}. */
    static int bound(byte[] bits, int i) {
        int at = i << 2;
        return (bits[at] & 0xff) << 24 | (bits[at + 1] & 0xff) << 16 | (bits[at + 2] & 0xff) << 8 | (bits[at + 3] & 0xff);
    }

    /** The bounds of {@code bits} as integers. */
    @TruffleBoundary
    static int[] bounds(byte[] bits) {
        int[] bounds = new int[count(bits)];
        for (int i = 0; i < bounds.length; i++) {
            bounds[i] = bound(bits, i);
        }
        return bounds;
    }

    /** The bits of the first {@code length} bounds of {@code bounds}: a new immutable bytevector. */
    @TruffleBoundary
    static SBytevector bits(int[] bounds, int length) {
        byte[] bytes = new byte[length << 2];
        for (int i = 0; i < length; i++) {
            int b = bounds[i];
            int at = i << 2;
            bytes[at] = (byte) (b >>> 24);
            bytes[at + 1] = (byte) (b >>> 16);
            bytes[at + 2] = (byte) (b >>> 8);
            bytes[at + 3] = (byte) b;
        }
        return new SBytevector(bytes, true);
    }

    /**
     * The index of the first bound of {@code bits} greater than {@code cp}: odd if {@code cp} is in
     * the set (a range starts at or before it and ends after it), even if not.
     */
    static int search(byte[] bits, int cp) {
        int low = 0;
        int high = count(bits);
        while (low < high) {
            int mid = (low + high) >>> 1;
            if (bound(bits, mid) <= cp) {
                low = mid + 1;
            } else {
                high = mid;
            }
        }
        return low;
    }

    /**
     * {@code a op b}, an operation of {@link CharSetAlgebra}, by a sweep over both lists' bounds in
     * order: a bound of the result is where the operation's value changes.
     */
    @TruffleBoundary
    static int[] combine(int[] a, int[] b, int op) {
        int[] out = new int[a.length + b.length];
        int n = 0;
        int i = 0;
        int j = 0;
        boolean inA = false;
        boolean inB = false;
        boolean in = false;
        while (i < a.length || j < b.length) {
            int next = Math.min(i < a.length ? a[i] : Integer.MAX_VALUE, j < b.length ? b[j] : Integer.MAX_VALUE);
            if (i < a.length && a[i] == next) {
                inA = !inA;
                i++;
            }
            if (j < b.length && b[j] == next) {
                inB = !inB;
                j++;
            }
            boolean now = switch (op) {
                case CharSetAlgebra.UNION -> inA || inB;
                case CharSetAlgebra.INTERSECTION -> inA && inB;
                case CharSetAlgebra.DIFFERENCE -> inA && !inB;
                default -> inA != inB;
            };
            if (now != in) {
                out[n++] = next;
                in = now;
            }
        }
        return Arrays.copyOf(out, n);
    }

    /** The inversion list of a set of code points, given in any order, repeated or not. */
    @TruffleBoundary
    static int[] ofCodePoints(int[] cps, int length) {
        Arrays.sort(cps, 0, length);
        int[] out = new int[2 * length];
        int n = 0;
        for (int i = 0; i < length; i++) {
            int cp = cps[i];
            if (n > 0 && out[n - 1] >= cp) {
                // Repeated, or the next one of the last range.
                out[n - 1] = Math.max(out[n - 1], cp + 1);
            } else {
                out[n++] = cp;
                out[n++] = cp + 1;
            }
        }
        return Arrays.copyOf(out, n);
    }

    /**
     * A char-set's bits, a primitive's argument; only {@code (srfi 14)} passes them, but a program
     * that imports {@code (r7rs %primitives)} could pass any immutable bytevector, whose length is
     * checked so that reading its bounds stays within it.
     */
    static byte[] bitsArg(String who, int position, Object value) {
        if (value instanceof SBytevector bv && bv.immutable && (bv.bytes.length & 3) == 0) {
            return bv.bytes;
        }
        throw ControlPrimitives.notA(who, position, "char-set's bits", value);
    }

    /** {@code who} is the name of the procedure whose error it is, a string. */
    static String whoArg(Object value) {
        if (value instanceof SString s) {
            return name(s);
        }
        throw ControlPrimitives.notA("srfi-14", 1, "procedure name", value);
    }

    @TruffleBoundary
    private static String name(SString s) {
        return s.toString();
    }

    /**
     * {@code (%srfi-14-adjoin who position bits chars)} and
     * {@code (%srfi-14-delete who position bits chars)}: the set with the characters of the list
     * {@code chars} added or removed. In an error, {@code who} names the procedure
     * ({@code list->char-set}, {@code char-set-adjoin}, ...), and {@code position} is the list's
     * position among its arguments, or, negated, the position of the first of its rest arguments
     * that the list holds.
     */
    static final class CharSetChars extends PrimitiveNode {
        private final boolean delete;

        CharSetChars(boolean delete) {
            this.delete = delete;
        }

        @Override
        public Object invoke(Object[] args) {
            if (!(args[2] instanceof Long position)) {
                throw ControlPrimitives.notA("srfi-14-adjoin", 2, "position", args[2]);
            }
            return apply(whoArg(args[1]), (int) (long) position, bitsArg("srfi-14-adjoin", 3, args[3]), args[4], delete);
        }

        @TruffleBoundary
        private static SBytevector apply(String who, int position, byte[] bits, Object chars, boolean delete) {
            Object[] items = Lists.toArray(who, Math.abs(position), chars);
            int[] cps = new int[items.length];
            for (int i = 0; i < items.length; i++) {
                if (!(items[i] instanceof SChar c)) {
                    throw position > 0 ? SchemeError.element(who, position, "character", items[i]) : SchemeError.argument(who, i - position, "character", items[i]);
                }
                cps[i] = c.codePoint;
            }
            int[] result = combine(bounds(bits), ofCodePoints(cps, cps.length), delete ? CharSetAlgebra.DIFFERENCE : CharSetAlgebra.UNION);
            return bits(result, result.length);
        }
    }

    /** {@code (%srfi-14-string bits string)}: the set with the string's characters added. */
    static final class CharSetString extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return apply(bitsArg("string->char-set", 2, args[1]), CharStringPrimitives.stringArg("string->char-set", 1, args[2]));
        }

        @TruffleBoundary
        private static SBytevector apply(byte[] bits, SString s) {
            int[] cps = new int[s.length()];
            for (int i = 0; i < cps.length; i++) {
                cps[i] = s.codePointAt(i);
            }
            int[] result = combine(bounds(bits), ofCodePoints(cps, cps.length), CharSetAlgebra.UNION);
            return bits(result, result.length);
        }
    }

    /**
     * {@code (%srfi-14-range bits lower upper)}: {@code ucs-range->char-set}'s, the set with the
     * characters of {@code [lower, upper)} added. Its codes that are no characters here, the
     * surrogates and every code from {@code #x110000} up, are no UCS characters either, so SRFI 14
     * has them ignored whatever its {@code error?} ("unassigned UCS values ... are silently
     * ignored"): every UCS character is a character here, so {@code error?} never applies.
     */
    static final class CharSetRange extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return apply(bitsArg("ucs-range->char-set", 4, args[1]), args[2], args[3]);
        }

        @TruffleBoundary
        private static SBytevector apply(byte[] bits, Object lowerArg, Object upperArg) {
            long lower = codeArg(1, lowerArg);
            long upper = codeArg(2, upperArg);
            if (upper < lower) {
                throw SchemeError.argument("ucs-range->char-set", 2, "integer not less than argument 1", upperArg);
            }
            int[] range = lower < upper && lower < LIMIT ? new int[]{(int) lower, (int) Math.min(upper, LIMIT)} : new int[0];
            int[] result = combine(bounds(bits), combine(range, FULL, CharSetAlgebra.INTERSECTION), CharSetAlgebra.UNION);
            return bits(result, result.length);
        }

        /** A bound of the range: a non-negative exact integer; a big one is past every character. */
        private static long codeArg(int position, Object value) {
            if (value instanceof Long n && n >= 0) {
                return n;
            } else if (value instanceof SBigInteger b && b.value.signum() > 0) {
                return Long.MAX_VALUE;
            }
            throw SchemeError.argument("ucs-range->char-set", position, "non-negative exact integer", value);
        }
    }

    /** {@code (%srfi-14-contains? bits char)}. */
    static final class CharSetContains extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            byte[] bits = bitsArg("char-set-contains?", 1, args[1]);
            int cp = CharStringPrimitives.charArg("char-set-contains?", 2, args[2]).codePoint;
            return (search(bits, cp) & 1) != 0;
        }
    }

    /** {@code (%srfi-14-subset? a b)}: whether every character of {@code a} is in {@code b}. */
    static final class CharSetSubset extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            byte[] a = bitsArg("char-set<=", 1, args[1]);
            byte[] b = bitsArg("char-set<=", 2, args[2]);
            return subset(a, b);
        }

        @TruffleBoundary
        private static boolean subset(byte[] a, byte[] b) {
            // Each range of a lies within one range of b.
            for (int i = 0; i < count(a); i += 2) {
                int at = search(b, bound(a, i));
                if ((at & 1) == 0 || bound(b, at) < bound(a, i + 1)) {
                    return false;
                }
            }
            return true;
        }
    }

    /** The binary operations of the set algebra; their n-ary forms are {@code (srfi 14)}'s. */
    static final class CharSetAlgebra extends PrimitiveNode {
        static final int UNION = 0;
        static final int INTERSECTION = 1;
        static final int DIFFERENCE = 2;
        static final int XOR = 3;

        private final int op;

        CharSetAlgebra(int op) {
            this.op = op;
        }

        @Override
        public Object invoke(Object[] args) {
            return apply(bitsArg("srfi-14", 1, args[1]), bitsArg("srfi-14", 2, args[2]), op);
        }

        @TruffleBoundary
        private static SBytevector apply(byte[] a, byte[] b, int op) {
            int[] result = combine(bounds(a), bounds(b), op);
            return bits(result, result.length);
        }
    }

    /** The one-set operations: size, complement, hash, and the set's characters as a list or a string. */
    static final class CharSetUnary extends PrimitiveNode {
        static final int SIZE = 0;
        static final int COMPLEMENT = 1;
        static final int HASH = 2;
        static final int LIST = 3;
        static final int STRING = 4;

        private final int op;

        CharSetUnary(int op) {
            this.op = op;
        }

        @Override
        public Object invoke(Object[] args) {
            return apply(bitsArg("srfi-14", 1, args[1]), op);
        }

        @TruffleBoundary
        private static Object apply(byte[] bits, int op) {
            switch (op) {
                case SIZE:
                    return (long) size(bits);
                case COMPLEMENT: {
                    int[] result = combine(FULL, bounds(bits), CharSetAlgebra.DIFFERENCE);
                    return bits(result, result.length);
                }
                case HASH:
                    // Of the bounds, which are the same for equal sets: a non-negative fixnum.
                    return (long) (Arrays.hashCode(bounds(bits)) & Integer.MAX_VALUE);
                case LIST: {
                    // Built from the last character back, so the list is in increasing order.
                    Object list = SConstant.EMPTY_LIST;
                    for (int i = count(bits) - 2; i >= 0; i -= 2) {
                        int start = bound(bits, i);
                        for (int cp = bound(bits, i + 1) - 1; cp >= start; cp--) {
                            list = new SPair(SChar.of(cp), list);
                        }
                    }
                    return list;
                }
                default: {
                    int[] cps = new int[size(bits)];
                    int n = 0;
                    for (int i = 0; i < count(bits); i += 2) {
                        for (int cp = bound(bits, i); cp < bound(bits, i + 1); cp++) {
                            cps[n++] = cp;
                        }
                    }
                    return SString.ofCodePoints(cps, n);
                }
            }
        }

        private static int size(byte[] bits) {
            int size = 0;
            for (int i = 0; i < count(bits); i += 2) {
                size += bound(bits, i + 1) - bound(bits, i);
            }
            return size;
        }
    }

    /**
     * {@code (%srfi-14-next bits cp)}: the least character of the set from {@code cp} on, as its
     * code point, or {@code #f}: a cursor of {@code (srfi 14)} is the code point of its character.
     */
    static final class CharSetNext extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            byte[] bits = bitsArg("char-set-cursor-next", 1, args[1]);
            if (!(args[2] instanceof Long cp) || cp < 0) {
                throw ControlPrimitives.notA("char-set-cursor-next", 2, "cursor", args[2]);
            }
            if (cp >= LIMIT) {
                return false;
            }
            int at = search(bits, (int) (long) cp);
            if ((at & 1) != 0) {
                return cp;
            }
            return at < count(bits) ? (Object) (long) bound(bits, at) : (Object) false;
        }
    }

    /**
     * {@code (%srfi-14-standard index)}: a standard set's bits, by its index in
     * {@link StandardSets#NAMES}.
     */
    static final class CharSetStandard extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            if (args[1] instanceof Long i && i >= 0 && i < StandardSets.NAMES.length) {
                return get((int) (long) i);
            }
            throw ControlPrimitives.notA("srfi-14-standard", 1, "standard char-set's index", args[1]);
        }

        @TruffleBoundary
        private static SBytevector get(int i) {
            int[] bounds = StandardSets.SETS[i];
            return bits(bounds, bounds.length);
        }
    }

    /**
     * SRFI 14's standard sets, by the definitions of its Post-finalization note 1 (the SRFI 14
     * repository's contrib/unicode-2019/CharsetDefs.html), from the JDK's Unicode tables: computed
     * once, when one is first asked for, in one pass over the code points (some 30 ms on the JVM).
     * Where a set is one of {@code (scheme char)}'s classifications, its test is the one
     * CharStringPrimitives's {@code CharUnary} makes, which {@code SrfiStrTest} checks on every code
     * point: calling those nodes here would take five times as long.
     */
    static final class StandardSets {
        /** The sets, in the order of {@code (srfi 14)}'s {@code %srfi-14-standard} indexes. */
        static final String[] NAMES = {"lower-case", "upper-case", "title-case", "letter", "digit", "letter+digit", "graphic", "printing", "whitespace", "iso-control",
                        "punctuation", "symbol", "hex-digit", "blank", "ascii", "empty", "full"};

        /** The sets' bounds, by their indexes in {@link #NAMES}. */
        static final int[][] SETS = compute();

        private StandardSets() {
        }

        private static int[][] compute() {
            int[][] bounds = new int[NAMES.length][16];
            int[] lengths = new int[NAMES.length];
            int previous = 0;
            for (int cp = 0; cp <= LIMIT; cp++) {
                int mask = 0;
                if (cp < LIMIT && !(cp >= Character.MIN_SURROGATE && cp <= Character.MAX_SURROGATE)) {
                    mask = sets(cp);
                }
                for (int changed = mask ^ previous; changed != 0; changed &= changed - 1) {
                    int set = Integer.numberOfTrailingZeros(changed);
                    if (lengths[set] == bounds[set].length) {
                        bounds[set] = Arrays.copyOf(bounds[set], 2 * lengths[set]);
                    }
                    bounds[set][lengths[set]++] = cp;
                }
                previous = mask;
            }
            int[][] sets = new int[NAMES.length][];
            for (int set = 0; set < NAMES.length; set++) {
                sets[set] = Arrays.copyOf(bounds[set], lengths[set]);
            }
            return sets;
        }

        /**
         * The standard sets that contain the character {@code cp}, a bit each, by index. A code
         * point that Unicode doesn't assign, or assigns for private use, takes a fast path: none of
         * {@code (scheme char)}'s classifications accepts one.
         */
        private static int sets(int cp) {
            int type = Character.getType(cp);
            int mask = 1 << 16;
            if (cp < 0x80) {
                mask |= 1 << 14;
            }
            if (cp <= 0x1f || (cp >= 0x7f && cp <= 0x9f)) {
                mask |= 1 << 9;
            }
            if ((cp >= '0' && cp <= '9') || (cp >= 'a' && cp <= 'f') || (cp >= 'A' && cp <= 'F')) {
                mask |= 1 << 12;
            }
            if (type == Character.UNASSIGNED || type == Character.PRIVATE_USE) {
                return mask;
            }
            // char-lower-case?, char-upper-case?, char-alphabetic?, char-numeric? and
            // char-whitespace? (CharStringPrimitives.CharUnary).
            boolean lower = Character.isLowerCase(cp);
            boolean upper = Character.isUpperCase(cp);
            boolean alphabetic = Character.isAlphabetic(cp);
            boolean numeric = type == Character.DECIMAL_DIGIT_NUMBER;
            boolean whitespace = Character.isSpaceChar(cp) || (cp >= 0x9 && cp <= 0xd) || cp == 0x85;
            boolean graphic = graphic(type);
            mask |= (lower ? 1 : 0) | (upper ? 1 << 1 : 0) | (type == Character.TITLECASE_LETTER ? 1 << 2 : 0) | (alphabetic ? 1 << 3 : 0) | (numeric ? 1 << 4 : 0);
            mask |= (alphabetic || numeric ? 1 << 5 : 0) | (graphic ? 1 << 6 : 0) | (graphic || whitespace ? 1 << 7 : 0) | (whitespace ? 1 << 8 : 0);
            mask |= (punctuation(type) ? 1 << 10 : 0) | (symbol(type) ? 1 << 11 : 0) | (type == Character.SPACE_SEPARATOR || cp == '\t' ? 1 << 13 : 0);
            return mask;
        }

        /** Categories L*, N*, M*, S* and P*. */
        private static boolean graphic(int type) {
            switch (type) {
                case Character.UPPERCASE_LETTER, Character.LOWERCASE_LETTER, Character.TITLECASE_LETTER, Character.MODIFIER_LETTER, Character.OTHER_LETTER,
                                Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER, Character.NON_SPACING_MARK, Character.ENCLOSING_MARK,
                                Character.COMBINING_SPACING_MARK:
                    return true;
                default:
                    return punctuation(type) || symbol(type);
            }
        }

        private static boolean punctuation(int type) {
            switch (type) {
                case Character.CONNECTOR_PUNCTUATION, Character.DASH_PUNCTUATION, Character.START_PUNCTUATION, Character.END_PUNCTUATION, Character.INITIAL_QUOTE_PUNCTUATION,
                                Character.FINAL_QUOTE_PUNCTUATION, Character.OTHER_PUNCTUATION:
                    return true;
                default:
                    return false;
            }
        }

        private static boolean symbol(int type) {
            switch (type) {
                case Character.MATH_SYMBOL, Character.CURRENCY_SYMBOL, Character.MODIFIER_SYMBOL, Character.OTHER_SYMBOL:
                    return true;
                default:
                    return false;
            }
        }
    }

    // ---- SRFI 129 ----------------------------------------------------------------------------

    /** {@code char-title-case?} (category Lt) and {@code char-titlecase} (the simple mapping). */
    static final class CharTitle extends PrimitiveNode {
        private final boolean predicate;

        CharTitle(boolean predicate) {
            this.predicate = predicate;
        }

        @Override
        public Object invoke(Object[] args) {
            int cp = CharStringPrimitives.charArg(predicate ? "char-title-case?" : "char-titlecase", 1, args[1]).codePoint;
            return predicate ? (Object) isTitleCase(cp) : (Object) SChar.of(titlecase(cp));
        }

        @TruffleBoundary
        private static boolean isTitleCase(int cp) {
            return Character.isTitleCase(cp);
        }

        @TruffleBoundary
        private static int titlecase(int cp) {
            return Character.toTitleCase(cp);
        }
    }

    /**
     * {@code (string-titlecase string)}: SRFI 129's. A character that starts the string or follows a
     * character that is not cased gets its full titlecase mapping ({@link #fullTitlecase}); every
     * other one its full lowercase mapping, from the JDK's lowercasing of the whole string, so that
     * a capital sigma is final or not by its context in the string (Unicode's Final_Sigma). Neither
     * mapping is language-sensitive ({@link Locale#ROOT}).
     */
    static final class StringTitlecase extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return titlecase(CharStringPrimitives.stringArg("string-titlecase", 1, args[1]));
        }

        @TruffleBoundary
        static SString titlecase(SString s) {
            String string = s.toString();
            String lower = string.toLowerCase(Locale.ROOT);
            StringBuilder out = new StringBuilder(string.length());
            int at = 0;
            boolean afterCased = false;
            for (int i = 0; i < s.length(); i++) {
                int cp = s.codePointAt(i);
                // The lowercasing of the whole string maps each character on its own but the capital
                // sigma, which keeps its length: so its part for this character is as long as the
                // character's own lowercasing.
                String own = Character.toString(cp).toLowerCase(Locale.ROOT);
                if (afterCased) {
                    out.append(cp == 0x3a3 ? lower.substring(at, at + own.length()) : own);
                } else {
                    out.append(fullTitlecase(cp));
                }
                at += own.length();
                afterCased = isCased(cp);
            }
            return SString.of(out.toString());
        }
    }

    /** Unicode's Cased: Lowercase, Uppercase or Lt. */
    static boolean isCased(int cp) {
        return Character.isLowerCase(cp) || Character.isUpperCase(cp) || Character.isTitleCase(cp);
    }

    /**
     * The full titlecase mapping of {@code cp} (Unicode's SpecialCasing.txt, its unconditional
     * mappings), which the JDK has no table of: derived from its full uppercase mapping. Where that
     * is one character, it is the simple titlecase mapping. Where it is several, the mapping is
     * either a titlecase letter, the simple mapping (Greek letters with ypogegrammeni: ᾳ is ᾼ, not
     * ΑΙ), or the uppercase mapping up to its first cased character and the rest in lower case (ß
     * is Ss, ﬂ Fl, ŉ ʼN), the iota that an ypogegrammeni became in upper case becoming it again (ᾲ
     * is Ὰͅ). {@code SrfiStrTest} checks this against SpecialCasing's titlecase mappings.
     */
    @TruffleBoundary
    static String fullTitlecase(int cp) {
        String upper = Character.toString(cp).toUpperCase(Locale.ROOT);
        int title = Character.toTitleCase(cp);
        if (upper.codePointCount(0, upper.length()) == 1 || Character.isTitleCase(title)) {
            return Character.toString(title);
        }
        StringBuilder out = new StringBuilder(upper.length());
        boolean cased = false;
        for (int i = 0; i < upper.length();) {
            int c = upper.codePointAt(i);
            i += Character.charCount(c);
            if (!cased) {
                out.appendCodePoint(c);
                cased = isCased(c);
            } else if (c == 0x399) {
                out.append('ͅ');
            } else {
                out.append(Character.toString(c).toLowerCase(Locale.ROOT));
            }
        }
        return out.toString();
    }
}
