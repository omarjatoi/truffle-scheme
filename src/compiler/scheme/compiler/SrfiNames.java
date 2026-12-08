package scheme.compiler;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.source.Source;

import scheme.reader.Syntax;
import scheme.runtime.SchemeLogs;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SPair;
import scheme.runtime.value.SString;
import scheme.runtime.value.SSymbol;
import scheme.runtime.value.SymbolTable;

/**
 * The SRFIs' library names (design.md D21, "Library names" and "The infrastructure's choices"):
 * every final SRFI's class and mnemonic names, from the SRFI project's {@code names.scm}, which
 * {@link Libraries} reads the first time a library name starts with {@code srfi}. It rewrites each
 * alias of a SRFI to its canonical name {@code (srfi N)}, and says why a {@code (srfi ...)} name
 * that nothing has is no library.
 */
final class SrfiNames {

    /** The table's file, among the SRFI project's resources. */
    static final String TABLE = "names.scm";

    /** SRFI 261 reserves {@code :N} for the SRFIs below it (D21). */
    private static final long COLON_LIMIT = 261;

    /** A final SRFI: its class (a, b, c, d or threads), its mnemonic names, and why it is no library. */
    private record Entry(long number, String kind, List<String> names, String reason) {
    }

    private final Map<Long, Entry> byNumber = new HashMap<>();
    /** Each mnemonic name's SRFIs: one for a name that is an alias, more for a shared name. */
    private final Map<String, List<Long>> byName = new HashMap<>();
    private final SymbolTable symbols;

    @TruffleBoundary
    SrfiNames(Source table, SymbolTable symbols) {
        this.symbols = symbols;
        long start = System.nanoTime();
        for (Object form : Expander.readForms(table, symbols, false)) {
            Object rest = Syntax.toDatum(form);
            if (!(rest instanceof SPair p) || !(p.car instanceof Long number) || !(p.cdr instanceof SPair q) || !(q.car instanceof SSymbol kind)) {
                throw new IllegalStateException("bad entry in the SRFI name table: " + rest);
            }
            List<String> names = new ArrayList<>();
            String reason = null;
            for (rest = q.cdr; rest instanceof SPair r; rest = r.cdr) {
                if (r.car instanceof SString s) {
                    reason = s.toString();
                } else {
                    names.add(r.car.toString());
                }
            }
            byNumber.put(number, new Entry(number, kind.toString(), List.copyOf(names), reason));
            for (String name : names) {
                byName.putIfAbsent(name, new ArrayList<>());
                byName.get(name).add(number);
            }
        }
        if (SchemeLogs.on(SchemeLogs.LIBRARY)) {
            SchemeLogs.LIBRARY.fine("read the SRFI name table, " + table.getName() + ", " + byNumber.size() + " SRFIs, in " + SchemeLogs.millisSince(start));
        }
    }

    /**
     * The canonical name of the SRFI library {@code (srfi part ...)} names, {@code (srfi N)}, if it
     * is an alias: {@code (srfi N name)}, {@code (srfi :N)}, {@code (srfi :N name)}, {@code (srfi
     * srfi-N)}, {@code (srfi name-N)} or {@code (srfi name)} for a name one SRFI has; else null.
     */
    @TruffleBoundary
    Object canonical(List<Object> parts) {
        Long n = number(parts);
        return n == null ? null : new SPair(symbols.intern("srfi"), new SPair(n, SConstant.EMPTY_LIST));
    }

    private Long number(List<Object> parts) {
        if (parts.size() == 2 && parts.get(0) instanceof Long n && parts.get(1) instanceof SSymbol name) {
            return has(n, name.toString()) ? n : null;
        }
        if (parts.isEmpty() || parts.size() > 2 || !(parts.get(0) instanceof SSymbol first)) {
            return null;
        }
        String s = first.toString();
        Long colon = s.startsWith(":") ? digits(s.substring(1)) : null;
        if (colon != null && colon < COLON_LIMIT && byNumber.containsKey(colon)) {
            return parts.size() == 1 || has(colon, parts.get(1).toString()) ? colon : null;
        }
        if (parts.size() == 2) {
            return null;
        }
        int hyphen = s.lastIndexOf('-');
        Long n = hyphen < 0 ? null : digits(s.substring(hyphen + 1));
        if (n != null && (s.substring(0, hyphen).equals("srfi") ? byNumber.containsKey(n) : has(n, s.substring(0, hyphen)))) {
            return n;
        }
        List<Long> numbers = byName.get(s);
        return numbers != null && numbers.size() == 1 ? numbers.get(0) : null;
    }

    private boolean has(long n, String name) {
        Entry entry = byNumber.get(n);
        return entry != null && entry.names().contains(name);
    }

    /** The number these digits write (without a sign or leading zeros), or null. */
    private static Long digits(String s) {
        if (s.isEmpty() || s.length() > 9 || (s.length() > 1 && s.charAt(0) == '0')) {
            return null;
        }
        for (int i = 0; i < s.length(); i++) {
            if (s.charAt(i) < '0' || s.charAt(i) > '9') {
                return null;
            }
        }
        return Long.parseLong(s);
    }

    /**
     * Why the canonical {@code (srfi part ...)} is no library, when nothing has it: a shared name's
     * candidates, a SRFI that has no library (not applicable, or R7RS's syntax), one that waits for
     * threads, a number that is no final SRFI, or a final SRFI without a library yet. Null if none
     * of these says more than "library not found".
     */
    @TruffleBoundary
    String whyNot(List<Object> parts) {
        if (parts.size() == 1 && parts.get(0) instanceof SSymbol name && byName.containsKey(name.toString())) {
            StringBuilder candidates = new StringBuilder();
            for (long n : byName.get(name.toString())) {
                candidates.append(candidates.isEmpty() ? "" : ", ").append("(srfi ").append(n).append(' ').append(name).append(')');
            }
            return "more than one SRFI is named " + name + ", so name one of them: " + candidates;
        }
        if (parts.isEmpty() || !(parts.get(0) instanceof Long n)) {
            return null;
        }
        Entry entry = byNumber.get(n);
        if (entry == null) {
            return "there is no final SRFI " + n;
        }
        if (entry.reason() != null) {
            return "SRFI " + n + (entry.kind().equals("d") ? " is not applicable (" : " has no such library (") + entry.reason() + ")";
        }
        if (entry.kind().equals("threads")) {
            return "SRFI " + n + " is not provided: it waits for threads, which this Scheme doesn't have yet";
        }
        return parts.size() == 1 ? "SRFI " + n + " is not provided yet" : null;
    }
}
