package scheme.compiler;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.reader.Scope;
import scheme.reader.ScopeSet;
import scheme.runtime.GlobalCell;
import scheme.runtime.GlobalEnvironment;
import scheme.runtime.value.SSymbol;

/**
 * Bindings (Flatt 2016): for each symbol, the scope sets it is bound with and what each binding is.
 * One instance per context holds the top-level bindings of every library and of the interaction
 * environment (imports, definitions, macros), each under that unit's own top-level scope; it
 * persists from one program to the next.
 *
 * <p>A binding is a {@link CoreForm}, a lexical {@link Ast.Var}, a {@link Macro}, a
 * {@link SyntaxParameter}, an {@link AuxiliarySyntax}, or a {@link GlobalCell}. Core forms are bindings like any other, exported by (r7rs %primitives)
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

    record Entry(ScopeSet scopes, Object binding) {
    }

    // Insertion order, so the prelude image written from them is the same on every build (it caches).
    private final Map<SSymbol, List<Entry>> entries = new LinkedHashMap<>();
    /** Each library's and the interaction environment's top-level scope, and its namespace. */
    private final Map<Scope, GlobalEnvironment> namespaces = new LinkedHashMap<>();

    /** The interaction environment's namespace, the one where core forms are found by name (D15). */
    private GlobalEnvironment interaction;
    /** The auxiliary syntax of each name but R7RS's, made on first use (SRFI 206). */
    private final Map<SSymbol, AuxiliarySyntax> auxiliaries = new HashMap<>();

    void registerNamespace(Scope scope, GlobalEnvironment namespace) {
        namespaces.put(scope, namespace);
    }

    void registerInteraction(Scope scope, GlobalEnvironment namespace) {
        registerNamespace(scope, namespace);
        interaction = namespace;
    }

    boolean isInteraction(GlobalEnvironment namespace) {
        return namespace == interaction;
    }

    /** The namespace of the first top-level scope among {@code scopes}, or null. */
    GlobalEnvironment namespaceOf(ScopeSet scopes) {
        for (Scope scope : scopes.scopes()) {
            GlobalEnvironment namespace = namespaces.get(scope);
            if (namespace != null) {
                return namespace;
            }
        }
        return null;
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
        List<Entry> list = entries.get(name);
        if (list == null) {
            list = new ArrayList<>(1);
            entries.put(name, list);
        }
        for (int i = 0; i < list.size(); i++) {
            if (list.get(i).scopes().equals(scopes)) {
                return list.set(i, new Entry(scopes, binding)).binding();
            }
        }
        list.add(new Entry(scopes, binding));
        return null;
    }

    /** Removes the symbol's binding with exactly these scopes, if any. */
    @TruffleBoundary
    void unbind(SSymbol name, ScopeSet scopes) {
        List<Entry> list = entries.get(name);
        if (list != null) {
            list.removeIf(entry -> entry.scopes().equals(scopes));
        }
    }

    /** The symbol's binding with exactly these scopes, or null. */
    @TruffleBoundary
    Object bindingWith(SSymbol name, ScopeSet scopes) {
        for (Entry entry : candidates(name)) {
            if (entry.scopes().equals(scopes)) {
                return entry.binding();
            }
        }
        return null;
    }

    /** Every symbol's bindings, for {@link PreludeImage}. */
    Map<SSymbol, List<Entry>> entries() {
        return entries;
    }

    /** Every top-level scope and its namespace, for {@link PreludeImage}. */
    Map<Scope, GlobalEnvironment> namespaces() {
        return namespaces;
    }

    /** Adds a binding that {@link PreludeImage} saved, after the symbol's others, without looking for one to replace. */
    void restore(SSymbol name, ScopeSet scopes, Object binding) {
        List<Entry> list = entries.get(name);
        if (list == null) {
            list = new ArrayList<>(1);
            entries.put(name, list);
        }
        list.add(new Entry(scopes, binding));
    }

    /** Every binding of the symbol, or an empty list. */
    List<Entry> candidates(SSymbol name) {
        List<Entry> list = entries.get(name);
        return list == null ? List.of() : list;
    }
}
