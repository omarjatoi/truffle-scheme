package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.PolyglotException;
import org.junit.Test;

/**
 * M15-40: the strings and text group's libraries (AGENTS.md "Areas", STR), SRFI 14, 129 and 175,
 * by their names (design.md D21, "Library names"), and the group's Java primitives
 * (SrfiStrPrimitives): SRFI 14's char-sets, inversion lists that {@code (srfi 14)} builds and
 * combines through them, and SRFI 129's titlecase. What the libraries do is tested by their tests
 * (tests/srfi/14, 129 and 175, tests/srfi-ours/14, 129 and 175), which the SRFI targets run.
 */
public class SrfiStrTest {

    private static final String SCHEME = "scheme";

    /** Every form that names SRFI 14, Character-set Library (mnemonic: char-sets). */
    private static final List<String> SRFI_14 = List.of("(srfi 14)", "(srfi 14 char-sets)", "(srfi :14)", "(srfi :14 char-sets)", "(srfi srfi-14)", "(srfi char-sets-14)",
                    "(srfi char-sets)");

    /** SRFI 129, Titlecase procedures (mnemonic: titlecase). */
    private static final List<String> SRFI_129 = List.of("(srfi 129)", "(srfi 129 titlecase)", "(srfi :129)", "(srfi :129 titlecase)", "(srfi srfi-129)",
                    "(srfi titlecase-129)", "(srfi titlecase)");

    /** SRFI 175, ASCII character library (mnemonic: ascii). */
    private static final List<String> SRFI_175 = List.of("(srfi 175)", "(srfi 175 ascii)", "(srfi :175)", "(srfi :175 ascii)", "(srfi srfi-175)", "(srfi ascii-175)",
                    "(srfi ascii)");

    private static String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = Context.newBuilder(SCHEME).out(out).build()) {
            context.eval(SCHEME, program);
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    /** What {@code expr} writes, with SRFI 14 and 129 imported. */
    private static String write(String expr) {
        return run("(import (scheme base) (scheme char) (scheme write) (srfi 14) (srfi 129)) (write " + expr + ")");
    }

    private static String error(String expr) {
        try (Context context = Context.newBuilder(SCHEME).out(new ByteArrayOutputStream()).err(new ByteArrayOutputStream()).build()) {
            PolyglotException e = assertThrows(PolyglotException.class,
                            () -> context.eval(SCHEME, "(import (scheme base) (srfi 14) (srfi 129)) " + expr));
            assertTrue(e.getMessage(), e.isGuestException());
            return e.getMessage();
        }
    }

    /**
     * An import of every form, each also prefixed: R7RS §5.2 makes an identifier imported twice
     * with different bindings an error, so the program runs only if every form gives the same.
     */
    private static String imports(List<String> names, String binding) {
        StringBuilder imports = new StringBuilder("(import (scheme base) (scheme write)");
        StringBuilder same = new StringBuilder("(display (list");
        for (int i = 0; i < names.size(); i++) {
            imports.append(' ').append(names.get(i)).append(" (prefix ").append(names.get(i)).append(" p").append(i).append(":)");
            same.append(" (eq? ").append(binding).append(" p").append(i).append(':').append(binding).append(')');
        }
        return imports.append(")\n").toString() + same.append("))\n");
    }

    private static String allTrue(int n) {
        return "(" + String.join(" ", Collections.nCopies(n, "#t")) + ")";
    }

    @Test
    public void srfi14ByEveryName() {
        assertEquals(allTrue(SRFI_14.size()), run(imports(SRFI_14, "char-set-contains?")));
    }

    @Test
    public void srfi129ByEveryName() {
        assertEquals(allTrue(SRFI_129.size()), run(imports(SRFI_129, "string-titlecase")));
    }

    @Test
    public void srfi175ByEveryName() {
        assertEquals(allTrue(SRFI_175.size()), run(imports(SRFI_175, "ascii-char?")));
    }

    // ---- SRFI 14 ------------------------------------------------------------------------------

    @Test
    public void charSetsAreRecordsOfTheirOwn() {
        assertEquals("#<record <char-set>>", write("(char-set #\\a)"));
        assertEquals("(#t #f #f)", write("(map char-set? (list char-set:empty (bytevector) (string->utf8 \"a\")))"));
    }

    @Test
    public void adjoinAndDelete() {
        // Repeated characters, adjacent ones that join a range, and ones already in the set.
        assertEquals("\"abcxyz\"", write("(char-set->string (char-set #\\z #\\b #\\a #\\c #\\b #\\x #\\y))"));
        assertEquals("\"abcdef\"", write("(char-set->string (char-set-adjoin (string->char-set \"abef\") #\\d #\\c #\\a))"));
        assertEquals("\"af\"", write("(char-set->string (char-set-delete (string->char-set \"abcdef\") #\\e #\\c #\\b #\\d #\\z))"));
        assertEquals("\"\"", write("(char-set->string (char-set-delete (char-set #\\a) #\\a))"));
    }

    @Test
    public void ranges() {
        assertEquals("(3 0 0 4096)", write("(map char-set-size (list (ucs-range->char-set 0 3) (ucs-range->char-set 5 5) (ucs-range->char-set #xD800 #xE000)" +
                        " (ucs-range->char-set #xD000 #xE800)))"));
        assertEquals("1112064", write("(char-set-size (ucs-range->char-set 0 (expt 10 30)))"));
    }

    @Test
    public void algebra() {
        String a = "(string->char-set \"abcdefgh\")";
        String b = "(string->char-set \"defxyz\")";
        assertEquals("(\"abcdefghxyz\" \"def\" \"abcgh\" \"abcghxyz\")", write("(map char-set->string (list (char-set-union " + a + " " + b + ") (char-set-intersection " + a +
                        " " + b + ") (char-set-difference " + a + " " + b + ") (char-set-xor " + a + " " + b + ")))"));
        // Sets of many ranges, and the complement around the surrogates.
        assertEquals("(#t #t #t)", write("(list (char-set= char-set:full (char-set-union char-set:letter (char-set-complement char-set:letter)))" +
                        " (char-set= char-set:empty (char-set-intersection char-set:letter (char-set-complement char-set:letter)))" +
                        " (char-set= char-set:letter (char-set-xor char-set:full (char-set-complement char-set:letter))))"));
        assertEquals("(#t #f #t #t)", write("(list (char-set<= char-set:digit char-set:letter+digit) (char-set<= char-set:letter+digit char-set:digit)" +
                        " (char-set<= char-set:empty char-set:empty) (char-set<= char-set:upper-case char-set:letter))"));
        assertEquals("2048", write("(- #x110000 (char-set-size (char-set-complement char-set:empty)))"));
    }

    @Test
    public void cursorsWalkTheSet() {
        assertEquals("(97 98 99 55295 57344 1114111)",
                        write("(let ((cs (char-set #\\a #\\b #\\c #\\xD7FF #\\xE000 #\\x10FFFF))) (let loop ((cur (char-set-cursor cs)) (out '()))" +
                                        " (if (end-of-char-set? cur) (reverse out) (loop (char-set-cursor-next cs cur) (cons (char->integer (char-set-ref cs cur)) out)))))"));
    }

    @Test
    public void hashIsOfTheContents() {
        assertEquals("#t", write("(= (char-set-hash (char-set #\\a #\\b)) (char-set-hash (char-set-union (char-set #\\b) (char-set #\\a))))"));
        assertEquals("#t", write("(let ((h (char-set-hash char-set:letter 10))) (and (exact-integer? h) (<= 0 h 9)))"));
    }

    /** Rule 4: the list a primitive walks and the list it builds are as long as the set, a million. */
    @Test
    public void deepLists() {
        assertEquals("1", write("(char-set-size (list->char-set (string->list (make-string 1000000 #\\a))))"));
        assertEquals("1000000", write("(char-set-size (list->char-set (string->list (char-set->string (ucs-range->char-set #x10000 (+ #x10000 1000000))))))"));
        assertEquals("1112064", write("(length (char-set->list char-set:full))"));
        assertEquals("1112064", write("(string-length (char-set->string char-set:full))"));
    }

    @Test
    public void errorsNameTheProcedure() {
        assertTrue(error("(char-set-contains? 5 #\\a)").contains("char-set-contains?: argument 1 is not a char-set"));
        assertTrue(error("(list->char-set '(#\\a 1))").contains("list->char-set: argument 1 has an element that is not a character"));
        assertTrue(error("(char-set #\\a 1)").contains("char-set: argument 2 is not a character"));
        assertTrue(error("(char-set-adjoin char-set:empty #\\a 'b)").contains("char-set-adjoin: argument 3 is not a character"));
        assertTrue(error("(char-set-delete char-set:empty 'b)").contains("char-set-delete: argument 2 is not a character"));
        assertTrue(error("(list->char-set '(#\\a . #\\b))").contains("list->char-set: argument 1 is not a proper list"));
        assertTrue(error("(string->char-set 'a)").contains("string->char-set: argument 1 is not a string"));
        assertTrue(error("(ucs-range->char-set 5 1)").contains("ucs-range->char-set: argument 2"));
        assertTrue(error("(char-set-union char-set:empty char-set:full 5)").contains("char-set-union: argument 3 is not a char-set"));
        assertTrue(error("(char-set-contains? char-set:letter 97)").contains("char-set-contains?: argument 2 is not a character"));
    }

    // ---- SRFI 129 -----------------------------------------------------------------------------

    @Test
    public void titleCaseLetters() {
        assertEquals("(#t #t #f #f)", write("(map char-title-case? (list #\\x01C5 #\\x1FFC #\\x01C4 #\\a))"));
        assertEquals("(#\\ǅ #\\ǅ #\\ǅ #\\A #\\ᾈ #\\ß)", write("(map char-titlecase (list #\\x01C4 #\\x01C5 #\\x01C6 #\\a #\\x1F80 #\\xDF))"));
    }

    /**
     * Every multiple-character titlecase mapping of Unicode's SpecialCasing.txt (as SRFI 129's
     * sample implementation lists them, titlemaps.scm), which SrfiStrPrimitives derives from the
     * JDK's full uppercase mapping.
     */
    @Test
    public void fullTitlecaseMappings() {
        int[][] mappings = {{0x00DF, 0x0053, 0x0073}, {0xFB00, 0x0046, 0x0066}, {0xFB01, 0x0046, 0x0069}, {0xFB02, 0x0046, 0x006C}, {0xFB03, 0x0046, 0x0066, 0x0069},
                        {0xFB04, 0x0046, 0x0066, 0x006C}, {0xFB05, 0x0053, 0x0074}, {0xFB06, 0x0053, 0x0074}, {0x0587, 0x0535, 0x0582}, {0xFB13, 0x0544, 0x0576},
                        {0xFB14, 0x0544, 0x0565}, {0xFB15, 0x0544, 0x056B}, {0xFB16, 0x054E, 0x0576}, {0xFB17, 0x0544, 0x056D}, {0x0149, 0x02BC, 0x004E},
                        {0x0390, 0x0399, 0x0308, 0x0301}, {0x03B0, 0x03A5, 0x0308, 0x0301}, {0x01F0, 0x004A, 0x030C}, {0x1E96, 0x0048, 0x0331}, {0x1E97, 0x0054, 0x0308},
                        {0x1E98, 0x0057, 0x030A}, {0x1E99, 0x0059, 0x030A}, {0x1E9A, 0x0041, 0x02BE}, {0x1F50, 0x03A5, 0x0313}, {0x1F52, 0x03A5, 0x0313, 0x0300},
                        {0x1F54, 0x03A5, 0x0313, 0x0301}, {0x1F56, 0x03A5, 0x0313, 0x0342}, {0x1FB6, 0x0391, 0x0342}, {0x1FC6, 0x0397, 0x0342}, {0x1FD2, 0x0399, 0x0308, 0x0300},
                        {0x1FD3, 0x0399, 0x0308, 0x0301}, {0x1FD6, 0x0399, 0x0342}, {0x1FD7, 0x0399, 0x0308, 0x0342}, {0x1FE2, 0x03A5, 0x0308, 0x0300},
                        {0x1FE3, 0x03A5, 0x0308, 0x0301}, {0x1FE4, 0x03A1, 0x0313}, {0x1FE6, 0x03A5, 0x0342}, {0x1FE7, 0x03A5, 0x0308, 0x0342}, {0x1FF6, 0x03A9, 0x0342},
                        {0x1FB2, 0x1FBA, 0x0345}, {0x1FB4, 0x0386, 0x0345}, {0x1FC2, 0x1FCA, 0x0345}, {0x1FC4, 0x0389, 0x0345}, {0x1FF2, 0x1FFA, 0x0345},
                        {0x1FF4, 0x038F, 0x0345}, {0x1FB7, 0x0391, 0x0342, 0x0345}, {0x1FC7, 0x0397, 0x0342, 0x0345}, {0x1FF7, 0x03A9, 0x0342, 0x0345},
                        // The Greek letters with ypogegrammeni whose titlecase is one character.
                        {0x1F80, 0x1F88}, {0x1F88, 0x1F88}, {0x1FA7, 0x1FAF}, {0x1FB3, 0x1FBC}, {0x1FBC, 0x1FBC}, {0x1FC3, 0x1FCC}, {0x1FF3, 0x1FFC}};
        StringBuilder chars = new StringBuilder();
        StringBuilder expected = new StringBuilder("(");
        for (int[] mapping : mappings) {
            chars.append(String.format(Locale.ROOT, " #\\x%X", mapping[0]));
            expected.append(expected.length() > 1 ? " (" : "(");
            for (int i = 1; i < mapping.length; i++) {
                expected.append(i > 1 ? " " : "").append(mapping[i]);
            }
            expected.append(')');
        }
        assertEquals(expected.append(')').toString(),
                        write("(map (lambda (c) (map char->integer (string->list (string-titlecase (string c))))) (list" + chars + "))"));
    }

    @Test
    public void stringTitlecaseWords() {
        assertEquals("\"Floo Powder\"", write("(string-titlecase \"\\xFB02;oo powDER\")"));
        assertEquals("\"Σας Σας. Ασα\"", write("(string-titlecase \"ΣΑΣ ΣΑΣ. ΑΣΑ\")"));
        assertEquals("\"Xi̇ 1St O'Neil\"", write("(string-titlecase \"x\\x130; 1st o'neil\")"));
        assertEquals("\"\"", write("(string-titlecase \"\")"));
    }

    @Test
    public void titlecaseErrors() {
        assertTrue(error("(char-titlecase \"a\")").contains("char-titlecase: argument 1 is not a character"));
        assertTrue(error("(char-title-case? 1)").contains("char-title-case?: argument 1 is not a character"));
        assertTrue(error("(string-titlecase #\\a)").contains("string-titlecase: argument 1 is not a string"));
    }
}
