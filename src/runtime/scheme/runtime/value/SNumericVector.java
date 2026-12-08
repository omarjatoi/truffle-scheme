package scheme.runtime.value;

import java.math.BigInteger;
import java.util.Arrays;

import com.oracle.truffle.api.CompilerDirectives;
import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.InvalidArrayIndexException;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.interop.UnsupportedMessageException;
import com.oracle.truffle.api.interop.UnsupportedTypeException;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

import scheme.runtime.InteropValues;
import scheme.runtime.SchemeLanguage;

/**
 * A homogeneous numeric vector of SRFI 160 (and 4) other than a {@code u8vector}, which is a
 * bytevector (design.md D21, "Homogeneous numeric vectors"): a type tag, {@link #S8} to
 * {@link #C128}, and a Java primitive array of the type's elements, two per element for the complex
 * types. Literals are immutable.
 *
 * <table>
 * <caption>Storage</caption>
 * <tr><th>Type</th><th>Storage</th><th>An element</th></tr>
 * <tr><td>s8, s16, s32, s64</td><td>{@code byte[]}, {@code short[]}, {@code int[]}, {@code long[]}</td><td>a fixnum</td></tr>
 * <tr><td>u16, u32</td><td>{@code char[]}, {@code int[]} (unsigned)</td><td>a fixnum</td></tr>
 * <tr><td>u64</td><td>{@code long[]} (unsigned)</td><td>a fixnum, a bignum from 2^63</td></tr>
 * <tr><td>f32, f64</td><td>{@code float[]}, {@code double[]}</td><td>a flonum</td></tr>
 * <tr><td>c64, c128</td><td>{@code float[]}, {@code double[]} (real, imaginary, ...)</td><td>a non-real complex number with flonum parts</td></tr>
 * </table>
 *
 * <p>The static methods take a type and a storage array, so that a primitive whose type is a
 * constant (each type's {@code -ref}, {@code -set!}, ...) gets a switch that partial evaluation
 * folds to one case, and an exact cast of the array. They also take {@link #U8}, a bytevector's
 * {@code byte[]} read as unsigned, for the code (srfi 160 u8) shares with the other types; U8 is no
 * type of this class.
 */
@ExportLibrary(InteropLibrary.class)
public final class SNumericVector implements TruffleObject {

    public static final int S8 = 0;
    public static final int U16 = 1;
    public static final int S16 = 2;
    public static final int U32 = 3;
    public static final int S32 = 4;
    public static final int U64 = 5;
    public static final int S64 = 6;
    public static final int F32 = 7;
    public static final int F64 = 8;
    public static final int C64 = 9;
    public static final int C128 = 10;
    /** The number of this class's types: S8 to C128. */
    public static final int TYPES = 11;
    /** A bytevector's bytes, for the static methods only: not a type of this class. */
    public static final int U8 = 11;

    private static final String[] TAGS = {"s8", "u16", "s16", "u32", "s32", "u64", "s64", "f32", "f64", "c64", "c128", "u8"};

    /** What an element of each type is, for messages. */
    private static final String[] ELEMENTS = {"an exact integer from -128 to 127", "an exact integer from 0 to 65535", "an exact integer from -32768 to 32767",
                    "an exact integer from 0 to 4294967295", "an exact integer from -2147483648 to 2147483647", "an exact integer from 0 to 18446744073709551615",
                    "an exact integer from -9223372036854775808 to 9223372036854775807", "an inexact real", "an inexact real", "an inexact number", "an inexact number",
                    "an exact integer from 0 to 255"};

    private static final BigInteger TWO_TO_64 = BigInteger.ONE.shiftLeft(64);

    /** {@link #S8} to {@link #C128}. */
    public final int type;
    /** The elements: the type's array, of exactly that class (see the class comment). */
    public final Object storage;
    /** The number of elements (half the array's length for a complex type). */
    public final int length;
    public final boolean immutable;

    public SNumericVector(int type, Object storage, boolean immutable) {
        assert type >= 0 && type < TYPES && storage.getClass() == newStorage(type, 0).getClass();
        this.type = type;
        this.storage = storage;
        this.length = length(type, storage);
        this.immutable = immutable;
    }

    /** A mutable vector of {@code length} zeros. */
    public static SNumericVector zeros(int type, int length) {
        return new SNumericVector(type, newStorage(type, length), false);
    }

    /** The type's tag: {@code s8}, ..., {@code c128}, or {@code u8} for {@link #U8}. */
    public static String tag(int type) {
        return TAGS[type];
    }

    /** What an element of the type is, for messages: "an exact integer from 0 to 255", ... */
    public static String elementDescription(int type) {
        return ELEMENTS[type];
    }

    /** The type whose tag is {@code tag}, or -1 ({@link #U8}'s tag included: a bytevector's). */
    public static int typeOf(String tag) {
        for (int t = 0; t < TYPES; t++) {
            if (TAGS[t].equals(tag)) {
                return t;
            }
        }
        return -1;
    }

    /** Whether the type's elements are complex numbers, two array elements each. */
    public static boolean isComplex(int type) {
        return type == C64 || type == C128;
    }

    /** A new array of the type for {@code length} elements, all zero. */
    public static Object newStorage(int type, int length) {
        switch (type) {
            case S8:
            case U8:
                return new byte[length];
            case U16:
                return new char[length];
            case S16:
                return new short[length];
            case U32:
            case S32:
                return new int[length];
            case U64:
            case S64:
                return new long[length];
            case F32:
                return new float[length];
            case F64:
                return new double[length];
            case C64:
                return new float[2 * length];
            case C128:
                return new double[2 * length];
            default:
                throw CompilerDirectives.shouldNotReachHere();
        }
    }

    /** The number of elements in the type's array {@code storage}. */
    public static int length(int type, Object storage) {
        switch (type) {
            case S8:
            case U8:
                return CompilerDirectives.castExact(storage, byte[].class).length;
            case U16:
                return CompilerDirectives.castExact(storage, char[].class).length;
            case S16:
                return CompilerDirectives.castExact(storage, short[].class).length;
            case U32:
            case S32:
                return CompilerDirectives.castExact(storage, int[].class).length;
            case U64:
            case S64:
                return CompilerDirectives.castExact(storage, long[].class).length;
            case F32:
                return CompilerDirectives.castExact(storage, float[].class).length;
            case F64:
                return CompilerDirectives.castExact(storage, double[].class).length;
            case C64:
                return CompilerDirectives.castExact(storage, float[].class).length / 2;
            case C128:
                return CompilerDirectives.castExact(storage, double[].class).length / 2;
            default:
                throw CompilerDirectives.shouldNotReachHere();
        }
    }

    /** Element {@code i} of the type's array {@code storage}, as the Scheme number it is. */
    public static Object get(int type, Object storage, int i) {
        switch (type) {
            case S8:
                return (long) CompilerDirectives.castExact(storage, byte[].class)[i];
            case U8:
                return (long) (CompilerDirectives.castExact(storage, byte[].class)[i] & 0xff);
            case U16:
                return (long) CompilerDirectives.castExact(storage, char[].class)[i];
            case S16:
                return (long) CompilerDirectives.castExact(storage, short[].class)[i];
            case U32:
                return CompilerDirectives.castExact(storage, int[].class)[i] & 0xffffffffL;
            case S32:
                return (long) CompilerDirectives.castExact(storage, int[].class)[i];
            case U64: {
                long x = CompilerDirectives.castExact(storage, long[].class)[i];
                return x >= 0 ? (Object) x : unsigned(x);
            }
            case S64:
                return CompilerDirectives.castExact(storage, long[].class)[i];
            case F32:
                return (double) CompilerDirectives.castExact(storage, float[].class)[i];
            case F64:
                return CompilerDirectives.castExact(storage, double[].class)[i];
            case C64: {
                float[] a = CompilerDirectives.castExact(storage, float[].class);
                return SComplex.inexact(a[2 * i], a[2 * i + 1]);
            }
            case C128: {
                double[] a = CompilerDirectives.castExact(storage, double[].class);
                return SComplex.inexact(a[2 * i], a[2 * i + 1]);
            }
            default:
                throw CompilerDirectives.shouldNotReachHere();
        }
    }

    /** A u64 element from 2^63: a bignum. */
    @TruffleBoundary
    private static Object unsigned(long x) {
        return SBigInteger.normalize(BigInteger.valueOf(x).add(TWO_TO_64));
    }

    /** Whether {@code value} is a valid element of the type (SRFI 160's {@code @?}). */
    public static boolean isValid(int type, Object value) {
        switch (type) {
            case S8:
                return value instanceof Long x && x >= Byte.MIN_VALUE && x <= Byte.MAX_VALUE;
            case U8:
                return value instanceof Long x && x >= 0 && x <= 0xff;
            case U16:
                return value instanceof Long x && x >= 0 && x <= 0xffff;
            case S16:
                return value instanceof Long x && x >= Short.MIN_VALUE && x <= Short.MAX_VALUE;
            case U32:
                return value instanceof Long x && x >= 0 && x <= 0xffffffffL;
            case S32:
                return value instanceof Long x && x >= Integer.MIN_VALUE && x <= Integer.MAX_VALUE;
            case U64:
                return value instanceof Long x ? x >= 0 : value instanceof SBigInteger b && isBigU64(b);
            case S64:
                return value instanceof Long;
            case F32:
            case F64:
                return value instanceof Double;
            case C64:
            case C128:
                return value instanceof Double || value instanceof SComplex c && c.real instanceof Double;
            default:
                throw CompilerDirectives.shouldNotReachHere();
        }
    }

    /** Whether a bignum (so not below 2^63) is below 2^64. */
    @TruffleBoundary
    private static boolean isBigU64(SBigInteger b) {
        return b.value.signum() > 0 && b.value.bitLength() <= 64;
    }

    /**
     * Stores {@code value} as element {@code i} of the type's array {@code storage}, if it is a
     * valid element; else stores nothing and returns false. The index must be in range;
     * immutability is the caller's to check.
     */
    public static boolean set(int type, Object storage, int i, Object value) {
        switch (type) {
            case S8:
                if (value instanceof Long x && x >= Byte.MIN_VALUE && x <= Byte.MAX_VALUE) {
                    CompilerDirectives.castExact(storage, byte[].class)[i] = (byte) (long) x;
                    return true;
                }
                return false;
            case U8:
                if (value instanceof Long x && x >= 0 && x <= 0xff) {
                    CompilerDirectives.castExact(storage, byte[].class)[i] = (byte) (long) x;
                    return true;
                }
                return false;
            case U16:
                if (value instanceof Long x && x >= 0 && x <= 0xffff) {
                    CompilerDirectives.castExact(storage, char[].class)[i] = (char) (long) x;
                    return true;
                }
                return false;
            case S16:
                if (value instanceof Long x && x >= Short.MIN_VALUE && x <= Short.MAX_VALUE) {
                    CompilerDirectives.castExact(storage, short[].class)[i] = (short) (long) x;
                    return true;
                }
                return false;
            case U32:
                if (value instanceof Long x && x >= 0 && x <= 0xffffffffL) {
                    CompilerDirectives.castExact(storage, int[].class)[i] = (int) (long) x;
                    return true;
                }
                return false;
            case S32:
                if (value instanceof Long x && x >= Integer.MIN_VALUE && x <= Integer.MAX_VALUE) {
                    CompilerDirectives.castExact(storage, int[].class)[i] = (int) (long) x;
                    return true;
                }
                return false;
            case U64:
                if (value instanceof Long x && x >= 0) {
                    CompilerDirectives.castExact(storage, long[].class)[i] = x;
                    return true;
                }
                if (value instanceof SBigInteger b && isBigU64(b)) {
                    CompilerDirectives.castExact(storage, long[].class)[i] = bigU64Bits(b);
                    return true;
                }
                return false;
            case S64:
                if (value instanceof Long x) {
                    CompilerDirectives.castExact(storage, long[].class)[i] = x;
                    return true;
                }
                return false;
            case F32:
                if (value instanceof Double x) {
                    CompilerDirectives.castExact(storage, float[].class)[i] = (float) (double) x;
                    return true;
                }
                return false;
            case F64:
                if (value instanceof Double x) {
                    CompilerDirectives.castExact(storage, double[].class)[i] = x;
                    return true;
                }
                return false;
            case C64: {
                float[] a = CompilerDirectives.castExact(storage, float[].class);
                if (value instanceof Double x) {
                    a[2 * i] = (float) (double) x;
                    a[2 * i + 1] = 0;
                    return true;
                }
                if (value instanceof SComplex c && c.real instanceof Double re && c.imag instanceof Double im) {
                    a[2 * i] = (float) (double) re;
                    a[2 * i + 1] = (float) (double) im;
                    return true;
                }
                return false;
            }
            case C128: {
                double[] a = CompilerDirectives.castExact(storage, double[].class);
                if (value instanceof Double x) {
                    a[2 * i] = x;
                    a[2 * i + 1] = 0;
                    return true;
                }
                if (value instanceof SComplex c && c.real instanceof Double re && c.imag instanceof Double im) {
                    a[2 * i] = re;
                    a[2 * i + 1] = im;
                    return true;
                }
                return false;
            }
            default:
                throw CompilerDirectives.shouldNotReachHere();
        }
    }

    @TruffleBoundary
    private static long bigU64Bits(SBigInteger b) {
        return b.value.longValue();
    }

    /**
     * Stores the valid element {@code value} at every index in {@code [start, end)} of the type's
     * array {@code storage}.
     */
    @TruffleBoundary
    public static void fill(int type, Object storage, int start, int end, Object value) {
        if (start == end) {
            return;
        }
        boolean valid = set(type, storage, start, value);
        assert valid;
        switch (type) {
            case S8:
            case U8: {
                byte[] a = (byte[]) storage;
                Arrays.fill(a, start, end, a[start]);
                break;
            }
            case U16: {
                char[] a = (char[]) storage;
                Arrays.fill(a, start, end, a[start]);
                break;
            }
            case S16: {
                short[] a = (short[]) storage;
                Arrays.fill(a, start, end, a[start]);
                break;
            }
            case U32:
            case S32: {
                int[] a = (int[]) storage;
                Arrays.fill(a, start, end, a[start]);
                break;
            }
            case U64:
            case S64: {
                long[] a = (long[]) storage;
                Arrays.fill(a, start, end, a[start]);
                break;
            }
            case F32: {
                float[] a = (float[]) storage;
                Arrays.fill(a, start, end, a[start]);
                break;
            }
            case F64: {
                double[] a = (double[]) storage;
                Arrays.fill(a, start, end, a[start]);
                break;
            }
            default:
                for (int i = start + 1; i < end; i++) {
                    set(type, storage, i, value);
                }
        }
    }

    /** A new array of the type, of the elements {@code [start, end)} of {@code storage}. */
    @TruffleBoundary
    public static Object copyOfRange(int type, Object storage, int start, int end) {
        int w = isComplex(type) ? 2 : 1;
        Object copy = newStorage(type, end - start);
        System.arraycopy(storage, w * start, copy, 0, w * (end - start));
        return copy;
    }

    /**
     * Copies the elements {@code [start, end)} of {@code from} to {@code to} at {@code at}, both
     * arrays of the type, as if through a temporary when they are one array.
     */
    public static void copy(int type, Object to, int at, Object from, int start, int end) {
        int w = isComplex(type) ? 2 : 1;
        System.arraycopy(from, w * start, to, w * at, w * (end - start));
    }

    /** Element {@code i}, as the Scheme number it is. The index must be in range. */
    public Object get(int i) {
        return get(type, storage, i);
    }

    /** A fresh array of every element, each the Scheme number it is. */
    @TruffleBoundary
    public Object[] toArray() {
        Object[] elements = new Object[length];
        for (int i = 0; i < length; i++) {
            elements[i] = get(type, storage, i);
        }
        return elements;
    }

    /**
     * Whether {@code other} has this one's type and elements, each {@code eqv?} to this one's: so
     * flonums compared by their bits, as {@code eqv?} compares them (equal?, design.md D21).
     */
    @TruffleBoundary
    public boolean sameElements(SNumericVector other) {
        if (type != other.type || length != other.length) {
            return false;
        }
        Object a = storage;
        Object b = other.storage;
        switch (type) {
            case S8:
                return Arrays.equals((byte[]) a, (byte[]) b);
            case U16:
                return Arrays.equals((char[]) a, (char[]) b);
            case S16:
                return Arrays.equals((short[]) a, (short[]) b);
            case U32:
            case S32:
                return Arrays.equals((int[]) a, (int[]) b);
            case U64:
            case S64:
                return Arrays.equals((long[]) a, (long[]) b);
            case F32:
            case C64: {
                // A float is a double exactly, and eqv? compares doubles by their bits
                // (Double.equals), so floats by theirs (Float.equals, as Arrays.equals does).
                return Arrays.equals((float[]) a, (float[]) b);
            }
            default:
                return Arrays.equals((double[]) a, (double[]) b);
        }
    }

    // An array of numbers to interop (design.md D10, D21). Literals are read-only.

    @ExportMessage
    boolean hasArrayElements() {
        return true;
    }

    @ExportMessage
    long getArraySize() {
        return length;
    }

    @ExportMessage
    boolean isArrayElementReadable(long index) {
        return index >= 0 && index < length;
    }

    @ExportMessage
    boolean isArrayElementModifiable(long index) {
        return !immutable && isArrayElementReadable(index);
    }

    @ExportMessage
    boolean isArrayElementInsertable(@SuppressWarnings("unused") long index) {
        return false;
    }

    @ExportMessage
    Object readArrayElement(long index) throws InvalidArrayIndexException {
        if (!isArrayElementReadable(index)) {
            throw InvalidArrayIndexException.create(index);
        }
        return get((int) index);
    }

    @ExportMessage
    void writeArrayElement(long index, Object value) throws InvalidArrayIndexException, UnsupportedMessageException, UnsupportedTypeException {
        if (!isArrayElementReadable(index)) {
            throw InvalidArrayIndexException.create(index);
        }
        if (immutable) {
            throw UnsupportedMessageException.create();
        }
        if (!set(type, storage, (int) index, InteropValues.toScheme(value))) {
            throw invalid(value);
        }
    }

    @TruffleBoundary
    private UnsupportedTypeException invalid(Object value) {
        return UnsupportedTypeException.create(new Object[]{value}, "an element of a " + tag(type) + "vector is " + elementDescription(type));
    }

    // Interop (design.md D10).

    @ExportMessage
    boolean hasLanguageId() {
        return true;
    }

    @ExportMessage
    String getLanguageId() {
        return SchemeLanguage.ID;
    }

    @ExportMessage
    boolean hasMetaObject() {
        return true;
    }

    @ExportMessage
    Object getMetaObject() {
        return SchemeType.numericVector(type);
    }

    @ExportMessage
    Object toDisplayString(@SuppressWarnings("unused") boolean allowSideEffects) {
        return InteropValues.display(this);
    }
}
