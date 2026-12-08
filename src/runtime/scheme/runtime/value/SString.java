package scheme.runtime.value;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

import scheme.runtime.InteropValues;
import scheme.runtime.SchemeError;
import scheme.runtime.SchemeLanguage;

/**
 * A mutable Scheme string with O(1) indexing and {@code string-set!} (design.md D1). It is stored as
 * Latin-1 bytes until a character above 255 is stored, then as UTF-32 code points. Literals are
 * immutable.
 */
@ExportLibrary(InteropLibrary.class)
public final class SString implements TruffleObject {

    private byte[] latin1;
    private int[] wide;
    private final int length;
    private final boolean immutable;

    private SString(byte[] latin1, int[] wide, int length, boolean immutable) {
        this.latin1 = latin1;
        this.wide = wide;
        this.length = length;
        this.immutable = immutable;
    }

    /** A new mutable string. */
    public static SString of(String s) {
        return fromJava(s, false);
    }

    /** An immutable string, for literals. */
    public static SString literal(String s) {
        return fromJava(s, true);
    }

    /**
     * A new mutable string of the UTF-16 text in {@code chars} from {@code offset}, {@code length}
     * units long: what a reader read, without a {@code String} in between. A surrogate pair in the
     * range is one character, as in {@link #of(String)}; a half of one at either end of the range
     * is a lone surrogate.
     */
    @TruffleBoundary
    public static SString of(char[] chars, int offset, int length) {
        java.util.Objects.checkFromIndexSize(offset, length, chars.length);
        byte[] bytes = new byte[length];
        for (int i = 0; i < length; i++) {
            char c = chars[offset + i];
            if (c > 0xff) {
                return wide(bytes, i, chars, offset, length, false);
            }
            bytes[i] = (byte) c;
        }
        return new SString(bytes, null, length, false);
    }

    /**
     * A new mutable string of the first {@code length} Latin-1 characters in {@code bytes}, which a
     * decoder filled (M11-06): the string takes the array, which the caller must not use again, and
     * copies it only to leave out what is past {@code length}.
     */
    @TruffleBoundary
    public static SString ofLatin1(byte[] bytes, int length) {
        java.util.Objects.checkFromIndexSize(0, length, bytes.length);
        return new SString(length == bytes.length ? bytes : java.util.Arrays.copyOf(bytes, length), null, length, false);
    }

    /**
     * A new mutable string of the first {@code length} code points in {@code codePoints}, which a
     * decoder filled and found a character above 255 in (M11-06), so it is stored wide (D1): the
     * string takes the array, which the caller must not use again, and copies it only to leave out
     * what is past {@code length}.
     */
    @TruffleBoundary
    public static SString ofCodePoints(int[] codePoints, int length) {
        java.util.Objects.checkFromIndexSize(0, length, codePoints.length);
        return new SString(null, length == codePoints.length ? codePoints : java.util.Arrays.copyOf(codePoints, length), length, false);
    }

    /** A new mutable string of {@code length} copies of {@code codePoint}. */
    public static SString make(int length, int codePoint) {
        if (codePoint <= 0xff) {
            byte[] bytes = new byte[length];
            java.util.Arrays.fill(bytes, (byte) codePoint);
            return new SString(bytes, null, length, false);
        }
        int[] cps = new int[length];
        java.util.Arrays.fill(cps, codePoint);
        return new SString(null, cps, length, false);
    }

    /**
     * One pass over the text: Latin-1 bytes while every unit is at most 255, which is one character
     * each (a surrogate is above 255); at the first unit above, the code points so far and the rest.
     */
    @TruffleBoundary
    private static SString fromJava(String s, boolean immutable) {
        int length = s.length();
        byte[] bytes = new byte[length];
        for (int i = 0; i < length; i++) {
            char c = s.charAt(i);
            if (c > 0xff) {
                // A String with a unit above 255 holds UTF-16, so its array is a copy of that.
                return wide(bytes, i, s.toCharArray(), 0, length, immutable);
            }
            bytes[i] = (byte) c;
        }
        return new SString(bytes, null, length, immutable);
    }

    /**
     * The UTF-32 string of the {@code units} UTF-16 units in {@code chars} from {@code offset}, whose
     * first {@code start} units are Latin-1 and in {@code latin1} already: pairs a high surrogate
     * with the low one after it, as {@code String.codePoints()} does, and leaves a lone one as it
     * is. The text has at most {@code units} code points, so the array is trimmed only if a pair
     * made it shorter. Each run of units between surrogates is copied by a loop of its own, a
     * fixed distance from where it is read, which the compiler widens many units at a time.
     */
    private static SString wide(byte[] latin1, int start, char[] chars, int offset, int units, boolean immutable) {
        int[] cps = new int[units];
        for (int i = 0; i < start; i++) {
            cps[i] = latin1[i] & 0xff;
        }
        int n = start;
        int i = start;
        while (i < units) {
            int end = i;
            while (end < units && !Character.isSurrogate(chars[offset + end])) {
                end++;
            }
            int shift = n - offset - i;
            for (int j = offset + i; j < offset + end; j++) {
                cps[shift + j] = chars[j];
            }
            n += end - i;
            i = end;
            if (i < units) {
                char c = chars[offset + i];
                if (Character.isHighSurrogate(c) && i + 1 < units && Character.isLowSurrogate(chars[offset + i + 1])) {
                    cps[n++] = Character.toCodePoint(c, chars[offset + i + 1]);
                    i += 2;
                } else {
                    cps[n++] = c;
                    i++;
                }
            }
        }
        return new SString(null, n == units ? cps : java.util.Arrays.copyOf(cps, n), n, immutable);
    }

    public int length() {
        return length;
    }

    public boolean isLatin1() {
        return latin1 != null;
    }

    public boolean isImmutable() {
        return immutable;
    }

    public int codePointAt(int index) {
        if (index < 0 || index >= length) {
            throw outOfRange(index);
        }
        byte[] l = latin1;
        if (l != null) {
            return l[index] & 0xff;
        }
        return wideCodePoints()[index];
    }

    /**
     * {@link #wide}, where {@link #latin1} was found null: tested, rather than assumed not to be
     * null (design.md "Representations chosen outside loops"). Read without the test, its null
     * check is a guard that compiled code can move: in a loop that reads a string's characters
     * ({@code string-ref} in a Scheme loop), Graal's speculative guard movement moved it out of the
     * loop and above the test of {@code latin1}, where it failed for every Latin-1 string. The
     * trapping null check it became then dropped the speculation that keeps a recompilation from
     * moving it again (docs/upstream.md, "A trapping null check of a compressed reference drops its
     * speculation"), so every call of the loop's procedure deoptimized and recompiled it, until
     * Graal gave up. Tested, it is a branch, and the other way is a throw that never happens rather
     * than a deoptimization, which would be a guard again.
     */
    private int[] wideCodePoints() {
        int[] w = wide;
        if (w == null) {
            throw noStorage();
        }
        return w;
    }

    /**
     * Compares {@code a} and {@code b} by code point, lexicographically: negative, zero or positive
     * as {@code a} comes before, is equal to or comes after {@code b} ({@code string<?} and the
     * other comparisons). Each pair of storages has a loop of its own, chosen before it (design.md
     * "Representations chosen outside loops", plan.md M10-06): a loop of {@link #codePointAt}, which
     * tests the storage at every character, let Graal's speculative guard movement hoist the null
     * check of {@code wide} out of the loop, where it ran for Latin-1 strings too, so compiled code
     * that inlined a comparison deoptimized at its first one. Truffle remembers that speculation
     * per call target, and a split is one, so each split paid it again. A wide string's code
     * points are tested before the loop too ({@link #wideCodePoints}), for a comparison in a
     * Scheme loop.
     */
    public static int compare(SString a, SString b) {
        int n = Math.min(a.length, b.length);
        byte[] al = a.latin1;
        byte[] bl = b.latin1;
        int c;
        if (al != null) {
            c = bl != null ? compare(al, bl, n) : compare(al, b.wideCodePoints(), n);
        } else {
            c = bl != null ? -compare(bl, a.wideCodePoints(), n) : compare(a.wideCodePoints(), b.wideCodePoints(), n);
        }
        return c != 0 ? c : Integer.compare(a.length, b.length);
    }

    private static int compare(byte[] x, byte[] y, int n) {
        for (int i = 0; i < n; i++) {
            int cx = x[i] & 0xff;
            int cy = y[i] & 0xff;
            if (cx != cy) {
                return cx < cy ? -1 : 1;
            }
        }
        return 0;
    }

    private static int compare(byte[] x, int[] y, int n) {
        for (int i = 0; i < n; i++) {
            int cx = x[i] & 0xff;
            int cy = y[i];
            if (cx != cy) {
                return cx < cy ? -1 : 1;
            }
        }
        return 0;
    }

    private static int compare(int[] x, int[] y, int n) {
        for (int i = 0; i < n; i++) {
            int cx = x[i];
            int cy = y[i];
            if (cx != cy) {
                return cx < cy ? -1 : 1;
            }
        }
        return 0;
    }

    public void set(int index, int codePoint) {
        if (immutable) {
            throw immutableString();
        }
        if (index < 0 || index >= length) {
            throw outOfRange(index);
        }
        if (latin1 != null) {
            if (codePoint <= 0xff) {
                latin1[index] = (byte) codePoint;
                return;
            }
            widen();
        }
        wideCodePoints()[index] = codePoint;
    }

    /**
     * Copies {@code from}'s characters from {@code start} to {@code end} into this string from
     * {@code at} (plan.md M8-04): {@code substring}, {@code string-append} and {@code string-copy!}.
     * The caller has checked the range against both strings. Between two strings of the same
     * storage it is one array copy, which, like {@code string-copy!}, is correct for overlapping
     * ranges of one string; otherwise it copies character by character, from the end if the ranges
     * overlap so that a later source character is read before it is overwritten.
     */
    @TruffleBoundary
    public void copyFrom(int at, SString from, int start, int end) {
        if (immutable && end > start) {
            throw immutableString();
        }
        if (start < 0 || end > from.length || start > end || at < 0 || at > length - (end - start)) {
            throw outOfRange(at);
        }
        if (latin1 != null && from.latin1 != null) {
            System.arraycopy(from.latin1, start, latin1, at, end - start);
        } else if (wide != null && from.wide != null) {
            System.arraycopy(from.wide, start, wide, at, end - start);
        } else if (from == this && at > start) {
            for (int i = end - 1; i >= start; i--) {
                set(at + i - start, from.codePointAt(i));
            }
        } else {
            for (int i = start; i < end; i++) {
                set(at + i - start, from.codePointAt(i));
            }
        }
    }

    @TruffleBoundary
    private void widen() {
        int[] cps = new int[length];
        for (int i = 0; i < length; i++) {
            cps[i] = latin1[i] & 0xff;
        }
        wide = cps;
        latin1 = null;
    }

    @TruffleBoundary
    private SchemeError outOfRange(int index) {
        return new SchemeError("string index out of range: " + index + " (length " + length + ")");
    }

    /** A string with neither storage: never (each constructor sets one, and {@link #widen} the other). */
    @TruffleBoundary
    private static IllegalStateException noStorage() {
        return new IllegalStateException("a string with neither Latin-1 nor wide storage");
    }

    @TruffleBoundary
    private static SchemeError immutableString() {
        return new SchemeError("string is immutable");
    }

    @Override
    @TruffleBoundary
    public String toString() {
        StringBuilder sb = new StringBuilder(length);
        for (int i = 0; i < length; i++) {
            sb.appendCodePoint(codePointAt(i));
        }
        return sb.toString();
    }

    // A string to interop (design.md D10). Other languages get a copy (asString).

    @ExportMessage
    boolean isString() {
        return true;
    }

    @ExportMessage
    @TruffleBoundary
    String asString() {
        return toString();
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
        return SchemeType.STRING;
    }

    @ExportMessage
    Object toDisplayString(@SuppressWarnings("unused") boolean allowSideEffects) {
        return InteropValues.display(this);
    }
}
