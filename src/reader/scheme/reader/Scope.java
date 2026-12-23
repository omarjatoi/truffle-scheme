package scheme.reader;

import java.util.concurrent.atomic.AtomicLong;

/** A scope (Flatt 2016, design.md D3): an identity with an order, for {@link ScopeSet}. */
public final class Scope implements Comparable<Scope> {

    private static final AtomicLong NEXT = new AtomicLong();

    final long id = NEXT.incrementAndGet();

    /** Whether a macro use made it, to mark what its template introduced. */
    private final boolean introduction;

    /** Whether top-level bindings may be kept at it: {@link #bindings}. */
    private final boolean keepsBindings;

    /**
     * The top-level bindings whose newest scope this is, and for a top-level scope its unit's
     * namespace: the expander's (design.md D3, "Where top-level bindings are kept"), null if there are none.
     * Only an identifier that has this scope can refer to them, so they are garbage with it.
     */
    public Object bindings;

    /** The set of this scope alone, which every trie holding it shares as a leaf ({@link ScopeSet}). */
    final ScopeSet singleton;

    /** A scope of a lexical binding form, which only expansion-time tables bind identifiers with. */
    public Scope() {
        this(false, false);
    }

    private Scope(boolean introduction, boolean keepsBindings) {
        this.introduction = introduction;
        this.keepsBindings = keepsBindings;
        this.singleton = new ScopeSet.Leaf(this);
    }

    /**
     * A fresh scope for one macro use: identifiers that have it were introduced by the macro's
     * template, not written by its user. Code the user wrote can't refer to a variable such an
     * identifier binds, so the debugger leaves it out (plan.md M6-05).
     */
    public static Scope introduction() {
        return new Scope(true, true);
    }

    /** A fresh scope of a top level: a program's or a library's own, or a splicing form's there. */
    public static Scope topLevel() {
        return new Scope(false, true);
    }

    public boolean isIntroduction() {
        return introduction;
    }

    /**
     * Whether top-level bindings may be kept at this scope ({@link #bindings}): a top level's, or a
     * macro use's, whose template may define something there.
     */
    public boolean keepsBindings() {
        return keepsBindings;
    }

    @Override
    public int compareTo(Scope other) {
        return Long.compare(id, other.id);
    }

    @Override
    public String toString() {
        return "scope" + id;
    }
}
