package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.PolyglotException;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import scheme.launcher.SchemeMain;

/**
 * M15-01: the SRFIs' library names and their lazy loading (design.md D21, "Library names", "Where
 * they live, and when they load" and "The infrastructure's choices"). Every alias of a SRFI is
 * rewritten to its canonical name, {@code (srfi N)}, before the lookup, so each imports the one
 * instance; {@code cond-expand} sees every alias; a {@code (srfi ...)} name that is no library says
 * why; and a context that names no SRFI reads nothing of the SRFI project.
 */
public class SrfiNamesTest {

    private static final String SCHEME = "scheme";

    /** Every form that names SRFI 16, Syntax for procedures of variable arity (mnemonic: case-lambda). */
    private static final List<String> SRFI_16 = List.of("(srfi 16)", "(srfi 16 case-lambda)", "(srfi :16)", "(srfi :16 case-lambda)", "(srfi srfi-16)",
                    "(srfi case-lambda-16)", "(srfi case-lambda)");

    @Rule public TemporaryFolder folder = new TemporaryFolder();

    private final ByteArrayOutputStream log = new ByteArrayOutputStream();

    private Context context() {
        return SchemeMain.newContext(List.of(folder.getRoot().getPath())).out(new ByteArrayOutputStream()).option("log.scheme.library.level", "FINE").logHandler(log).build();
    }

    private String run(String program) {
        try (Context context = context()) {
            return context.eval(SCHEME, program).toString();
        }
    }

    private String error(String program) {
        try (Context context = context()) {
            PolyglotException e = assertThrows(PolyglotException.class, () -> context.eval(SCHEME, program));
            assertTrue(e.getMessage(), e.isGuestException());
            return e.getMessage();
        }
    }

    private String log() {
        return log.toString(StandardCharsets.UTF_8);
    }

    private static int count(String text, String part) {
        int n = 0;
        for (int i = text.indexOf(part); i >= 0; i = text.indexOf(part, i + 1)) {
            n++;
        }
        return n;
    }

    @Test
    public void everyAliasImportsTheSameBindings() {
        // One import set per form, in one import: R7RS §5.2 makes an identifier imported twice with
        // different bindings an error, so this runs only if every form gives the same case-lambda.
        String imports = String.join(" ", SRFI_16.stream().map(name -> "(prefix " + name + " p" + SRFI_16.indexOf(name) + ":)").toList());
        assertEquals("(3 (1))", run("(import (scheme base) " + String.join(" ", SRFI_16) + " " + imports + ")" +
                        "(define f (p6:case-lambda ((x) (list x)) ((x y) (+ x y))))" +
                        "(define g (case-lambda ((x) (list x)) ((x y) (+ x y))))" +
                        "(list (f 1 2) (g 1))"));
        // And the library was instantiated once, from the project's resources.
        assertEquals(log(), 1, count(log(), "library (srfi 16) loaded from srfi/srfi.16.sld"));
        assertEquals(log(), 1, count(log(), "library (srfi 16) loaded"));
    }

    @Test
    public void anAliasNamesTheSameInstance() throws IOException {
        // A library's own definitions: a program's define-library under an alias is the SRFI's
        // canonical name too, so (srfi lists) and (srfi 1) share its cells.
        assertEquals("(2 2 #t)", run("""
                        (define-library (srfi lists)
                          (import (scheme base))
                          (export count bump!)
                          (begin (define count 0) (define (bump!) (set! count (+ count 1)))))
                        (import (scheme base) (prefix (srfi 1) a:) (prefix (srfi :1 lists) b:) (prefix (srfi lists-1) c:))
                        (a:bump!)
                        (c:bump!)
                        (list a:count b:count (eq? a:bump! b:bump!))
                        """));
        // A library file on the library path under an alias is found by its canonical name.
        Path dir = folder.getRoot().toPath().resolve("srfi");
        Files.createDirectories(dir);
        Files.writeString(dir.resolve("280.sld"), "(define-library (srfi 280) (import (scheme base)) (export x) (begin (define x 280)))", StandardCharsets.UTF_8);
        assertEquals("280", run("(import (scheme base) (srfi 280)) x"));
        // A shared name is no alias, so a library of the library path's own may have it.
        Files.writeString(dir.resolve("records.sld"), "(define-library (srfi records) (import (scheme base)) (export y) (begin (define y 'mine)))", StandardCharsets.UTF_8);
        assertEquals("mine", run("(import (scheme base) (srfi records)) y"));
    }

    @Test
    public void condExpandSeesEveryAlias() {
        for (String name : SRFI_16) {
            assertEquals(name, "#t", run("(import (scheme base)) (cond-expand ((library " + name + ") #t) (else #f))"));
        }
        assertEquals("#t", run("(import (scheme base)) (cond-expand ((library (srfi define-values)) #t) (else #f))"));
        // A shared name, a SRFI that is no library, one that waits for threads, one that is not final.
        for (String name : List.of("(srfi records)", "(srfi 10)", "(srfi 18)", "(srfi multithreading)", "(srfi 40)")) {
            assertEquals(name, "#f", run("(import (scheme base)) (cond-expand ((library " + name + ") #t) (else #f))"));
        }
        // cond-expand doesn't load the library, and features gains nothing (D21, "Feature identifiers").
        assertFalse(log(), log().contains("loaded"));
        assertEquals("#f", run("(import (scheme base) (srfi 16)) (if (memq 'srfi-16 (features)) #t #f)"));
    }

    @Test
    public void aSharedNameListsItsCandidates() {
        assertTrue(error("(import (srfi records))").contains(
                        "more than one SRFI is named records, so name one of them: (srfi 9 records), (srfi 57 records), (srfi 99 records), (srfi 131 records), (srfi 136 records), (srfi 240 records): (srfi records)"));
        assertTrue(error("(import (srfi strings))").contains("(srfi 13 strings), (srfi 140 strings), (srfi 152 strings)"));
    }

    @Test
    public void aSrfiThatIsNoLibrarySaysWhy() {
        // Class d: not applicable, with docs/srfi.md's reason.
        assertTrue(error("(import (srfi 10))").contains("SRFI 10 is not applicable (its reader calls Scheme constructors while reading"));
        assertTrue(error("(import (srfi compiling))").contains("SRFI 138 is not applicable (compile-r7rs"));
        // The threads group (M16).
        assertTrue(error("(import (srfi 18))").contains("SRFI 18 is not provided: it waits for threads"));
        assertTrue(error("(import (srfi :21 real-time-multithreading))").contains("SRFI 21 is not provided: it waits for threads"));
        // A number that is no final SRFI: withdrawn, a draft, or none at all.
        assertTrue(error("(import (srfi 40))").contains("there is no final SRFI 40: (srfi 40)"));
        assertTrue(error("(import (srfi 9999))").contains("there is no final SRFI 9999: (srfi 9999)"));
        // R7RS's syntax, which has no library.
        assertTrue(error("(import (srfi 30))").contains("SRFI 30 has no such library (#| |# comments are R7RS lexical syntax)"));
        // Anything else is not found, as any library.
        assertTrue(error("(import (srfi no-such-name))").contains("syntax error: library not found: (srfi no-such-name)"));
        assertTrue(error("(import (srfi :16 lists))").contains("syntax error: library not found: (srfi :16 lists)"));
    }

    @Test
    public void aContextThatNamesNoSrfiReadsNothingOfTheProject() {
        assertEquals("3", run("(import (scheme base) (scheme write)) (+ 1 2)"));
        assertFalse(log(), log().contains("srfi"));
        // (srfi N) itself reads no name table; an alias does, once.
        run("(import (srfi 16) (srfi 244))");
        assertFalse(log(), log().contains("SRFI name table"));
        run("(import (srfi case-lambda) (srfi define-values))");
        assertEquals(log(), 1, count(log(), "read the SRFI name table, srfi/names.scm, 216 SRFIs"));
    }
}
