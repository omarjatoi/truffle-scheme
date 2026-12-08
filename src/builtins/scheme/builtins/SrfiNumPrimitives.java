package scheme.builtins;

import java.math.BigInteger;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.dsl.Fallback;
import com.oracle.truffle.api.dsl.GenerateInline;
import com.oracle.truffle.api.dsl.Specialization;
import com.oracle.truffle.api.nodes.Node;

import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
import scheme.runtime.value.SBigInteger;
import scheme.runtime.value.SVector;

/**
 * The Java primitives of the SRFI group NUM (docs/srfi.md, "Groups and order"; AGENTS.md "Areas").
 * Each is named {@code %srfi-<N>-<name>}, for its SRFI's number, and its library renames it on
 * export (design.md D21). Leaves only, as every primitive (AGENTS.md rule 1).
 *
 * <p>
 * SRFI 27's core generator (plan.md M15-35; design.md D21, "Random sources"): Pierre L'Ecuyer's
 * MRG32k3a, the generator of SRFI 27's sample implementation, whose Scheme (src/srfi's
 * {@code 27/mrg32k3a.scm}) does the rest. A state is a mutable vector of six fixnums with
 * {@code long[]} storage, x10, x11, x12 below m1 and x20, x21, x22 below m2, neither triple all
 * zeros, which (srfi 27)'s random sources keep and never hand out. The primitives step it in
 * {@code long} arithmetic, as the sample's Scheme-only core generator ({@code mrg32k3a-a.scm})
 * does in exact integers: every product is below 2^53, so the values are the sample's.
 *
 * <p>
 * SRFI 151's core operations (plan.md M15-31): {@code bitwise-not}, {@code -and}, {@code -ior},
 * {@code -xor}, {@code arithmetic-shift}, {@code bit-count}, {@code integer-length},
 * {@code bitwise-if}, {@code bit-set?}, {@code copy-bit}, {@code first-set-bit} and
 * {@code bit-field}, each a node with a fixnum specialization and BigInteger behind a boundary;
 * (srfi 151)'s Scheme, the sample's, builds the rest on them, and (srfi 60) re-exports them.
 */
final class SrfiNumPrimitives {

    private SrfiNumPrimitives() {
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
        // SRFI 27, Sources of Random Bits: (srfi 27) renames each to %<name>.
        MRG32K3A_PACK_STATE("%srfi-27-mrg32k3a-pack-state", 1, 1, Result.NEW_OBJECT),
        MRG32K3A_RANDOM_STATE("%srfi-27-mrg32k3a-random-state", 0, 0, Result.NEW_OBJECT),
        MRG32K3A_RANDOM_INTEGER("%srfi-27-mrg32k3a-random-integer", 2, 2, Result.VALUE),
        MRG32K3A_RANDOM_REAL("%srfi-27-mrg32k3a-random-real", 1, 1, Result.VALUE),
        // SRFI 151, Bitwise Operations: (srfi 151) exports each as <name>, and (srfi 60) some
        // under its own names too.
        BITWISE_NOT("%srfi-151-bitwise-not", 1, 1, Result.NEW_OBJECT),
        BITWISE_AND("%srfi-151-bitwise-and", 0, -1, Result.NEW_OBJECT),
        BITWISE_IOR("%srfi-151-bitwise-ior", 0, -1, Result.NEW_OBJECT),
        BITWISE_XOR("%srfi-151-bitwise-xor", 0, -1, Result.NEW_OBJECT),
        ARITHMETIC_SHIFT("%srfi-151-arithmetic-shift", 2, 2, Result.NEW_OBJECT),
        BIT_COUNT("%srfi-151-bit-count", 1, 1, Result.VALUE),
        INTEGER_LENGTH("%srfi-151-integer-length", 1, 1, Result.VALUE),
        BITWISE_IF("%srfi-151-bitwise-if", 3, 3, Result.NEW_OBJECT),
        BIT_SET("%srfi-151-bit-set?", 2, 2, Result.VALUE),
        COPY_BIT("%srfi-151-copy-bit", 3, 3, Result.NEW_OBJECT),
        FIRST_SET_BIT("%srfi-151-first-set-bit", 1, 1, Result.VALUE),
        BIT_FIELD("%srfi-151-bit-field", 3, 3, Result.NEW_OBJECT);

        final PrimitiveSpec spec;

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
                case MRG32K3A_PACK_STATE:
                    return new PackState();
                case MRG32K3A_RANDOM_STATE:
                    return new RandomState();
                case MRG32K3A_RANDOM_INTEGER:
                    return new RandomInteger();
                case MRG32K3A_RANDOM_REAL:
                    return new RandomReal();
                case BITWISE_NOT:
                    return new Unary(UnaryOp.NOT);
                case BITWISE_AND:
                    return new Logic(LogicOp.AND);
                case BITWISE_IOR:
                    return new Logic(LogicOp.IOR);
                case BITWISE_XOR:
                    return new Logic(LogicOp.XOR);
                case ARITHMETIC_SHIFT:
                    return new ArithmeticShift();
                case BIT_COUNT:
                    return new Unary(UnaryOp.BIT_COUNT);
                case INTEGER_LENGTH:
                    return new Unary(UnaryOp.INTEGER_LENGTH);
                case BITWISE_IF:
                    return new BitwiseIf();
                case BIT_SET:
                    return new BitSet();
                case COPY_BIT:
                    return new CopyBit();
                case FIRST_SET_BIT:
                    return new Unary(UnaryOp.FIRST_SET_BIT);
                case BIT_FIELD:
                    return new BitField();
                default:
                    throw new IllegalStateException(name());
            }
        }
    }

    // ---- MRG32k3a --------------------------------------------------------------------------------

    /** The modulus of the first component, 2^32 - 209: the integers' range. */
    static final long M1 = 4294967087L;
    /** The modulus of the second component, 2^32 - 22853. */
    static final long M2 = 4294944443L;
    /** The recursion's coefficients: a12, -a13, a21 and -a23. */
    private static final long A12 = 1403580;
    private static final long A13N = 810728;
    private static final long A21 = 527612;
    private static final long A23N = 1370589;
    /** 1/(m1 + 1), as the sample writes it: the real {@code (x + 1) * NORM} lies in (0, 1). */
    private static final double NORM = 0.0000000002328306549295728;

    private static final String STATE = "state of MRG32k3a";

    /** The state {@code x}, a mutable vector of six fixnums with {@code long[]} storage; else null. */
    private static long[] state(Object x) {
        if (x instanceof SVector v && v.length == 6 && v.isLongs() && !v.immutable) {
            return v.longs();
        }
        return null;
    }

    /**
     * Advances the state {@code s} a step and returns the generator's next value, in {0..m1-1}: the
     * sample's {@code mrg32k3a-random-m1}.
     */
    static long next(long[] s) {
        long x10 = Math.floorMod(A12 * s[1] - A13N * s[2], M1);
        long x20 = Math.floorMod(A21 * s[3] - A23N * s[5], M2);
        s[2] = s[1];
        s[1] = s[0];
        s[0] = x10;
        s[5] = s[4];
        s[4] = s[3];
        s[3] = x20;
        return Math.floorMod(x10 - x20, M1);
    }

    /** The next integer in {0..range-1}, range in {1..m1}, by the rejection method, as the sample. */
    static long nextInteger(long[] s, long range) {
        long q = M1 / range;
        long qn = q * range;
        long x = next(s);
        while (x >= qn) {
            x = next(s);
        }
        return x / q;
    }

    /** The next real in (0, 1), as the sample: {@code (x + 1)/(m1 + 1)}, a flonum. */
    static double nextReal(long[] s) {
        return NORM * (1.0 + next(s));
    }

    /** Whether the six numbers make a state: each below its modulus, neither triple all zeros. */
    static boolean isState(long[] s) {
        for (int i = 0; i < 6; i++) {
            if (s[i] < 0 || s[i] >= (i < 3 ? M1 : M2)) {
                return false;
            }
        }
        return (s[0] | s[1] | s[2]) != 0 && (s[3] | s[4] | s[5]) != 0;
    }

    // ---- The primitives --------------------------------------------------------------------------

    /**
     * {@code (%srfi-27-mrg32k3a-pack-state v)}: a new state with the six numbers of the vector
     * {@code v}, which (srfi 27) has checked ({@code mrg32k3a-state-set}), as the sample's
     * {@code mrg32k3a-pack-state} makes a copy.
     */
    static final class PackState extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return pack(args[1]);
        }

        @TruffleBoundary
        private static SVector pack(Object x) {
            if (x instanceof SVector v && v.length == 6) {
                long[] s = new long[6];
                for (int i = 0; i < 6; i++) {
                    if (!(v.get(i) instanceof Long l)) {
                        throw ControlPrimitives.notA("mrg32k3a-pack-state", 1, "vector of six numbers that make a " + STATE, x);
                    }
                    s[i] = l;
                }
                if (isState(s)) {
                    return new SVector(s, false);
                }
            }
            throw ControlPrimitives.notA("mrg32k3a-pack-state", 1, "vector of six numbers that make a " + STATE, x);
        }
    }

    /**
     * {@code (%srfi-27-mrg32k3a-random-state)}: a new state drawn from the operating system's
     * entropy source, each number uniform below its modulus, neither triple all zeros
     * ({@code random-source-randomize!}). The {@link SecureRandom} is made at the call, never kept
     * in a static field: this class is initialized when the native image is built, and a generator
     * made then would be seeded then (design.md D21, "Random sources").
     */
    static final class RandomState extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            return randomState();
        }

        @TruffleBoundary
        static SVector randomState() {
            SecureRandom random = new SecureRandom();
            long[] s = new long[6];
            do {
                for (int i = 0; i < 6; i++) {
                    s[i] = uniform(random, i < 3 ? M1 : M2);
                }
            } while (!isState(s));
            return new SVector(s, false);
        }

        /** Uniform in {0..bound-1}, bound below 2^32, from 32 bits a draw, by rejection. */
        private static long uniform(SecureRandom random, long bound) {
            long limit = (1L << 32) - (1L << 32) % bound;
            long x = random.nextInt() & 0xffffffffL;
            while (x >= limit) {
                x = random.nextInt() & 0xffffffffL;
            }
            return x % bound;
        }
    }

    /**
     * {@code (%srfi-27-mrg32k3a-random-integer state range)}: advances the state and returns the
     * next integer in {0..range-1}, range a fixnum in {1..m1} (the sample's
     * {@code mrg32k3a-random-integer}).
     */
    static final class RandomInteger extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            long[] s = state(args[1]);
            if (s == null) {
                throw ControlPrimitives.notA("mrg32k3a-random-integer", 1, STATE, args[1]);
            }
            if (!(args[2] instanceof Long range) || range < 1 || range > M1) {
                throw ControlPrimitives.notA("mrg32k3a-random-integer", 2, "exact integer from 1 to " + M1, args[2]);
            }
            return nextInteger(s, range);
        }
    }

    /**
     * {@code (%srfi-27-mrg32k3a-random-real state)}: advances the state and returns the next real in
     * (0, 1), a flonum (the sample's {@code mrg32k3a-random-real}).
     */
    static final class RandomReal extends PrimitiveNode {
        @Override
        public Object invoke(Object[] args) {
            long[] s = state(args[1]);
            if (s == null) {
                throw ControlPrimitives.notA("mrg32k3a-random-real", 1, STATE, args[1]);
            }
            return nextReal(s);
        }
    }

    // ---- SRFI 151: bitwise operations ------------------------------------------------------------

    /*
     * On exact integers as two's complement bit strings (plan.md M15-31). Each primitive has a fixnum
     * specialization that stays in long arithmetic while its result fits, and goes, for anything
     * else (an SBigInteger argument, a result past the long range, a wrong argument), to a method
     * behind a boundary that computes in BigInteger, whose and, or, xor, not, shifts, bitCount,
     * bitLength, testBit, setBit, clearBit and getLowestSetBit are two's complement on negative
     * numbers too, as SRFI 151's operations are. A result that fits in a long is demoted
     * (SBigInteger.normalize, design.md D1).
     */

    /** The exact integer {@code x} as a BigInteger. */
    static BigInteger big(Object x) {
        return x instanceof Long l ? BigInteger.valueOf(l) : ((SBigInteger) x).value;
    }

    /** {@code x}, {@code who}'s argument number {@code position}, if it is an exact integer. */
    static Object integer(String who, int position, Object x) {
        if (x instanceof Long || x instanceof SBigInteger) {
            return x;
        }
        throw Arithmetic.notA(who, position, "exact integer", x);
    }

    /**
     * A bit index, {@code who}'s argument number {@code position}: a non-negative exact integer, a
     * bignum as {@code Long.MAX_VALUE}, past every bit of every integer that differs from its sign.
     */
    @TruffleBoundary
    static long index(String who, int position, Object x) {
        if (x instanceof Long l && l >= 0) {
            return l;
        } else if (x instanceof SBigInteger b && b.value.signum() > 0) {
            return Long.MAX_VALUE;
        }
        throw Arithmetic.notA(who, position, "non-negative exact integer", x);
    }

    /** The one-argument operations. */
    enum UnaryOp {
        NOT("bitwise-not"),
        BIT_COUNT("bit-count"),
        INTEGER_LENGTH("integer-length"),
        FIRST_SET_BIT("first-set-bit");

        final String who;

        UnaryOp(String who) {
            this.who = who;
        }
    }

    /**
     * {@code (bitwise-not i)}; {@code (bit-count i)}, the 1 bits of a non-negative integer and the 0
     * bits of a negative one (BigInteger's bitCount); {@code (integer-length i)} (its bitLength);
     * and {@code (first-set-bit i)}, -1 for 0 (its getLowestSetBit).
     */
    static final class Unary extends PrimitiveNode {
        @Child private UnaryNode node;

        Unary(UnaryOp op) {
            this.node = SrfiNumPrimitivesFactory.UnaryNodeGen.create(op);
        }

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1]);
        }
    }

    @GenerateInline(false)
    abstract static class UnaryNode extends Node {
        final UnaryOp op;

        UnaryNode(UnaryOp op) {
            this.op = op;
        }

        abstract Object execute(Object n);

        @Specialization
        long doLong(long n) {
            switch (op) {
                case NOT:
                    return ~n;
                case BIT_COUNT:
                    // The bits that differ from the sign bit, as BigInteger's bitCount.
                    return Long.bitCount(n ^ n >> 63);
                case INTEGER_LENGTH:
                    return Long.SIZE - Long.numberOfLeadingZeros(n ^ n >> 63);
                case FIRST_SET_BIT:
                    return n == 0 ? -1 : Long.numberOfTrailingZeros(n);
                default:
                    throw CompilerDirectives.shouldNotReachHere(op.who);
            }
        }

        @Fallback
        Object doGeneric(Object n) {
            return unary(op, n);
        }
    }

    @TruffleBoundary
    static Object unary(UnaryOp op, Object n) {
        BigInteger x = big(integer(op.who, 1, n));
        switch (op) {
            case NOT:
                return SBigInteger.normalize(x.not());
            case BIT_COUNT:
                return (long) x.bitCount();
            case INTEGER_LENGTH:
                return (long) x.bitLength();
            case FIRST_SET_BIT:
                return (long) x.getLowestSetBit();
            default:
                throw CompilerDirectives.shouldNotReachHere(op.who);
        }
    }

    /** The associative operations of any number of arguments, and their identities. */
    enum LogicOp {
        AND("bitwise-and", -1L),
        IOR("bitwise-ior", 0L),
        XOR("bitwise-xor", 0L);

        final String who;
        final Long identity;

        LogicOp(String who, Long identity) {
            this.who = who;
            this.identity = identity;
        }
    }

    /** {@code (bitwise-and i ...)}, {@code (bitwise-ior i ...)}, {@code (bitwise-xor i ...)}. */
    static final class Logic extends PrimitiveNode {
        private final LogicOp op;
        @Child private LogicNode node;

        Logic(LogicOp op) {
            this.op = op;
            this.node = SrfiNumPrimitivesFactory.LogicNodeGen.create(op);
        }

        @Override
        public Object invoke(Object[] args) {
            if (args.length == 1) {
                return op.identity;
            }
            Object acc = integer(op.who, 1, args[1]);
            for (int i = 2; i < args.length; i++) {
                acc = node.execute(acc, args[i], i);
            }
            return acc;
        }
    }

    /** Of the result so far, {@code a}, an exact integer, and argument number {@code position}. */
    @GenerateInline(false)
    abstract static class LogicNode extends Node {
        final LogicOp op;

        LogicNode(LogicOp op) {
            this.op = op;
        }

        abstract Object execute(Object a, Object b, int position);

        @Specialization
        long doLong(long a, long b, @SuppressWarnings("unused") int position) {
            switch (op) {
                case AND:
                    return a & b;
                case IOR:
                    return a | b;
                case XOR:
                    return a ^ b;
                default:
                    throw CompilerDirectives.shouldNotReachHere(op.who);
            }
        }

        @Fallback
        Object doGeneric(Object a, Object b, int position) {
            return logic(op, a, b, position);
        }
    }

    @TruffleBoundary
    static Object logic(LogicOp op, Object a, Object b, int position) {
        BigInteger x = big(a);
        BigInteger y = big(integer(op.who, position, b));
        switch (op) {
            case AND:
                return SBigInteger.normalize(x.and(y));
            case IOR:
                return SBigInteger.normalize(x.or(y));
            case XOR:
                return SBigInteger.normalize(x.xor(y));
            default:
                throw CompilerDirectives.shouldNotReachHere(op.who);
        }
    }

    /** {@code (arithmetic-shift i count)}: {@code i * 2^count}, rounded toward minus infinity. */
    static final class ArithmeticShift extends PrimitiveNode {
        @Child private ShiftNode node = SrfiNumPrimitivesFactory.ShiftNodeGen.create();

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2]);
        }
    }

    @GenerateInline(false)
    abstract static class ShiftNode extends Node {
        abstract Object execute(Object n, Object count);

        @Specialization
        static Object doLong(long n, long count) {
            if (count < 0) {
                // Java's shifts take the count mod 64: from 64 on, every bit is the sign.
                return count > -Long.SIZE ? n >> -count : n >> Long.SIZE - 1;
            } else if (count < Long.SIZE) {
                long r = n << count;
                if (CompilerDirectives.injectBranchProbability(CompilerDirectives.FASTPATH_PROBABILITY, r >> count == n)) {
                    return r;
                }
            } else if (n == 0) {
                return 0L;
            }
            return shift(n, count);
        }

        @Fallback
        static Object doGeneric(Object n, Object count) {
            return shift(n, count);
        }
    }

    @TruffleBoundary
    static Object shift(Object n, Object count) {
        BigInteger x = big(integer("arithmetic-shift", 1, n));
        BigInteger c = big(integer("arithmetic-shift", 2, count));
        if (x.signum() == 0) {
            return 0L;
        } else if (c.signum() < 0) {
            // Shifted right by 2^31 bits or more, BigInteger's whole range, every bit is the sign.
            return c.bitLength() > 31 ? (Object) (x.signum() < 0 ? -1L : 0L) : SBigInteger.normalize(x.shiftRight(-c.intValue()));
        } else if (c.bitLength() > 31) {
            throw Arithmetic.notA("arithmetic-shift", 2, "shift count below 2^31 (of a nonzero integer)", count);
        } else if ((long) x.bitLength() + c.intValue() >= Integer.MAX_VALUE) {
            throw Arithmetic.outOfRange("arithmetic-shift");
        }
        return SBigInteger.normalize(x.shiftLeft(c.intValue()));
    }

    /** {@code (bitwise-if mask i j)}: the bits of {@code i} where mask's are 1, of {@code j} else. */
    static final class BitwiseIf extends PrimitiveNode {
        @Child private BitwiseIfNode node = SrfiNumPrimitivesFactory.BitwiseIfNodeGen.create();

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2], args[3]);
        }
    }

    @GenerateInline(false)
    abstract static class BitwiseIfNode extends Node {
        abstract Object execute(Object mask, Object i, Object j);

        @Specialization
        static long doLong(long mask, long i, long j) {
            return mask & i | ~mask & j;
        }

        @Fallback
        static Object doGeneric(Object mask, Object i, Object j) {
            return bitwiseIf(mask, i, j);
        }
    }

    @TruffleBoundary
    static Object bitwiseIf(Object mask, Object i, Object j) {
        BigInteger m = big(integer("bitwise-if", 1, mask));
        BigInteger x = big(integer("bitwise-if", 2, i));
        BigInteger y = big(integer("bitwise-if", 3, j));
        return SBigInteger.normalize(m.and(x).or(y.andNot(m)));
    }

    /** {@code (bit-set? index i)}: whether bit {@code index} of {@code i} is 1. */
    static final class BitSet extends PrimitiveNode {
        @Child private BitSetNode node = SrfiNumPrimitivesFactory.BitSetNodeGen.create();

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2]);
        }
    }

    @GenerateInline(false)
    abstract static class BitSetNode extends Node {
        abstract boolean execute(Object index, Object i);

        @Specialization(guards = "index >= 0")
        static boolean doLong(long index, long i) {
            return (i >> Math.min(index, Long.SIZE - 1) & 1) != 0;
        }

        @Fallback
        static boolean doGeneric(Object index, Object i) {
            return bitSet(index, i);
        }
    }

    @TruffleBoundary
    static boolean bitSet(Object index, Object i) {
        long k = index("bit-set?", 1, index);
        BigInteger x = big(integer("bit-set?", 2, i));
        return k > Integer.MAX_VALUE ? x.signum() < 0 : x.testBit((int) k);
    }

    /** {@code (copy-bit index i boolean)}: {@code i} with bit {@code index} 1 if boolean is true. */
    static final class CopyBit extends PrimitiveNode {
        @Child private CopyBitNode node = SrfiNumPrimitivesFactory.CopyBitNodeGen.create();

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2], args[3]);
        }
    }

    @GenerateInline(false)
    abstract static class CopyBitNode extends Node {
        abstract Object execute(Object index, Object i, Object bit);

        /** Below bit 63, the sign's: the result is a long. */
        @Specialization(guards = {"index >= 0", "index < 63"})
        static long doLong(long index, long i, boolean bit) {
            return bit ? i | 1L << index : i & ~(1L << index);
        }

        @Fallback
        static Object doGeneric(Object index, Object i, Object bit) {
            return copyBit(index, i, bit);
        }
    }

    @TruffleBoundary
    static Object copyBit(Object index, Object i, Object bit) {
        long k = index("copy-bit", 1, index);
        BigInteger x = big(integer("copy-bit", 2, i));
        if (!(bit instanceof Boolean b)) {
            throw Arithmetic.notA("copy-bit", 3, "boolean", bit);
        }
        if (k > Integer.MAX_VALUE) {
            // Past every bit that differs from the sign: i itself, or a result out of range.
            if (b == x.signum() < 0) {
                return i;
            }
            throw Arithmetic.notA("copy-bit", 1, "bit index below 2^31 (to change that bit)", index);
        }
        try {
            return SBigInteger.normalize(b ? x.setBit((int) k) : x.clearBit((int) k));
        } catch (ArithmeticException e) {
            throw Arithmetic.outOfRange("copy-bit");
        }
    }

    /**
     * {@code (bit-field i start end)}: bits {@code start} (inclusive) to {@code end} (exclusive) of
     * {@code i}, shifted down to bit 0, a non-negative integer.
     */
    static final class BitField extends PrimitiveNode {
        @Child private BitFieldNode node = SrfiNumPrimitivesFactory.BitFieldNodeGen.create();

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2], args[3]);
        }
    }

    @GenerateInline(false)
    abstract static class BitFieldNode extends Node {
        abstract Object execute(Object i, Object start, Object end);

        @Specialization(guards = {"start >= 0", "start <= end"})
        static Object doLong(long i, long start, long end) {
            long shifted = i >> Math.min(start, Long.SIZE - 1);
            long width = end - start;
            if (width < Long.SIZE - 1) {
                return shifted & (1L << width) - 1;
            } else if (shifted >= 0) {
                return shifted;
            }
            // A negative integer's field of 63 bits or more: a bignum.
            return bitField(i, start, end);
        }

        @Fallback
        static Object doGeneric(Object i, Object start, Object end) {
            return bitField(i, start, end);
        }
    }

    @TruffleBoundary
    static Object bitField(Object i, Object start, Object end) {
        BigInteger x = big(integer("bit-field", 1, i));
        long s = index("bit-field", 2, start);
        index("bit-field", 3, end);
        BigInteger width = big(end).subtract(big(start));
        if (width.signum() < 0) {
            throw Arithmetic.notA("bit-field", 3, "exact integer not less than argument 2", end);
        }
        BigInteger shifted = s > Integer.MAX_VALUE ? BigInteger.valueOf(x.signum() < 0 ? -1 : 0) : x.shiftRight((int) s);
        if (shifted.signum() >= 0 && width.compareTo(BigInteger.valueOf(shifted.bitLength())) >= 0) {
            return SBigInteger.normalize(shifted);
        } else if (width.bitLength() > 31) {
            throw Arithmetic.notA("bit-field", 3, "exact integer below argument 2 plus 2^31 (for a negative integer)", end);
        }
        try {
            return SBigInteger.normalize(shifted.and(BigInteger.ONE.shiftLeft(width.intValue()).subtract(BigInteger.ONE)));
        } catch (ArithmeticException e) {
            throw Arithmetic.outOfRange("bit-field");
        }
    }
}
