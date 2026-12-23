package scheme.builtins;

import java.math.BigInteger;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

/**
 * Integer square roots ({@code exact-integer-sqrt}, and {@code sqrt} of an exact square) where the
 * JDK's is slow (plan.md M17-10, design.md D1 "Integer square roots"): Zimmermann's Karatsuba
 * square root ("Karatsuba Square Root", INRIA RR-3805, 1999), the algorithm of
 * {@link BigInteger#sqrtAndRemainder} too, but in place on 64-bit digits, least significant first,
 * with {@link ArithmeticDivision}'s division, where the JDK's makes new numbers of 32-bit digits at
 * every step.
 */
final class ArithmeticSqrt {

    private ArithmeticSqrt() {
    }

    /**
     * The sizes, in 32-bit digits (the JDK's), that this square root takes. Below, the JDK's is one
     * {@link Math#sqrt}. Above, the JDK's, whose multiplication and division are subquadratic there,
     * is faster: ours takes 0.93 times its time at 2,048 digits on the JVM and 0.87 natively, and
     * 1.34 and 1.21 at 3,000 (design.md D1, "Integer square roots").
     */
    static final int MIN_INTS = 3;
    static final int MAX_INTS = 2048;

    /** {@code {floor(sqrt(x)), x - floor(sqrt(x))^2}}, as {@link BigInteger#sqrtAndRemainder}. */
    @TruffleBoundary
    static BigInteger[] sqrtAndRemainder(BigInteger x) {
        int ints = (x.bitLength() + 31) >>> 5;
        return ints >= MIN_INTS && ints <= MAX_INTS ? karatsuba(x) : x.sqrtAndRemainder();
    }

    /** {@link #sqrtAndRemainder} on 64-bit digits, for x > 0. */
    static BigInteger[] karatsuba(BigInteger x) {
        // x 4^e has 2n digits, the top one at least 2^62; its root is floor(sqrt(x)) 2^e + s0.
        int bits = x.bitLength();
        int n = (bits + 127) >>> 7;
        int e = (128 * n - bits) >>> 1;
        long[] a = ArithmeticDivision.digits(x.shiftLeft(2 * e), 0);
        long[] s = new long[n];
        long carry = sqrtRem(a, 0, n, s, 0, new long[n]);
        if (e == 0) {
            return new BigInteger[]{ArithmeticDivision.bigInteger(s, n, 1), remainder(a, n, carry)};
        }
        // x 4^e - (s - s0)^2 = r + 2 s s0 - s0^2, a multiple of 4^e.
        long s0 = s[0] & ((1L << e) - 1);
        carry += multiplyAdd(a, 0, s, 0, n, 2 * s0);
        long low = s0 * s0;
        long borrow = Math.unsignedMultiplyHigh(s0, s0) + (Long.compareUnsigned(a[0], low) < 0 ? 1 : 0);
        a[0] -= low;
        carry -= subtract(a, 1, n, borrow);
        return new BigInteger[]{ArithmeticDivision.bigInteger(s, n, 1).shiftRight(e), remainder(a, n, carry).shiftRight(2 * e)};
    }

    /** The integer with the digits a[0 .. n-1] and above them {@code carry}. */
    private static BigInteger remainder(long[] a, int n, long carry) {
        a[n] = carry;
        return ArithmeticDivision.bigInteger(a, n + 1, 1);
    }

    /**
     * The square root of the 2n digits at a[i], the top one at least 2^62: its n digits go to s[k],
     * and the remainder's lower n to a[i]; the result is the remainder's top digit, 0 or 1. The
     * digits a[i+n .. i+2n-1] are left undefined. {@code t} has n digits of scratch space.
     */
    private static long sqrtRem(long[] a, int i, int n, long[] s, int k, long[] t) {
        if (n == 1) {
            return sqrtRem2(a, i, s, k);
        }
        // a = (a3 B^l + a2) B^2l + a1 B^l + a0, a3 of n - l digits: (s', r') = sqrtRem(a3 B^l + a2).
        int l = n >>> 1;
        int h = n - l;
        long high = sqrtRem(a, i + 2 * l, h, s, k + l, t);
        // (q, u) = divRem(r' B^l + a1, 2s'), by dividing by s', which has h digits and its top bit
        // set; r' is at most 2s', so subtracting s' at most twice leaves less than s'.
        long top = 0;
        while (high != 0 || compare(a, i + 2 * l, s, k + l, h) >= 0) {
            high -= subtract(a, i + 2 * l, s, k + l, h);
            top++;
        }
        System.arraycopy(s, k + l, t, 0, h);
        ArithmeticDivision.divide(a, i + l, l, t, h, s, k);
        long c = 0;
        if ((s[k] & 1) != 0) {
            c = add(a, i + l, s, k + l, h);
        }
        halve(s, k, l, top);
        long q = top >>> 1;
        // r = u B^l + a0 - q^2; q is B^l at most, and then its digits in s are 0.
        c -= subtractSquare(a, i, s, k, l, n);
        if (q != 0) {
            c -= n == 2 * l ? q : subtract(a, i + 2 * l, n - 2 * l, q);
            q = add(s, k + l, h, q);
        }
        if (c < 0) {
            // r += 2s - 1, s -= 1.
            c += multiplyAdd(a, i, s, k, n, 2) + 2 * q;
            c -= subtract(a, i, n, 1);
            subtract(s, k, n, 1);
        }
        return c;
    }

    /**
     * {@link #sqrtRem} of two digits: the same step on 32-bit halves, from the root of the upper
     * digit, which {@link Math#sqrt} gives or misses by one.
     */
    private static long sqrtRem2(long[] a, int i, long[] s, int k) {
        long hi = a[i + 1];
        long lo = a[i];
        long s1 = (long) Math.sqrt(hi >= 0 ? hi : hi + 0x1p64);
        while (s1 > 0xffffffffL || Long.compareUnsigned(s1 * s1, hi) > 0) {
            s1--;
        }
        while (s1 < 0xffffffffL && Long.compareUnsigned((s1 + 1) * (s1 + 1), hi) <= 0) {
            s1++;
        }
        long r1 = hi - s1 * s1;
        // (r' 2^32 + a1) / 2s': r' has up to 33 bits, so both are halved, and a1's last bit put back.
        long half = (r1 << 31) | (lo >>> 33);
        long q = Long.divideUnsigned(half, s1);
        long u = ((half - q * s1) << 1) | ((lo >>> 32) & 1);
        // r = u 2^32 + a0 - q^2, of up to 65 bits and a sign; q is 2^32 at most.
        long c = u >>> 32;
        long r = (u << 32) | (lo & 0xffffffffL);
        long square = q * q;
        c -= (q >>> 32) + (Long.compareUnsigned(r, square) < 0 ? 1 : 0);
        r -= square;
        long root = (s1 << 32) + q;
        if (c < 0) {
            root--;
            long twice = (root << 1) | 1;
            r += twice;
            c += (root >>> 63) + (Long.compareUnsigned(r, twice) < 0 ? 1 : 0);
        }
        s[k] = root;
        a[i] = r;
        return c;
    }

    /** Compares the n digits at a[i] and at b[j]. */
    private static int compare(long[] a, int i, long[] b, int j, int n) {
        for (int m = n - 1; m >= 0; m--) {
            if (a[i + m] != b[j + m]) {
                return Long.compareUnsigned(a[i + m], b[j + m]);
            }
        }
        return 0;
    }

    /** The n digits at a[i] += those at b[j]; the carry. */
    private static long add(long[] a, int i, long[] b, int j, int n) {
        long carry = 0;
        for (int m = 0; m < n; m++) {
            long x = a[i + m];
            long sum = x + b[j + m] + carry;
            carry = Long.compareUnsigned(sum, x) < 0 || (carry != 0 && sum == x) ? 1 : 0;
            a[i + m] = sum;
        }
        return carry;
    }

    /** The n digits at a[i] -= those at b[j]; the borrow. */
    private static long subtract(long[] a, int i, long[] b, int j, int n) {
        long borrow = 0;
        for (int m = 0; m < n; m++) {
            long x = a[i + m];
            long y = b[j + m];
            long difference = x - y - borrow;
            borrow = Long.compareUnsigned(x, y) < 0 || (borrow != 0 && x == y) ? 1 : 0;
            a[i + m] = difference;
        }
        return borrow;
    }

    /** The n digits at a[i] += d; the carry. */
    private static long add(long[] a, int i, int n, long d) {
        long carry = d;
        for (int m = i; carry != 0 && m < i + n; m++) {
            a[m] += carry;
            carry = Long.compareUnsigned(a[m], carry) < 0 ? 1 : 0;
        }
        return carry;
    }

    /** The n digits at a[i] -= d; the borrow. */
    private static long subtract(long[] a, int i, int n, long d) {
        long borrow = d;
        for (int m = i; borrow != 0 && m < i + n; m++) {
            long x = a[m];
            a[m] = x - borrow;
            borrow = Long.compareUnsigned(x, borrow) < 0 ? 1 : 0;
        }
        return borrow;
    }

    /** The n digits at a[i] += d times those at b[j]; the digit carried out. */
    private static long multiplyAdd(long[] a, int i, long[] b, int j, int n, long d) {
        long carry = 0;
        for (int m = 0; m < n; m++) {
            long y = b[j + m];
            long lo = d * y + carry;
            long hi = Math.unsignedMultiplyHigh(d, y) + (Long.compareUnsigned(lo, carry) < 0 ? 1 : 0);
            long sum = a[i + m] + lo;
            carry = hi + (Long.compareUnsigned(sum, lo) < 0 ? 1 : 0);
            a[i + m] = sum;
        }
        return carry;
    }

    /** The n digits at s[k], and above them {@code top}, shifted right by one. */
    private static void halve(long[] s, int k, int n, long top) {
        long above = top;
        for (int m = k + n - 1; m >= k; m--) {
            long x = s[m];
            s[m] = (x >>> 1) | (above << 63);
            above = x;
        }
    }

    /** The n digits at a[i] -= the square of the l at s[k], 2l <= n; the borrow. */
    private static long subtractSquare(long[] a, int i, long[] s, int k, int l, int n) {
        // The products of two different digits, then their double and the squares.
        long[] p = new long[2 * l];
        for (int m = 0; m < l - 1; m++) {
            p[m + l] = multiplyAdd(p, 2 * m + 1, s, k + m + 1, l - 1 - m, s[k + m]);
        }
        return subtractSquares(a, i, s, k, l, p, n);
    }

    /** a[i ..] -= 2p + the squares of the l digits at s[k], two digits of a for each; the borrow. */
    private static long subtractSquares(long[] a, int i, long[] s, int k, int l, long[] p, int n) {
        long carry = 0;
        long borrow = 0;
        long below = 0;
        for (int m = 0; m < l; m++) {
            long d = s[k + m];
            long p0 = p[2 * m];
            long p1 = p[2 * m + 1];
            long lo = (p0 << 1) | (below >>> 63);
            long hi = (p1 << 1) | (p0 >>> 63);
            below = p1;
            long square = d * d;
            long lo1 = lo + square;
            long c1 = Long.compareUnsigned(lo1, square) < 0 ? 1 : 0;
            long lo2 = lo1 + carry;
            c1 += Long.compareUnsigned(lo2, carry) < 0 ? 1 : 0;
            long square1 = Math.unsignedMultiplyHigh(d, d);
            long hi1 = hi + square1;
            long c2 = Long.compareUnsigned(hi1, square1) < 0 ? 1 : 0;
            long hi2 = hi1 + c1;
            c2 += Long.compareUnsigned(hi2, c1) < 0 ? 1 : 0;
            carry = c2;
            long x = a[i + 2 * m];
            long y = x - lo2 - borrow;
            borrow = Long.compareUnsigned(x, lo2) < 0 || (borrow != 0 && x == lo2) ? 1 : 0;
            a[i + 2 * m] = y;
            x = a[i + 2 * m + 1];
            y = x - hi2 - borrow;
            borrow = Long.compareUnsigned(x, hi2) < 0 || (borrow != 0 && x == hi2) ? 1 : 0;
            a[i + 2 * m + 1] = y;
        }
        return subtract(a, i + 2 * l, n - 2 * l, borrow);
    }
}
