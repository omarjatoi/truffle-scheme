package scheme.compiler;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.compiler.Bindings.Entry;
import scheme.reader.Scope;
import scheme.reader.ScopeSet;
import scheme.runtime.GlobalCell;
import scheme.runtime.GlobalEnvironment;
import scheme.runtime.value.SSymbol;

/**
 * The top-level bindings of a context (design.md D3): every library's, program's and the interaction
 * environment's imports, definitions and macros, each under that unit's own top-level scope. They
 * persist from one program to the next, and each is kept at the newest of its scopes that keeps
 * bindings ({@link Scope#bindings}), as Racket's expander keeps them, not in a table of the
 * context's: a finished program's go with the last of its code and syntax, and a lookup sees only
 * those its identifier's scopes have, however many programs ran before (design.md D15).
 *
 * <p>A binding is a {@link CoreForm}, a lexical {@link Ast.Var}, a {@link Macro}, a
 * {@link SyntaxParameter}, an {@link AuxiliarySyntax}, or a {@link GlobalCell}. Core forms are
 * bindings like any other, exported by (r7rs %primitives)
 * (design.md D15). An identifier bound to nothing is the cell of that name in the namespace of its
 * top-level scope ({@link #namespaceOf}); only in the {@link #interaction} environment is it first a
 * core form if its name is one.
 */
public final class SyntacticEnvironment {

    record Macro(Transformer transformer) {
    }

    /**
     * A syntax parameter (SRFI 139, design.md D3): a keyword that expands as a macro with its
     * current transformer, which {@code syntax-parameterize} adjusts for its body's expansion
     * ({@link Expander}), and is otherwise {@link #defaultMacro}. The binding is this object, by
     * identity, whatever the transformer.
     */
    static final class SyntaxParameter {
        final Macro defaultMacro;

        SyntaxParameter(Macro defaultMacro) {
            this.defaultMacro = defaultMacro;
        }
    }

    /**
     * SRFI 206's auxiliary syntax of a name (design.md D3, "Auxiliary syntax keywords"): a keyword
     * that is a syntax error wherever it is expanded, but where {@code syntax-parameterize} adjusts
     * it, and that a macro's literal matches. One per name in a context ({@link #auxiliary}), so
     * every keyword {@code define-auxiliary-syntax} binds to a name is the same binding.
     */
    static final class AuxiliarySyntax {
        final SSymbol name;

        AuxiliarySyntax(SSymbol name) {
            this.name = name;
        }

        @Override
        public String toString() {
            return "auxiliary syntax " + name;
        }
    }

    /** What a scope keeps ({@link Scope#bindings}): bindings, and a unit's namespace at its top-level scope. */
    static final class ScopeBindings extends Bindings {
        /** null at a scope that isn't a unit's top-level scope. */
        GlobalEnvironment namespace;
    }

    /** The bindings with no scope that keeps bindings, which only tests make. */
    private final Bindings unscoped = new Bindings();
    /** The interaction environment's namespace, the one where core forms are found by name (D15). */
    private GlobalEnvironment interaction;
    /** The auxiliary syntax of each name but R7RS's, made on first use (SRFI 206). */
    private final Map<SSymbol, AuxiliarySyntax> auxiliaries = new HashMap<>();

    static void registerNamespace(Scope scope, GlobalEnvironment namespace) {
        at(scope).namespace = namespace;
    }

    void registerInteraction(Scope scope, GlobalEnvironment namespace) {
        registerNamespace(scope, namespace);
        interaction = namespace;
    }

    boolean isInteraction(GlobalEnvironment namespace) {
        return namespace == interaction;
    }

    /** The namespace of the first top-level scope among {@code scopes}, or null. */
    static GlobalEnvironment namespaceOf(ScopeSet scopes) {
        for (Scope scope : scopes.bindingScopes()) {
            if (scope.bindings instanceof ScopeBindings kept && kept.namespace != null) {
                return kept.namespace;
            }
        }
        return null;
    }

    /** What the scope keeps, empty at first. */
    static ScopeBindings at(Scope scope) {
        if (scope.bindings == null) {
            scope.bindings = new ScopeBindings();
        }
        return (ScopeBindings) scope.bindings;
    }

    /**
     * The auxiliary syntax named {@code name} (SRFI 206, design.md D3): R7RS's core form of that name
     * for {@code else}, {@code =>}, {@code ...}, {@code _}, {@code unquote} and
     * {@code unquote-splicing}, else this context's one {@link AuxiliarySyntax} of the name.
     */
    @TruffleBoundary
    Object auxiliary(SSymbol name) {
        CoreForm form = CoreForm.auxiliary(name.toString());
        return form != null ? form : auxiliaries.computeIfAbsent(name, AuxiliarySyntax::new);
    }

    /** Defines a top-level macro with a Java transformer (for tests). */
    @TruffleBoundary
    public void defineSyntax(SSymbol name, Transformer transformer) {
        bind(name, ScopeSet.EMPTY, new Macro(transformer));
    }

    /**
     * Binds the symbol with exactly these scopes, replacing a binding with the same scopes: the
     * binding it replaced, or null.
     */
    @TruffleBoundary
    Object bind(SSymbol name, ScopeSet scopes, Object binding) {
        return keptAt(scopes).bind(name, scopes, binding);
    }

    /** The symbol's binding with exactly these scopes, or null. */
    @TruffleBoundary
    Object bindingWith(SSymbol name, ScopeSet scopes) {
        for (Entry entry : keptAt(scopes).candidates(name)) {
            if (entry.scopes().equals(scopes)) {
                return entry.binding();
            }
        }
        return null;
    }

    /** Where bindings with these scopes are kept: the newest scope that keeps any. */
    private Bindings keptAt(ScopeSet scopes) {
        List<Scope> keepers = scopes.bindingScopes();
        return keepers.isEmpty() ? unscoped : at(keepers.get(keepers.size() - 1));
    }

    /**
     * Every binding of the symbol that an identifier with these scopes may refer to: those kept at
     * one of them, since a binding's scopes are all among those of an identifier that refers to it.
     */
    List<Entry> candidates(SSymbol name, ScopeSet scopes) {
        List<Entry> found = unscoped.candidates(name);
        boolean copied = false;
        for (Scope scope : scopes.bindingScopes()) {
            if (!(scope.bindings instanceof ScopeBindings kept)) {
                continue;
            }
            List<Entry> more = kept.candidates(name);
            if (found.isEmpty()) {
                found = more;
            } else if (!more.isEmpty()) {
                if (!copied) {
                    found = new ArrayList<>(found);
                    copied = true;
                }
                found.addAll(more);
            }
        }
        return found;
    }
}
