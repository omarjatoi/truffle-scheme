package scheme.builtins;

import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Supplier;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.runtime.PrimitiveNode;
import scheme.runtime.PrimitiveSpec;
import scheme.runtime.PrimitiveSpec.Result;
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
        MRG32K3A_RANDOM_REAL("%srfi-27-mrg32k3a-random-real", 1, 1, Result.VALUE);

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
}
