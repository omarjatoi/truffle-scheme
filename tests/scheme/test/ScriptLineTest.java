package scheme.test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

import org.graalvm.polyglot.Context;
import org.graalvm.polyglot.PolyglotException;
import org.graalvm.polyglot.Source;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import scheme.launcher.SchemeMain;
import scheme.reader.Reader;
import scheme.reader.Syntax;
import scheme.runtime.SchemeError;
import scheme.runtime.SchemeLanguage;
import scheme.runtime.printer.Printer;
import scheme.runtime.printer.Printer.Mode;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SErrorObject;
import scheme.runtime.value.SymbolTable;

/**
 * M15-04: a script's {@code #!} line (design.md D17, "Scripts"). Program text that starts with
 * {@code #!/} or {@code #! } skips its first line, as a line comment that keeps the file's line
 * numbers; nothing else changes: a directive there is still a directive, an unknown one is still
 * an error, and {@code read} on a port skips nothing.
 */
public class ScriptLineTest {

    private static final String SCHEME = "scheme";

    @Rule public TemporaryFolder folder = new TemporaryFolder();

    private final SymbolTable symbols = new SymbolTable();

    /** A reader over program text, as the expander reads every source. */
    private Reader program(String text) {
        return Reader.forSource(com.oracle.truffle.api.source.Source.newBuilder(SchemeLanguage.ID, text, "script.scm").build(), symbols, true);
    }

    private static String write(Object datum) {
        return Printer.print(datum instanceof Syntax ? Syntax.toDatum(datum) : datum, Mode.WRITE);
    }

    private static void readError(Reader reader, String what) {
        SchemeError e = assertThrows(what, SchemeError.class, reader::readSyntax);
        assertEquals(what, SErrorObject.Kind.READ, e.getErrorObject().kind);
        assertTrue(e.getMessage(), e.getMessage().contains("unknown directive"));
    }

    @Test
    public void programTextSkipsTheFirstLine() {
        for (String line : List.of("#!/usr/bin/env scheme", "#! /usr/bin/env scheme", "#!/", "#! ", "#!/bin/scheme -I lib (not data")) {
            for (String end : List.of("\n", "\r", "\r\n")) {
                Reader r = program(line + end + "(display 1) x");
                Object first = r.readSyntax();
                assertEquals(line, "(display 1)", write(first));
                // The line is skipped, not removed: the next one is still line 2.
                assertEquals(line, 2, ((Syntax) first).source.getStartLine());
                assertEquals("x", write(r.readSyntax()));
                assertSame(SConstant.EOF, r.readSyntax());
            }
        }
        // A script with nothing after the line.
        assertSame(SConstant.EOF, program("#!/usr/bin/env scheme").readSyntax());
        assertSame(SConstant.EOF, program("#!/usr/bin/env scheme\n").readSyntax());
    }

    @Test
    public void onlyTheFirstLineAndOnlyWithASlashOrASpace() {
        // A directive on the first line is still a directive.
        Reader folding = program("#!fold-case\n(DISPLAY 'ABC)");
        assertEquals("(display (quote abc))", write(folding.readSyntax()));
        assertEquals("(DISPLAY (quote ABC))", write(program("#!no-fold-case\n(DISPLAY 'ABC)").readSyntax()));
        // Anything else after the #! is a directive's name, and an unknown one is an error.
        readError(program("#!foo\n1"), "#!foo");
        readError(program("#!\n1"), "#! and a line ending");
        readError(program("#!\t/usr/bin/env scheme\n1"), "#! and a tab");
        // Not at the start of the text: after anything, a space or a line included.
        readError(program(" #!/usr/bin/env scheme\n1"), "after a space");
        readError(program("\n#!/usr/bin/env scheme\n1"), "on the second line");
        Reader later = program("#!/usr/bin/env scheme\n1\n#!/usr/bin/env scheme\n2");
        assertEquals(1L, Syntax.toDatum(later.readSyntax()));
        readError(later, "a second #! line");
        // A script's first line, then a directive.
        assertEquals("abc", write(program("#!/usr/bin/env scheme\n#!fold-case\nABC").readSyntax()));
    }

    @Test
    public void readOnAPortSkipsNothing() {
        // Data, not program text: R7RS's syntax, where #!/ starts an unknown directive.
        SchemeError e = assertThrows(SchemeError.class, () -> Reader.forString("#!/usr/bin/env scheme\n1", symbols, false).read());
        assertTrue(e.getMessage(), e.getMessage().contains("unknown directive #!/usr/bin/env"));
        assertEquals("(\"read: unknown directive #! at line 1, column 1\" #t)", run("""
                        (import (scheme base) (scheme read) (scheme write))
                        (write (guard (e ((error-object? e) (list (error-object-message e) (read-error? e))))
                                 (read (open-input-string "#! /usr/bin/env scheme\\n1"))))"""));
    }

    private String run(String program) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = SchemeMain.newContext(List.of(folder.getRoot().getPath())).out(out).build()) {
            context.eval(Source.newBuilder(SCHEME, program, "main.scm").buildLiteral());
        }
        return out.toString(StandardCharsets.UTF_8);
    }

    private Path file(String name, String text) throws IOException {
        Path path = folder.getRoot().toPath().resolve(name);
        Files.createDirectories(path.getParent());
        Files.writeString(path, text, StandardCharsets.UTF_8);
        return path;
    }

    @Test
    public void aScriptRunsAsAProgram() throws IOException {
        Path script = file("hello", """
                        #!/usr/bin/env scheme
                        (import (scheme base) (scheme write))
                        (display "hello")
                        """);
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (Context context = SchemeMain.newContext(List.of()).out(out).build()) {
            context.eval(Source.newBuilder(SCHEME, script.toFile()).build());
        }
        assertEquals("hello", out.toString(StandardCharsets.UTF_8));
    }

    @Test
    public void anErrorAfterTheLineIsLocatedOnItsOwnLine() throws IOException {
        Path script = file("broken", "#!/usr/bin/env scheme\n(import (scheme base))\n  (car 1)\n");
        try (Context context = SchemeMain.newContext(List.of()).out(new ByteArrayOutputStream()).build()) {
            PolyglotException e = assertThrows(PolyglotException.class, () -> context.eval(Source.newBuilder(SCHEME, script.toFile()).build()));
            assertTrue(e.getMessage(), e.isGuestException());
            List<String> frames = new ArrayList<>();
            for (PolyglotException.StackFrame frame : e.getPolyglotStackTrace()) {
                if (frame.isGuestFrame() && frame.getSourceLocation() != null) {
                    frames.add(frame.getSourceLocation().getSource().getName() + ":" + frame.getSourceLocation().getStartLine() + ":" + frame.getSourceLocation().getStartColumn());
                }
            }
            assertTrue(frames.toString(), frames.contains("broken:3:3"));
            // A syntax error too, and the reader's: a second #! line is an unknown directive.
            Path bad = file("bad", "#! /usr/bin/env scheme\n(import (scheme base))\n(if)\n");
            e = assertThrows(PolyglotException.class, () -> context.eval(Source.newBuilder(SCHEME, bad.toFile()).build()));
            assertTrue(e.getMessage(), e.isSyntaxError());
            assertEquals(e.getMessage(), 3, e.getSourceLocation().getStartLine());
            Path unknown = file("unknown", "#!/usr/bin/env scheme\n(import (scheme base))\n#!/usr/bin/env scheme\n");
            e = assertThrows(PolyglotException.class, () -> context.eval(Source.newBuilder(SCHEME, unknown.toFile()).build()));
            assertTrue(e.getMessage(), e.isSyntaxError() && e.getMessage().contains("unknown directive"));
            assertEquals(e.getMessage(), 3, e.getSourceLocation().getStartLine());
        }
    }

    @Test
    public void loadAndLibrariesSkipItToo() throws IOException {
        Path loaded = file("loaded.scm", "#!/usr/bin/env scheme\n(define loaded-x 42)\n");
        file("lib/script.sld", """
                        #! /usr/bin/env scheme
                        (define-library (lib script)
                          (import (scheme base))
                          (export from-library)
                          (include "script-body.scm"))
                        """);
        file("lib/script-body.scm", "#!/usr/bin/env scheme\n(define from-library 'included)\n");
        String quoted = "\"" + loaded.toString().replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
        assertEquals("42 included", run("""
                        (import (scheme base) (scheme write) (scheme eval) (scheme load) (scheme repl) (lib script))
                        (load %s)
                        (display (eval 'loaded-x (interaction-environment)))
                        (display " ")
                        (display from-library)""".formatted(quoted)));
    }

    @Test
    public void aFoldCaseFirstLineStillFolds() {
        assertEquals("abc", run("#!fold-case\n(IMPORT (SCHEME BASE) (SCHEME WRITE))\n(DISPLAY 'ABC)"));
    }
}
