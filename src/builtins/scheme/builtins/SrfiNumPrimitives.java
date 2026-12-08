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
import scheme.runtime.SchemeError;
import scheme.runtime.value.MultipleValues;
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
        BIT_FIELD("%srfi-151-bit-field", 3, 3, Result.NEW_OBJECT),
        // SRFI 143, Fixnums: (srfi 143) exports each as <name>. Every result is a fixnum or a
        // boolean, but fxsqrt's and the carries', two values.
        FIXNUM_P("%srfi-143-fixnum?", 1, 1, Result.VALUE),
        FX_EQ("%srfi-143-fx=?", 1, -1, Result.VALUE),
        FX_LT("%srfi-143-fx<?", 1, -1, Result.VALUE),
        FX_GT("%srfi-143-fx>?", 1, -1, Result.VALUE),
        FX_LE("%srfi-143-fx<=?", 1, -1, Result.VALUE),
        FX_GE("%srfi-143-fx>=?", 1, -1, Result.VALUE),
        FX_ZERO("%srfi-143-fxzero?", 1, 1, Result.VALUE),
        FX_POSITIVE("%srfi-143-fxpositive?", 1, 1, Result.VALUE),
        FX_NEGATIVE("%srfi-143-fxnegative?", 1, 1, Result.VALUE),
        FX_ODD("%srfi-143-fxodd?", 1, 1, Result.VALUE),
        FX_EVEN("%srfi-143-fxeven?", 1, 1, Result.VALUE),
        FX_MAX("%srfi-143-fxmax", 1, -1, Result.VALUE),
        FX_MIN("%srfi-143-fxmin", 1, -1, Result.VALUE),
        FX_ADD("%srfi-143-fx+", 2, 2, Result.VALUE),
        FX_SUB("%srfi-143-fx-", 2, 2, Result.VALUE),
        FX_NEG("%srfi-143-fxneg", 1, 1, Result.VALUE),
        FX_MUL("%srfi-143-fx*", 2, 2, Result.VALUE),
        FX_QUOTIENT("%srfi-143-fxquotient", 2, 2, Result.VALUE),
        FX_REMAINDER("%srfi-143-fxremainder", 2, 2, Result.VALUE),
        FX_ABS("%srfi-143-fxabs", 1, 1, Result.VALUE),
        FX_SQUARE("%srfi-143-fxsquare", 1, 1, Result.VALUE),
        FX_SQRT("%srfi-143-fxsqrt", 1, 1, Result.NEW_OBJECT),
        FX_ADD_CARRY("%srfi-143-fx+/carry", 3, 3, Result.NEW_OBJECT),
        FX_SUB_CARRY("%srfi-143-fx-/carry", 3, 3, Result.NEW_OBJECT),
        FX_MUL_CARRY("%srfi-143-fx*/carry", 3, 3, Result.NEW_OBJECT),
        FX_NOT("%srfi-143-fxnot", 1, 1, Result.VALUE),
        FX_AND("%srfi-143-fxand", 0, -1, Result.VALUE),
        FX_IOR("%srfi-143-fxior", 0, -1, Result.VALUE),
        FX_XOR("%srfi-143-fxxor", 0, -1, Result.VALUE),
        FX_SHIFT("%srfi-143-fxarithmetic-shift", 2, 2, Result.VALUE),
        FX_SHIFT_LEFT("%srfi-143-fxarithmetic-shift-left", 2, 2, Result.VALUE),
        FX_SHIFT_RIGHT("%srfi-143-fxarithmetic-shift-right", 2, 2, Result.VALUE),
        FX_BIT_COUNT("%srfi-143-fxbit-count", 1, 1, Result.VALUE),
        FX_LENGTH("%srfi-143-fxlength", 1, 1, Result.VALUE),
        FX_IF("%srfi-143-fxif", 3, 3, Result.VALUE),
        FX_BIT_SET("%srfi-143-fxbit-set?", 2, 2, Result.VALUE),
        FX_COPY_BIT("%srfi-143-fxcopy-bit", 3, 3, Result.VALUE),
        FX_FIRST_SET_BIT("%srfi-143-fxfirst-set-bit", 1, 1, Result.VALUE),
        FX_BIT_FIELD("%srfi-143-fxbit-field", 3, 3, Result.VALUE),
        FX_BIT_FIELD_ROTATE("%srfi-143-fxbit-field-rotate", 4, 4, Result.VALUE),
        FX_BIT_FIELD_REVERSE("%srfi-143-fxbit-field-reverse", 3, 3, Result.VALUE),
        // SRFI 141, Integer division: (srfi 141) exports each as <name>, beside R7RS's floor/ and
        // truncate/ families, which it re-exports.
        CEILING_DIVIDE("%srfi-141-ceiling/", 2, 2, Result.NEW_OBJECT),
        CEILING_QUOTIENT("%srfi-141-ceiling-quotient", 2, 2, Result.NEW_OBJECT),
        CEILING_REMAINDER("%srfi-141-ceiling-remainder", 2, 2, Result.NEW_OBJECT),
        ROUND_DIVIDE("%srfi-141-round/", 2, 2, Result.NEW_OBJECT),
        ROUND_QUOTIENT("%srfi-141-round-quotient", 2, 2, Result.NEW_OBJECT),
        ROUND_REMAINDER("%srfi-141-round-remainder", 2, 2, Result.NEW_OBJECT),
        EUCLIDEAN_DIVIDE("%srfi-141-euclidean/", 2, 2, Result.NEW_OBJECT),
        EUCLIDEAN_QUOTIENT("%srfi-141-euclidean-quotient", 2, 2, Result.NEW_OBJECT),
        EUCLIDEAN_REMAINDER("%srfi-141-euclidean-remainder", 2, 2, Result.NEW_OBJECT),
        BALANCED_DIVIDE("%srfi-141-balanced/", 2, 2, Result.NEW_OBJECT),
        BALANCED_QUOTIENT("%srfi-141-balanced-quotient", 2, 2, Result.NEW_OBJECT),
        BALANCED_REMAINDER("%srfi-141-balanced-remainder", 2, 2, Result.NEW_OBJECT);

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
                case FIXNUM_P:
                    return new TypePredicate(x -> x instanceof Long);
                case FX_EQ:
                    return new FxVariadic(Fx2.EQ);
                case FX_LT:
                    return new FxVariadic(Fx2.LT);
                case FX_GT:
                    return new FxVariadic(Fx2.GT);
                case FX_LE:
                    return new FxVariadic(Fx2.LE);
                case FX_GE:
                    return new FxVariadic(Fx2.GE);
                case FX_ZERO:
                    return new FxUnary(Fx1.ZERO);
                case FX_POSITIVE:
                    return new FxUnary(Fx1.POSITIVE);
                case FX_NEGATIVE:
                    return new FxUnary(Fx1.NEGATIVE);
                case FX_ODD:
                    return new FxUnary(Fx1.ODD);
                case FX_EVEN:
                    return new FxUnary(Fx1.EVEN);
                case FX_MAX:
                    return new FxVariadic(Fx2.MAX);
                case FX_MIN:
                    return new FxVariadic(Fx2.MIN);
                case FX_ADD:
                    return new FxBinary(Fx2.ADD);
                case FX_SUB:
                    return new FxBinary(Fx2.SUB);
                case FX_NEG:
                    return new FxUnary(Fx1.NEG);
                case FX_MUL:
                    return new FxBinary(Fx2.MUL);
                case FX_QUOTIENT:
                    return new FxBinary(Fx2.QUOTIENT);
                case FX_REMAINDER:
                    return new FxBinary(Fx2.REMAINDER);
                case FX_ABS:
                    return new FxUnary(Fx1.ABS);
                case FX_SQUARE:
                    return new FxUnary(Fx1.SQUARE);
                case FX_SQRT:
                    return new FxUnary(Fx1.SQRT);
                case FX_ADD_CARRY:
                    return new FxTernary(Fx3.ADD_CARRY);
                case FX_SUB_CARRY:
                    return new FxTernary(Fx3.SUB_CARRY);
                case FX_MUL_CARRY:
                    return new FxTernary(Fx3.MUL_CARRY);
                case FX_NOT:
                    return new FxUnary(Fx1.NOT);
                case FX_AND:
                    return new FxVariadic(Fx2.AND);
                case FX_IOR:
                    return new FxVariadic(Fx2.IOR);
                case FX_XOR:
                    return new FxVariadic(Fx2.XOR);
                case FX_SHIFT:
                    return new FxBinary(Fx2.SHIFT);
                case FX_SHIFT_LEFT:
                    return new FxBinary(Fx2.SHIFT_LEFT);
                case FX_SHIFT_RIGHT:
                    return new FxBinary(Fx2.SHIFT_RIGHT);
                case FX_BIT_COUNT:
                    return new FxUnary(Fx1.BIT_COUNT);
                case FX_LENGTH:
                    return new FxUnary(Fx1.LENGTH);
                case FX_IF:
                    return new FxTernary(Fx3.IF);
                case FX_BIT_SET:
                    return new FxBinary(Fx2.BIT_SET);
                case FX_COPY_BIT:
                    return new FxCopyBit();
                case FX_FIRST_SET_BIT:
                    return new FxUnary(Fx1.FIRST_SET_BIT);
                case FX_BIT_FIELD:
                    return new FxTernary(Fx3.BIT_FIELD);
                case FX_BIT_FIELD_ROTATE:
                    return new FxRotate();
                case FX_BIT_FIELD_REVERSE:
                    return new FxTernary(Fx3.BIT_FIELD_REVERSE);
                case CEILING_DIVIDE:
                    return new Division(Rounding.CEILING, Part.BOTH);
                case CEILING_QUOTIENT:
                    return new Division(Rounding.CEILING, Part.QUOTIENT);
                case CEILING_REMAINDER:
                    return new Division(Rounding.CEILING, Part.REMAINDER);
                case ROUND_DIVIDE:
                    return new Division(Rounding.ROUND, Part.BOTH);
                case ROUND_QUOTIENT:
                    return new Division(Rounding.ROUND, Part.QUOTIENT);
                case ROUND_REMAINDER:
                    return new Division(Rounding.ROUND, Part.REMAINDER);
                case EUCLIDEAN_DIVIDE:
                    return new Division(Rounding.EUCLIDEAN, Part.BOTH);
                case EUCLIDEAN_QUOTIENT:
                    return new Division(Rounding.EUCLIDEAN, Part.QUOTIENT);
                case EUCLIDEAN_REMAINDER:
                    return new Division(Rounding.EUCLIDEAN, Part.REMAINDER);
                case BALANCED_DIVIDE:
                    return new Division(Rounding.BALANCED, Part.BOTH);
                case BALANCED_QUOTIENT:
                    return new Division(Rounding.BALANCED, Part.QUOTIENT);
                case BALANCED_REMAINDER:
                    return new Division(Rounding.BALANCED, Part.REMAINDER);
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

    // ---- SRFI 143: fixnums -----------------------------------------------------------------------

    /*
     * Fixnums are our longs (plan.md M15-32): fx-width is 64, and every exact integer from -2^63 to
     * 2^63 - 1 is a long (design.md D1), so fixnum? is a type test. SRFI 143's fixnum rule makes an
     * argument that is no fixnum, or a result past the range, "an error"; each is raised here
     * (design.md D21, "It is an error"), never wrapped and never a bignum. Each primitive has a
     * specialization on longs, whose overflow checks are Math's exact operations: the JIT compiles
     * each to the operation and a branch on its overflow flag, to the error. Anything else, an
     * argument that is no long, goes to a fallback that raises the argument's error.
     */

    /** {@code who}'s argument number {@code position} is no fixnum. */
    @TruffleBoundary
    static SchemeError notFixnum(String who, int position, Object x) {
        return SchemeError.argument(who, position, "fixnum", x);
    }

    /** The fixnum rule's error for a result past the range, of {@code who} of these arguments. */
    @TruffleBoundary
    static SchemeError overflow(String who, Object... arguments) {
        return SchemeError.of(who + ": the result is not a fixnum (from -2^63 to 2^63 - 1)", arguments);
    }

    /** {@code who}'s argument number {@code position}, a fixnum, isn't {@code what}. */
    @TruffleBoundary
    static SchemeError notA(String who, int position, String what, long x) {
        return SchemeError.argument(who, position, what, x);
    }

    /** The one-argument operations. */
    enum Fx1 {
        ZERO("fxzero?"),
        POSITIVE("fxpositive?"),
        NEGATIVE("fxnegative?"),
        ODD("fxodd?"),
        EVEN("fxeven?"),
        NEG("fxneg"),
        ABS("fxabs"),
        SQUARE("fxsquare"),
        SQRT("fxsqrt"),
        NOT("fxnot"),
        BIT_COUNT("fxbit-count"),
        LENGTH("fxlength"),
        FIRST_SET_BIT("fxfirst-set-bit");

        final String who;

        Fx1(String who) {
            this.who = who;
        }
    }

    /** {@code (fxneg i)}, {@code (fxzero? i)} and the other operations of one fixnum. */
    static final class FxUnary extends PrimitiveNode {
        @Child private FxUnaryNode node;

        FxUnary(Fx1 op) {
            this.node = SrfiNumPrimitivesFactory.FxUnaryNodeGen.create(op);
        }

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1]);
        }
    }

    @GenerateInline(false)
    abstract static class FxUnaryNode extends Node {
        final Fx1 op;

        FxUnaryNode(Fx1 op) {
            this.op = op;
        }

        abstract Object execute(Object i);

        /** Until the first overflow, which deoptimizes and replaces it: no overflow branch. */
        @Specialization(rewriteOn = ArithmeticException.class)
        Object doLong(long i) {
            return unary(op, i, true);
        }

        /** After an overflow: a branch to the error. */
        @Specialization(replaces = "doLong")
        Object doLongChecked(long i) {
            return unary(op, i, false);
        }

        @Fallback
        Object doOther(Object i) {
            throw notFixnum(op.who, 1, i);
        }
    }

    /**
     * Of a fixnum: an overflow throws Math's ArithmeticException if {@code exact}, which compiled
     * code deoptimizes on and the specialization's {@code rewriteOn} replaces; else the fixnum
     * rule's error, after a branch the JIT compiles as unlikely.
     */
    static Object unary(Fx1 op, long i, boolean exact) {
        switch (op) {
            case ZERO:
                return i == 0;
            case POSITIVE:
                return i > 0;
            case NEGATIVE:
                return i < 0;
            case ODD:
                return (i & 1) != 0;
            case EVEN:
                return (i & 1) == 0;
            case NEG:
                if (exact) {
                    return Math.negateExact(i);
                } else if (unlikely(i == Long.MIN_VALUE)) {
                    throw overflow(op.who, i);
                }
                return -i;
            case ABS:
                if (exact) {
                    return Math.absExact(i);
                } else if (unlikely(i == Long.MIN_VALUE)) {
                    throw overflow(op.who, i);
                }
                return Math.abs(i);
            case SQUARE:
                return exact ? Math.multiplyExact(i, i) : multiply(op.who, i, i);
            case SQRT:
                if (i < 0) {
                    throw notA(op.who, 1, "non-negative fixnum", i);
                }
                long s = sqrt(i);
                return new MultipleValues(new Object[]{s, i - s * s});
            case NOT:
                return ~i;
            case BIT_COUNT:
                // SRFI 151's bit-count: of a negative integer, its 0 bits.
                return (long) Long.bitCount(i ^ i >> 63);
            case LENGTH:
                return (long) (Long.SIZE - Long.numberOfLeadingZeros(i ^ i >> 63));
            case FIRST_SET_BIT:
                return i == 0 ? -1L : (long) Long.numberOfTrailingZeros(i);
            default:
                throw CompilerDirectives.shouldNotReachHere(op.who);
        }
    }

    private static boolean unlikely(boolean condition) {
        return CompilerDirectives.injectBranchProbability(CompilerDirectives.SLOWPATH_PROBABILITY, condition);
    }

    /** {@code a + b}, if it is a fixnum: else the fixnum rule's error. */
    static long add(String who, long a, long b) {
        long r = a + b;
        // Overflow iff both operands have the sign the result lacks.
        if (unlikely(((a ^ r) & (b ^ r)) < 0)) {
            throw overflow(who, a, b);
        }
        return r;
    }

    /** {@code a - b}, if it is a fixnum. */
    static long subtract(String who, long a, long b) {
        long r = a - b;
        // Overflow iff the operands' signs differ and the result's isn't a's.
        if (unlikely(((a ^ b) & (a ^ r)) < 0)) {
            throw overflow(who, a, b);
        }
        return r;
    }

    /** {@code a * b}, if it is a fixnum. */
    static long multiply(String who, long a, long b) {
        long r = a * b;
        // The 128-bit product fits in a long iff its high half is the sign extension of r.
        if (unlikely(Math.multiplyHigh(a, b) != r >> 63)) {
            throw overflow(who, a, b);
        }
        return r;
    }

    /** The integer square root of {@code i}, non-negative: the largest s with s^2 <= i. */
    static long sqrt(long i) {
        long s = (long) Math.sqrt(i);
        // The double's rounding can put s one off either way; s^2 > i is compared as s > i / s,
        // which can't overflow.
        while (s > 0 && s > i / s) {
            s--;
        }
        while (s + 1 <= i / (s + 1)) {
            s++;
        }
        return s;
    }

    /** The two-argument operations, and the variadic ones, a pair of arguments at a time. */
    enum Fx2 {
        ADD("fx+"),
        SUB("fx-"),
        MUL("fx*"),
        QUOTIENT("fxquotient"),
        REMAINDER("fxremainder"),
        SHIFT("fxarithmetic-shift"),
        SHIFT_LEFT("fxarithmetic-shift-left"),
        SHIFT_RIGHT("fxarithmetic-shift-right"),
        BIT_SET("fxbit-set?"),
        AND("fxand"),
        IOR("fxior"),
        XOR("fxxor"),
        MAX("fxmax"),
        MIN("fxmin"),
        EQ("fx=?"),
        LT("fx<?"),
        GT("fx>?"),
        LE("fx<=?"),
        GE("fx>=?");

        final String who;

        Fx2(String who) {
            this.who = who;
        }

        /** Whether it compares each argument with the next, a predicate. */
        boolean compares() {
            return ordinal() >= EQ.ordinal();
        }

        /** The value of no arguments, of the operations that take none. */
        long identity() {
            return this == AND ? -1L : 0L;
        }
    }

    /** {@code (fx+ i j)} and the other operations of two fixnums. */
    static final class FxBinary extends PrimitiveNode {
        @Child private FxBinaryNode node;

        FxBinary(Fx2 op) {
            this.node = SrfiNumPrimitivesFactory.FxBinaryNodeGen.create(op);
        }

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2], 2);
        }
    }

    /**
     * {@code (fx=? i ...)} and the other comparisons, of each argument and the next, every argument
     * checked; {@code (fxand i ...)}, {@code (fxmax i j ...)} and the rest, a left fold.
     */
    static final class FxVariadic extends PrimitiveNode {
        private final Fx2 op;
        @Child private FxBinaryNode node;

        FxVariadic(Fx2 op) {
            this.op = op;
            this.node = SrfiNumPrimitivesFactory.FxBinaryNodeGen.create(op);
        }

        @Override
        public Object invoke(Object[] args) {
            if (args.length == 1) {
                return op.identity();
            }
            Object first = args[1];
            if (!(first instanceof Long)) {
                throw notFixnum(op.who, 1, first);
            }
            if (op.compares()) {
                boolean all = true;
                for (int i = 2; i < args.length; i++) {
                    all &= (Boolean) node.execute(args[i - 1], args[i], i);
                }
                return all;
            }
            Object acc = first;
            for (int i = 2; i < args.length; i++) {
                acc = node.execute(acc, args[i], i);
            }
            return acc;
        }
    }

    /** Of {@code a} and {@code b}, argument number {@code position}, {@code a} the one before. */
    @GenerateInline(false)
    abstract static class FxBinaryNode extends Node {
        final Fx2 op;

        FxBinaryNode(Fx2 op) {
            this.op = op;
        }

        abstract Object execute(Object a, Object b, int position);

        /** Until the first overflow, which deoptimizes and replaces it: no overflow branch. */
        @Specialization(rewriteOn = ArithmeticException.class)
        Object doLong(long a, long b, @SuppressWarnings("unused") int position) {
            return binary(op, a, b, true);
        }

        /** After an overflow: a branch to the error. */
        @Specialization(replaces = "doLong")
        Object doLongChecked(long a, long b, @SuppressWarnings("unused") int position) {
            return binary(op, a, b, false);
        }

        @Fallback
        Object doOther(Object a, Object b, int position) {
            throw a instanceof Long ? notFixnum(op.who, position, b) : notFixnum(op.who, position - 1, a);
        }
    }

    /** Of two fixnums: an overflow as {@link #unary}'s. */
    static Object binary(Fx2 op, long a, long b, boolean exact) {
        switch (op) {
            case ADD:
                return exact ? Math.addExact(a, b) : add(op.who, a, b);
            case SUB:
                return exact ? Math.subtractExact(a, b) : subtract(op.who, a, b);
            case MUL:
                return exact ? Math.multiplyExact(a, b) : multiply(op.who, a, b);
            case QUOTIENT:
                if (b == 0) {
                    throw notA(op.who, 2, "nonzero fixnum (a division by zero)", b);
                } else if (exact) {
                    return Math.divideExact(a, b);
                } else if (unlikely(a == Long.MIN_VALUE && b == -1)) {
                    throw overflow(op.who, a, b);
                }
                return a / b;
            case REMAINDER:
                if (b == 0) {
                    throw notA(op.who, 2, "nonzero fixnum (a division by zero)", b);
                }
                return a % b;
            case SHIFT:
                if (b < -(Long.SIZE - 1) || b > Long.SIZE - 1) {
                    throw notA(op.who, 2, "shift count from -63 to 63", b);
                }
                return b >= 0 ? shiftLeft(op.who, a, b) : a >> -b;
            case SHIFT_LEFT:
                if (b < 0 || b > Long.SIZE - 1) {
                    throw notA(op.who, 2, "shift count from 0 to 63", b);
                }
                return shiftLeft(op.who, a, b);
            case SHIFT_RIGHT:
                if (b < 0 || b > Long.SIZE - 1) {
                    throw notA(op.who, 2, "shift count from 0 to 63", b);
                }
                return a >> b;
            case BIT_SET:
                // (fxbit-set? index i): SRFI 143 makes an index of fx-width or more an error.
                if (a < 0 || a > Long.SIZE - 1) {
                    throw notA(op.who, 1, "an index from 0 to 63", a);
                }
                return (b >> a & 1) != 0;
            case AND:
                return a & b;
            case IOR:
                return a | b;
            case XOR:
                return a ^ b;
            case MAX:
                return Math.max(a, b);
            case MIN:
                return Math.min(a, b);
            case EQ:
                return a == b;
            case LT:
                return a < b;
            case GT:
                return a > b;
            case LE:
                return a <= b;
            case GE:
                return a >= b;
            default:
                throw CompilerDirectives.shouldNotReachHere(op.who);
        }
    }

    /** {@code a * 2^b}, b from 0 to 63, if it is a fixnum. */
    static long shiftLeft(String who, long a, long b) {
        long r = a << b;
        if (r >> b != a) {
            throw overflow(who, a, b);
        }
        return r;
    }

    /** The three-argument operations of fixnums. */
    enum Fx3 {
        IF("fxif"),
        BIT_FIELD("fxbit-field"),
        BIT_FIELD_REVERSE("fxbit-field-reverse"),
        ADD_CARRY("fx+/carry"),
        SUB_CARRY("fx-/carry"),
        MUL_CARRY("fx*/carry");

        final String who;

        Fx3(String who) {
            this.who = who;
        }
    }

    /** {@code (fxif mask i j)}, {@code (fxbit-field i start end)} and the others of three fixnums. */
    static final class FxTernary extends PrimitiveNode {
        @Child private FxTernaryNode node;

        FxTernary(Fx3 op) {
            this.node = SrfiNumPrimitivesFactory.FxTernaryNodeGen.create(op);
        }

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2], args[3]);
        }
    }

    @GenerateInline(false)
    abstract static class FxTernaryNode extends Node {
        final Fx3 op;

        FxTernaryNode(Fx3 op) {
            this.op = op;
        }

        abstract Object execute(Object i, Object j, Object k);

        @Specialization
        Object doLong(long i, long j, long k) {
            switch (op) {
                case IF:
                    return i & j | ~i & k;
                case BIT_FIELD:
                    checkField(op.who, 2, j, k);
                    return bitField(op.who, i, j, k);
                case BIT_FIELD_REVERSE:
                    checkField(op.who, 2, j, k);
                    return reverse(op.who, i, j, k);
                case ADD_CARRY: {
                    // i + j + k = r + q * 2^64, r from -2^63 to 2^63 - 1 (SRFI 141's balanced/ by
                    // 2^fx-width): r is the sum wrapped to a long, q the overflows' count, each
                    // overflow's sign the sign of the operand before it.
                    long t = i + j;
                    long q = ((i ^ t) & (j ^ t)) < 0 ? (i < 0 ? -1 : 1) : 0;
                    long r = t + k;
                    q += ((t ^ r) & (k ^ r)) < 0 ? (t < 0 ? -1 : 1) : 0;
                    return new MultipleValues(new Object[]{r, q});
                }
                case SUB_CARRY: {
                    long t = i - j;
                    long q = ((i ^ j) & (i ^ t)) < 0 ? (i < 0 ? -1 : 1) : 0;
                    long r = t - k;
                    q += ((t ^ k) & (t ^ r)) < 0 ? (t < 0 ? -1 : 1) : 0;
                    return new MultipleValues(new Object[]{r, q});
                }
                case MUL_CARRY: {
                    // i * j + k in 128 bits, hi * 2^64 + lo with lo unsigned: r is lo as a long, and
                    // q is hi, plus one if r is negative.
                    long lo = i * j;
                    long r = lo + k;
                    long hi = Math.multiplyHigh(i, j) + (k >> 63) + (Long.compareUnsigned(r, lo) < 0 ? 1 : 0);
                    return new MultipleValues(new Object[]{r, r < 0 ? hi + 1 : hi});
                }
                default:
                    throw CompilerDirectives.shouldNotReachHere(op.who);
            }
        }

        @Fallback
        Object doOther(Object i, Object j, Object k) {
            throw !(i instanceof Long) ? notFixnum(op.who, 1, i) : !(j instanceof Long) ? notFixnum(op.who, 2, j) : notFixnum(op.who, 3, k);
        }
    }

    /** A field's start, argument number {@code position}, and its end, the next: 0 <= start <= end. */
    static void checkField(String who, int position, long start, long end) {
        if (start < 0) {
            throw notA(who, position, "non-negative fixnum", start);
        } else if (end < start) {
            throw notA(who, position + 1, position == 2 ? "fixnum not less than argument 2" : "fixnum not less than argument 3", end);
        }
    }

    /** SRFI 151's bit-field of a fixnum, if it is one: of a negative fixnum, at most 63 bits. */
    static long bitField(String who, long i, long start, long end) {
        long shifted = i >> Math.min(start, Long.SIZE - 1);
        long width = end - start;
        if (width < Long.SIZE - 1) {
            return shifted & (1L << width) - 1;
        } else if (shifted >= 0 || width == Long.SIZE - 1) {
            return shifted & Long.MAX_VALUE;
        }
        throw overflow(who, i, start, end);
    }

    /** SRFI 151's bit-field-reverse of a fixnum, if it is one. */
    static long reverse(String who, long i, long start, long end) {
        long width = end - start;
        if (width == 0) {
            return i;
        } else if (end <= Long.SIZE - 1) {
            // Below the sign bit: reversed in a long.
            long mask = (1L << width) - 1;
            long field = i >>> start & mask;
            return i & ~(mask << start) | (Long.reverse(field) >>> Long.SIZE - width) << start;
        }
        return permute(who, i, 0, 0, start, end, true);
    }

    /** SRFI 151's bit-field-rotate of a fixnum, if it is one. */
    static long rotate(String who, long i, long count, long start, long end) {
        long width = end - start;
        if (width == 0) {
            return i;
        }
        long c = Math.floorMod(count, width);
        if (end <= Long.SIZE - 1) {
            long mask = (1L << width) - 1;
            long field = i >>> start & mask;
            long rotated = (field << c | field >>> width - c) & mask;
            return i & ~(mask << start) | rotated << start;
        }
        return permute(who, i, count, c, start, end, false);
    }

    /**
     * Bit-field-rotate by {@code c}, {@code count} modulo the width, or bit-field-reverse, of a field
     * that reaches past bit 63 (end > 63), if the result is a fixnum. Every bit from 63 up is the
     * sign's, so the field becomes the sign's bits, but for the bits below 63 that differ from the
     * sign, each moved to its place, which must be below 63 too.
     */
    @TruffleBoundary
    static long permute(String who, long i, long count, long c, long start, long end, boolean reverse) {
        if (start >= Long.SIZE - 1) {
            return i;
        }
        long sign = i >> 63;
        long width = end - start;
        long below = Long.MAX_VALUE >>> start << start;
        long r = i & ~below | sign & below;
        for (long q = start; q < Long.SIZE - 1; q++) {
            if (((i ^ sign) >> q & 1) != 0) {
                long offset = q - start;
                long target = reverse ? end - 1 - offset : start + (offset < width - c ? offset + c : offset - (width - c));
                if (target >= Long.SIZE - 1) {
                    throw reverse ? overflow(who, i, start, end) : overflow(who, i, count, start, end);
                }
                r ^= 1L << target;
            }
        }
        return r;
    }

    /** {@code (fxcopy-bit index i boolean)}: SRFI 143 makes an index of fx-width or more an error. */
    static final class FxCopyBit extends PrimitiveNode {
        @Child private FxCopyBitNode node = SrfiNumPrimitivesFactory.FxCopyBitNodeGen.create();

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2], args[3]);
        }
    }

    @GenerateInline(false)
    abstract static class FxCopyBitNode extends Node {
        abstract Object execute(Object index, Object i, Object bit);

        @Specialization
        static long doLong(long index, long i, boolean bit) {
            if (index < 0 || index > Long.SIZE - 1) {
                throw notA("fxcopy-bit", 1, "an index from 0 to 63", index);
            } else if (index == Long.SIZE - 1) {
                // The sign bit: the result is i if the bit is already its sign, else no fixnum.
                if (bit == i < 0) {
                    return i;
                }
                throw overflow("fxcopy-bit", index, i, bit);
            }
            return bit ? i | 1L << index : i & ~(1L << index);
        }

        @Fallback
        static Object doOther(Object index, Object i, Object bit) {
            if (!(index instanceof Long)) {
                throw notFixnum("fxcopy-bit", 1, index);
            } else if (!(i instanceof Long)) {
                throw notFixnum("fxcopy-bit", 2, i);
            }
            throw Arithmetic.notA("fxcopy-bit", 3, "boolean", bit);
        }
    }

    /** {@code (fxbit-field-rotate i count start end)}. */
    static final class FxRotate extends PrimitiveNode {
        @Child private FxRotateNode node = SrfiNumPrimitivesFactory.FxRotateNodeGen.create();

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2], args[3], args[4]);
        }
    }

    @GenerateInline(false)
    abstract static class FxRotateNode extends Node {
        abstract Object execute(Object i, Object count, Object start, Object end);

        @Specialization
        static long doLong(long i, long count, long start, long end) {
            checkField("fxbit-field-rotate", 3, start, end);
            return rotate("fxbit-field-rotate", i, count, start, end);
        }

        @Fallback
        static Object doOther(Object i, Object count, Object start, Object end) {
            throw !(i instanceof Long) ? notFixnum("fxbit-field-rotate", 1, i)
                            : !(count instanceof Long) ? notFixnum("fxbit-field-rotate", 2, count)
                                            : !(start instanceof Long) ? notFixnum("fxbit-field-rotate", 3, start) : notFixnum("fxbit-field-rotate", 4, end);
        }
    }

    // ---- SRFI 141: integer division --------------------------------------------------------------

    /*
     * The ceiling, round, Euclidean and balanced division operators (plan.md M15-32), of integers,
     * exact or inexact, and a nonzero denominator; (srfi 141) re-exports R7RS's floor and truncate
     * families. Each has a specialization on longs, from Java's truncating division and a step away
     * from zero where the operator rounds the other way, while neither operand is -2^63 (so nothing
     * overflows); and a fallback behind a boundary: exact integers in BigInteger, with the same
     * steps, and an inexact operand in doubles, as R7RS's floor/ (Arithmetic.divide) and chibi's
     * (scheme division) do, q = ceiling(n/d) and r = n - dq, an inexact result.
     */

    /** The division operators, each named after its quotient's rounding. */
    enum Rounding {
        CEILING("ceiling"),
        ROUND("round"),
        EUCLIDEAN("euclidean"),
        BALANCED("balanced");

        final String name;

        Rounding(String name) {
            this.name = name;
        }
    }

    /** Which of a family: {@code <op>/}, both values, {@code <op>-quotient} or {@code <op>-remainder}. */
    enum Part {
        BOTH("/"),
        QUOTIENT("-quotient"),
        REMAINDER("-remainder");

        final String suffix;

        Part(String suffix) {
            this.suffix = suffix;
        }
    }

    /** {@code (ceiling/ n d)}, {@code (ceiling-quotient n d)}, ..., of each operator. */
    static final class Division extends PrimitiveNode {
        @Child private DivisionNode node;

        Division(Rounding rounding, Part part) {
            this.node = SrfiNumPrimitivesFactory.DivisionNodeGen.create(rounding, part, rounding.name + part.suffix);
        }

        @Override
        public Object invoke(Object[] args) {
            return node.execute(args[1], args[2]);
        }
    }

    @GenerateInline(false)
    abstract static class DivisionNode extends Node {
        final Rounding rounding;
        final Part part;
        final String who;

        DivisionNode(Rounding rounding, Part part, String who) {
            this.rounding = rounding;
            this.part = part;
            this.who = who;
        }

        abstract Object execute(Object n, Object d);

        /** Neither -2^63 nor a zero divisor: no quotient or remainder below overflows. */
        static boolean small(long n, long d) {
            return d != 0 && n != Long.MIN_VALUE && d != Long.MIN_VALUE;
        }

        @Specialization(guards = "small(n, d)")
        Object doLong(long n, long d) {
            long q = n / d;
            long r = n % d;
            // A step from the truncated quotient, when r isn't 0: then |d| >= 2, so |q| <= |n| / 2
            // and q + 1 and q - 1 fit, and |r| < |d|.
            if (r != 0) {
                boolean away;
                switch (rounding) {
                    case CEILING:
                        away = (r ^ d) >= 0;
                        break;
                    case ROUND: {
                        long ar = Math.abs(r);
                        long rest = Math.abs(d) - ar;
                        away = ar > rest || ar == rest && (q & 1) != 0;
                        break;
                    }
                    case EUCLIDEAN:
                        away = r < 0;
                        break;
                    case BALANCED: {
                        // Euclidean, then a step if r >= |d|/2: from the truncated remainder, if r
                        // is positive and at least |d|/2, or negative and less than -|d|/2.
                        long ar = Math.abs(r);
                        long rest = Math.abs(d) - ar;
                        away = r > 0 ? ar >= rest : ar > rest;
                        break;
                    }
                    default:
                        throw CompilerDirectives.shouldNotReachHere(who);
                }
                if (away) {
                    // A step away from zero, in the direction of the exact quotient's sign.
                    if ((r ^ d) >= 0) {
                        q++;
                        r -= d;
                    } else {
                        q--;
                        r += d;
                    }
                }
            }
            return part == Part.BOTH ? new MultipleValues(new Object[]{q, r}) : part == Part.QUOTIENT ? q : r;
        }

        @Fallback
        Object doGeneric(Object n, Object d) {
            Object[] qr = divide(who, rounding, n, d);
            return part == Part.BOTH ? new MultipleValues(qr) : part == Part.QUOTIENT ? qr[0] : qr[1];
        }
    }

    /** The quotient and remainder of {@code n} by {@code d}, integers, by the operator's rounding. */
    @TruffleBoundary
    static Object[] divide(String who, Rounding rounding, Object n, Object d) {
        Arithmetic.checkInteger(who, 1, n);
        Arithmetic.checkInteger(who, 2, d);
        if (n instanceof Double || d instanceof Double) {
            double x = Arithmetic.flo(n);
            double y = Arithmetic.flo(d);
            if (y == 0) {
                throw Arithmetic.notA(who, 2, "nonzero integer (a division by zero)", d);
            }
            double q;
            switch (rounding) {
                case CEILING:
                    q = Math.ceil(x / y);
                    break;
                case ROUND:
                    q = Math.rint(x / y);
                    break;
                case EUCLIDEAN:
                    q = y > 0 ? Math.floor(x / y) : Math.ceil(x / y);
                    break;
                case BALANCED:
                    // The sample's (William D Clinger's): Euclidean division, then a step if the
                    // remainder is |d/2| or more.
                    q = y > 0 ? Math.floor(x / y) : Math.ceil(x / y);
                    if (x - y * q >= Math.abs(y / 2)) {
                        q = y > 0 ? q + 1 : q - 1;
                    }
                    break;
                default:
                    throw CompilerDirectives.shouldNotReachHere(who);
            }
            return new Object[]{q, x - y * q};
        }
        BigInteger x = big(n);
        BigInteger y = big(d);
        if (y.signum() == 0) {
            throw Arithmetic.notA(who, 2, "nonzero integer (a division by zero)", d);
        }
        BigInteger[] qr = ArithmeticDivision.divideAndRemainder(x, y);
        BigInteger q = qr[0];
        BigInteger r = qr[1];
        if (r.signum() != 0) {
            int sign = r.signum() * y.signum();
            int half = r.abs().shiftLeft(1).compareTo(y.abs());
            boolean away = switch (rounding) {
                case CEILING -> sign > 0;
                case ROUND -> half > 0 || half == 0 && q.testBit(0);
                case EUCLIDEAN -> r.signum() < 0;
                case BALANCED -> r.signum() > 0 ? half >= 0 : half > 0;
            };
            if (away) {
                q = sign > 0 ? q.add(BigInteger.ONE) : q.subtract(BigInteger.ONE);
                r = sign > 0 ? r.subtract(y) : r.add(y);
            }
        }
        return new Object[]{SBigInteger.normalize(q), SBigInteger.normalize(r)};
    }
}
