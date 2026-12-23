package scheme.compiler;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.source.Source;
import com.oracle.truffle.api.source.SourceSection;

import scheme.compiler.Ast.Expr;
import scheme.compiler.Ast.Lambda;
import scheme.compiler.Ast.Var;
import scheme.compiler.Bindings.Entry;
import scheme.compiler.SyntacticEnvironment.AuxiliarySyntax;
import scheme.compiler.SyntacticEnvironment.Macro;
import scheme.compiler.SyntacticEnvironment.SyntaxParameter;
import scheme.reader.Reader;
import scheme.reader.Scope;
import scheme.reader.ScopeSet;
import scheme.reader.Syntax;
import scheme.runtime.GlobalCell;
import scheme.runtime.GlobalEnvironment;
import scheme.runtime.SchemeError;
import scheme.runtime.SchemeLanguage;
import scheme.runtime.value.LiteralPair;
import scheme.runtime.value.SString;
import scheme.runtime.printer.Printer;
import scheme.runtime.value.SConstant;
import scheme.runtime.value.SErrorObject;
import scheme.runtime.value.SPair;
import scheme.runtime.value.SSymbol;
import scheme.runtime.value.SVector;
import scheme.runtime.value.SymbolTable;

/**
 * The sets-of-scopes expander (Flatt 2016, design.md D3). It expands syntax objects (from
 * {@link Reader#readSyntax()}) into the core AST: it expands macro uses, resolves every identifier
 * to its binding, turns bodies with internal definitions into {@code letrec*}, and records what
 * closure and assignment conversion need (D2): each lambda's free variables, and which variables
 * are assigned or captured.
 *
 * <p>Hygiene: {@code lambda}, {@code letrec*}, {@code let-syntax}, {@code letrec-syntax} and each
 * body add a fresh scope to the forms they bind in. A macro use flips a fresh introduction scope on
 * the use before calling its transformer and on the result after, so only what the transformer made
 * up keeps it. A macro use in a body also gets a use-site scope, which definitions in that body
 * drop from the identifiers they bind. An identifier refers to the binding of its symbol whose
 * scopes are the largest subset of its own; with none, it is a global variable of its unit, or in
 * the interaction environment a core form if its name is one (design.md D15). A top-level
 * definition of an identifier that a macro introduced binds a fresh cell, visible only with the
 * identifier's scopes (D16).
 *
 * <p>Syntax parameters (SRFI 139, design.md D3): a keyword bound to a {@link SyntaxParameter}
 * expands with its current transformer, which a {@code syntax-parameterize} sets for the extent of
 * its body's expansion, in {@link #parameterized}, and puts back when the body is done. Auxiliary
 * syntax (SRFI 206, {@link AuxiliarySyntax} and R7RS's) is a syntax parameter too, whose default is
 * a syntax error.
 *
 * <p>SRFI 188's splicing forms, in a body or at the top level, splice their forms there with a
 * fresh scope that the definitions among them drop, as a use-site scope; SRFI 212's {@code alias}
 * binds an identifier to the binding another resolves to (design.md D3).
 *
 * <p>SRFI 147's {@code define-syntax}, {@code let-syntax} and {@code letrec-syntax} reduce their
 * transformer spec first: its macro uses are expanded until it is a {@code syntax-rules}, a keyword
 * (bound to the same binding) or a {@code (begin definition ... spec)}, whose definitions are
 * spliced as a body's or the top level's ({@link SyntaxDefinition}, design.md D3).
 *
 * <p>No Java recursion proportional to nesting depth (AGENTS.md rule 4): a work loop drives frames,
 * one per form being expanded, and macro uses expand in a loop.
 */
public final class Expander {

    private final SymbolTable symbols;
    /** The namespace that top-level definitions of this unit (a program or library body) go in. */
    private final GlobalEnvironment namespace;
    /** This unit's top-level scope, on every form of it; null for {@link #show}. */
    private final Scope topScope;
    /** null for {@link #show}, which has no libraries. */
    private final Libraries libraries;
    /** Where {@code include} finds files; null for {@link #show}. */
    private final SourceDir dir;
    /** Persistent top-level bindings. */
    private final SyntacticEnvironment top;
    /** Lexical bindings of this expansion: each one's scopes include a fresh binding scope. */
    private final Bindings local = new Bindings();
    private final Map<SSymbol, CoreForm> core = new HashMap<>();
    private final SSymbol callWithPrompt;
    private final SSymbol ellipsis;
    private final SSymbol underscore;
    /** The name of the variable an expression before a definition in a body binds (D14). */
    private final SSymbol anonymous;
    /** The innermost syntax object with a source position seen so far, for errors. */
    private Syntax current;
    /** Whether top-level definitions and imports are errors: {@code eval} in an immutable environment. */
    private boolean immutableTop;
    /**
     * Whether each top-level form's values are written as it completes: REPL input (an interactive
     * source, design.md D17, plan.md M7-07).
     */
    private boolean writeValues;
    /**
     * Whether {@code set!} of this unit's own top-level variables is an error: code a debugger
     * evaluates in a frame of an isolated program, which was compiled as a closed unit
     * ({@link EscapeAnalysis}) on the assumption that only its own code assigns them (M7-07).
     */
    private boolean frozenTop;
    /** The scopes of an identifier written at this unit's top level, not introduced by a macro. */
    private final ScopeSet unitScopes;
    /** The cells this unit's top-level definitions bind. */
    private final Set<GlobalCell> defined = new HashSet<>();
    /**
     * Each syntax parameter's current transformer, where a {@code syntax-parameterize} whose body
     * is being expanded set one (design.md D3, "Syntax parameters"); else its default. Keyed by the
     * binding: a {@link SyntaxParameter} or auxiliary syntax ({@link #isParameter}).
     */
    private final Map<Object, Macro> parameterized = new IdentityHashMap<>();

    Expander(SymbolTable symbols, GlobalEnvironment namespace, SyntacticEnvironment top, Scope topScope, Libraries libraries, SourceDir dir) {
        this.symbols = symbols;
        this.namespace = namespace;
        this.top = top;
        this.topScope = topScope;
        this.unitScopes = topScope == null ? ScopeSet.EMPTY : ScopeSet.EMPTY.add(topScope);
        this.libraries = libraries;
        this.dir = dir;
        for (CoreForm form : CoreForm.values()) {
            core.put(symbols.intern(form.keyword), form);
        }
        this.callWithPrompt = symbols.intern("%call-with-prompt");
        this.ellipsis = symbols.intern("...");
        this.underscore = symbols.intern("_");
        this.anonymous = symbols.intern("%expression");
    }

    /** The namespace this unit's top-level definitions go in. */
    GlobalEnvironment namespace() {
        return namespace;
    }

    /** This unit's top-level scope. */
    Scope topScope() {
        return topScope;
    }

    /**
     * For tests: the core AST of a program as text, each local variable renamed to
     * {@code name.N} in order of first appearance.
     */
    @TruffleBoundary
    public static String show(SymbolTable symbols, GlobalEnvironment globals, SyntacticEnvironment top, String program) {
        return show(symbols, globals, top, program, false);
    }

    /** {@link #show(SymbolTable, GlobalEnvironment, SyntacticEnvironment, String)}, as a closed unit or not (M5-04, {@link EscapeAnalysis}). */
    @TruffleBoundary
    public static String show(SymbolTable symbols, GlobalEnvironment globals, SyntacticEnvironment top, String program, boolean closed) {
        return show(symbols, globals, top, program, closed, false);
    }

    /**
     * {@link #show(SymbolTable, GlobalEnvironment, SyntacticEnvironment, String, boolean)}, and with
     * {@code boxes}, each boxed variable's name ending with {@code !} (design.md D2, M5-05).
     */
    @TruffleBoundary
    public static String show(SymbolTable symbols, GlobalEnvironment globals, SyntacticEnvironment top, String program, boolean closed, boolean boxes) {
        List<Object> forms = readForms(Source.newBuilder(SchemeLanguage.ID, program, "show.scm").build(), symbols, false);
        return AstPrinter.print(new Expander(symbols, globals, top, null, null, null).expandProgram(forms, closed).body, boxes);
    }

    // ------------------------------------------------------------------------------------------
    // Identifiers and bindings

    static boolean isIdentifier(Object o) {
        return o instanceof SSymbol || o instanceof Syntax s && s.datum instanceof SSymbol;
    }

    static SSymbol symbol(Object id) {
        return (SSymbol) (id instanceof Syntax s ? s.datum : id);
    }

    static ScopeSet scopes(Object id) {
        return id instanceof Syntax s ? s.scopes : ScopeSet.EMPTY;
    }

    /**
     * What the identifier refers to: a {@link CoreForm}, {@link Var}, {@link Macro},
     * {@link SyntaxParameter}, {@link AuxiliarySyntax} or {@link GlobalCell}.
     */
    @TruffleBoundary
    private Object resolve(Object id) {
        SSymbol name = symbol(id);
        ScopeSet scopes = scopes(id);
        Entry best = null;
        boolean ambiguous = false;
        for (List<Entry> candidates : List.of(local.candidates(name), top.candidates(name, scopes))) {
            for (Entry entry : candidates) {
                if (!entry.scopes().isSubsetOf(scopes)) {
                    continue;
                }
                if (best == null || entry.scopes().size() > best.scopes().size()) {
                    best = entry;
                    ambiguous = false;
                } else if (entry.scopes().size() == best.scopes().size()) {
                    ambiguous = true;
                }
            }
        }
        if (ambiguous) {
            throw syntax("ambiguous identifier", id);
        }
        if (best != null) {
            return best.binding();
        }
        GlobalEnvironment ns = namespaceOf(id);
        // Core forms by name only in the interaction environment (and in show, which has no units).
        CoreForm form = topScope == null || top.isInteraction(ns) ? core.get(name) : null;
        return form != null ? form : ns.cell(name);
    }

    /** The namespace an unbound identifier's variable lives in: that of its top-level scope. */
    private GlobalEnvironment namespaceOf(Object id) {
        ScopeSet scopes = scopes(id);
        if (topScope != null && scopes.contains(topScope)) {
            return namespace;
        }
        GlobalEnvironment other = SyntacticEnvironment.namespaceOf(scopes);
        return other != null ? other : namespace;
    }

    /** What an identifier written at this unit's top level refers to (a library's exports). */
    Object resolveTopLevel(Object id) {
        return resolve(topScope == null ? id : Syntax.addScope(id, topScope));
    }

    /**
     * {@code free-identifier=?}: whether two identifiers refer to the same binding, for transformers
     * (a syntax-rules literal's match). R7RS §4.3.2: also "the two identifiers are equal and both
     * have no lexical binding", though each resolves to its own unit's variable of the name.
     */
    @TruffleBoundary
    public boolean freeIdentifierEquals(Object a, Object b) {
        Object x = resolve(a);
        Object y = resolve(b);
        return x == y || symbol(a) == symbol(b) && hasNoBinding(a, x) && hasNoBinding(b, y);
    }

    /**
     * Whether the identifier, which resolves to {@code binding}, has no binding: no import,
     * definition or keyword binds it, so it is its unit's variable of that name, which nothing
     * defines (a definition at the top level binds the cell itself, not always an entry: its unit's
     * {@link #defines} it, or another unit, already run, gave it a value).
     */
    private boolean hasNoBinding(Object id, Object binding) {
        if (!(binding instanceof GlobalCell cell) || cell.valueOrNull() != null || defined.contains(cell)) {
            return false;
        }
        SSymbol name = symbol(id);
        ScopeSet scopes = scopes(id);
        for (List<Entry> candidates : List.of(local.candidates(name), top.candidates(name, scopes))) {
            for (Entry entry : candidates) {
                if (entry.scopes().isSubsetOf(scopes)) {
                    return false;
                }
            }
        }
        return true;
    }

    /**
     * Whether the identifier is bound lexically (a variable or a local macro), so that it is not
     * {@code free-identifier=?} to a top-level or library binding of the same name.
     */
    boolean isLexicallyBound(Object id) {
        Object binding = resolve(id);
        return binding instanceof Var || binding instanceof Macro || binding instanceof SyntaxParameter;
    }

    /**
     * The macro a keyword bound to {@code binding} expands with: the macro, or a syntax parameter's
     * current transformer (design.md D3); null for any other binding.
     */
    private Macro macroOf(Object binding) {
        if (binding instanceof Macro m) {
            return m;
        }
        if (binding instanceof SyntaxParameter p) {
            Macro adjusted = parameterized.get(p);
            return adjusted != null ? adjusted : p.defaultMacro;
        }
        if (isAuxiliary(binding)) {
            // Its default is a syntax error, which expanding it as a core form or an
            // AuxiliarySyntax gives (SRFI 206).
            return parameterized.get(binding);
        }
        return null;
    }

    /** Whether the binding is auxiliary syntax (SRFI 206): an {@link AuxiliarySyntax} or R7RS's. */
    private static boolean isAuxiliary(Object binding) {
        return binding instanceof AuxiliarySyntax || binding instanceof CoreForm c && c.isAuxiliary();
    }

    /** Whether {@code syntax-parameterize} can adjust the binding: a syntax parameter, or auxiliary syntax (SRFI 206). */
    private static boolean isParameter(Object binding) {
        return binding instanceof SyntaxParameter || isAuxiliary(binding);
    }

    /** The binding of the form's head identifier, or null if it isn't a list headed by one. */
    private Object headBinding(Object form) {
        return Syntax.e(form) instanceof SPair p && isIdentifier(p.car) ? resolve(p.car) : null;
    }

    /** Expands one macro use (Flatt 2016): flip a fresh introduction scope on the use and on the result. */
    @TruffleBoundary
    private Object expandMacro(Macro macro, Object form, Scope useSite) {
        if (macro.transformer() == null) {
            throw syntax("letrec-syntax keyword used before its transformer is defined", form);
        }
        Scope intro = Scope.introduction();
        ScopeSet adds = useSite == null ? ScopeSet.EMPTY : ScopeSet.EMPTY.add(useSite);
        Object input = Syntax.adjust(form, adds, ScopeSet.EMPTY.add(intro));
        Object result = Syntax.flipScope(macro.transformer().transform(input, this), intro);
        if (result instanceof Syntax s && s.source == null && form instanceof Syntax f && f.source != null) {
            result = s.withSource(f.source);
        }
        enter(result);
        return result;
    }

    /** A {@code define-syntax}, {@code let-syntax} or {@code letrec-syntax} right-hand side, as a macro. */
    private Macro transformer(Object spec) {
        if (isIdentifier(spec) && macroOf(resolve(spec)) instanceof Macro m) {
            if (m.transformer() == null) {
                throw syntax("letrec-syntax keyword used before its transformer is defined", spec);
            }
            return m;
        }
        if (headBinding(spec) == CoreForm.SYNTAX_RULES) {
            return new Macro(new SyntaxRules(spec, this, ellipsis, underscore));
        }
        throw syntax("not a transformer", spec);
    }

    // ------------------------------------------------------------------------------------------
    // Errors and forms

    private void enter(Object form) {
        if (form instanceof Syntax s && s.source != null) {
            current = s;
        }
    }

    /**
     * A syntax error about {@code form}, located at it (or at the innermost form with a location):
     * {@code syntax error: <message>}, the form the irritant (design.md D8, "Messages").
     */
    SchemeError syntaxError(String message, Object form) {
        return syntax(message, form);
    }

    @TruffleBoundary
    private SchemeError syntax(String message, Object form) {
        Syntax at = form instanceof Syntax s && s.source != null ? s : current;
        return SchemeError.syntax("syntax error: " + message, Syntax.toDatum(form), at == null ? null : at.source, false);
    }

    /**
     * {@code (syntax-error message irritant ...)} (R7RS §4.3.3): a syntax error with this message
     * and irritants (as data), at the form's location. It carries them as an error object too, so
     * that inside {@code eval} or {@code load} it is raised with them (R7RS §6.12).
     */
    @TruffleBoundary
    private SchemeError syntaxErrorForm(List<Object> f, Object form) {
        if (f.size() < 2 || !(Syntax.toDatum(f.get(1)) instanceof SString message)) {
            return syntax("syntax-error needs a message string", form);
        }
        Object irritants = SConstant.EMPTY_LIST;
        for (int i = f.size() - 1; i >= 2; i--) {
            irritants = new SPair(Syntax.toDatum(f.get(i)), irritants);
        }
        Syntax at = form instanceof Syntax s && s.source != null ? s : current;
        return SchemeError.syntax(at == null ? null : at.source, new SErrorObject(message, irritants, SErrorObject.Kind.OTHER));
    }

    /** The elements of a proper list (syntax objects stay wrapped), or a syntax error. */
    @TruffleBoundary
    List<Object> list(Object form) {
        List<Object> items = new ArrayList<>();
        Object rest = Syntax.e(form);
        while (rest instanceof SPair p) {
            items.add(p.car);
            rest = Syntax.e(p.cdr);
        }
        if (rest != SConstant.EMPTY_LIST) {
            throw syntax("not a proper list", form);
        }
        return items;
    }

    private static List<Object> addScope(List<Object> forms, Scope scope) {
        List<Object> result = new ArrayList<>(forms.size());
        for (Object form : forms) {
            result.add(scoped(form, scope));
        }
        return result;
    }

    private static Object scoped(Object form, Scope scope) {
        return scoped(form, ScopeSet.EMPTY.add(scope));
    }

    private static List<Object> scoped(List<Object> forms, ScopeSet adds) {
        List<Object> result = new ArrayList<>(forms.size());
        for (Object form : forms) {
            result.add(scoped(form, adds));
        }
        return result;
    }

    /** The form with the scopes added: syntax, or one of SRFI 147's records, whose syntax gets them. */
    private static Object scoped(Object form, ScopeSet adds) {
        if (form instanceof SyntaxDefinition d) {
            return new SyntaxDefinition(d.id() == null ? null : Syntax.adjust(d.id(), adds, ScopeSet.EMPTY), Syntax.adjust(d.spec(), adds, ScopeSet.EMPTY), d.form(), d.slots(),
                            d.index());
        }
        if (form instanceof SyntaxBody b) {
            return new SyntaxBody(scoped(b.keywords(), adds), b.bindings(), scoped(b.body(), adds), b.form());
        }
        if (form instanceof Placeholders p) {
            return new Placeholders(scoped(p.keywords(), adds));
        }
        return Syntax.adjust(form, adds, ScopeSet.EMPTY);
    }

    /** Binding identifiers already bound in one binding form, to reject duplicates. */
    private final class Binder {
        final List<Object> bound = new ArrayList<>();
        /** The group of definitions of a body each of {@link #bound} is in (D14, "Groups of definitions"). */
        final List<Integer> groups = new ArrayList<>();
        /** The group of definitions now bound, in a body: 0 elsewhere. */
        int group;
        /**
         * In a body, each binding this made in {@link #local}: {name, scopes, the binding it replaced
         * or null}, so a group's can be taken back. Null elsewhere.
         */
        List<Object[]> journal;
        /** What the identifiers are bound to, by identity: a body's macros get use-site scopes. */
        final Set<Object> bindings = Collections.newSetFromMap(new IdentityHashMap<>());

        /**
         * Checks that the identifier is one, and isn't bound here already: in a body, if an earlier
         * group bound it, {@link Redefinition}.
         */
        SSymbol check(Object id, Object form, String what) {
            if (!isIdentifier(id)) {
                throw syntax("invalid " + what + " " + Printer.print(Syntax.toDatum(id), Printer.Mode.WRITE), form);
            }
            for (int i = 0; i < bound.size(); i++) {
                Object other = bound.get(i);
                if (symbol(other) == symbol(id) && scopes(other).equals(scopes(id))) {
                    if (groups.get(i) < group) {
                        throw new Redefinition();
                    }
                    throw syntax("duplicate " + what + " " + symbol(id), form);
                }
            }
            return symbol(id);
        }

        /** Checks the identifier, and counts it as bound here. */
        void add(Object id, Object form, String what) {
            check(id, form, what);
            bound.add(id);
            groups.add(group);
        }

        /** Binds the symbol with exactly these scopes in {@link #local}, noting it in the journal. */
        void bindLocal(SSymbol name, ScopeSet scopes, Object binding) {
            Object replaced = local.bind(name, scopes, binding);
            if (journal != null) {
                journal.add(new Object[]{name, scopes, replaced});
            }
        }

        /** Takes back what was bound since {@link #bound} had {@code boundSize} and the journal {@code journalSize}. */
        void takeBack(int boundSize, int journalSize) {
            bound.subList(boundSize, bound.size()).clear();
            groups.subList(boundSize, groups.size()).clear();
            for (int i = journal.size() - 1; i >= journalSize; i--) {
                Object[] entry = journal.get(i);
                if (entry[2] == null) {
                    local.unbind((SSymbol) entry[0], (ScopeSet) entry[1]);
                } else {
                    local.bind((SSymbol) entry[0], (ScopeSet) entry[1], entry[2]);
                }
            }
            journal.subList(journalSize, journal.size()).clear();
        }

        /** Binds the identifier lexically, with exactly its scopes. */
        void bind(Object id, Object binding, Object form, String what) {
            alias(id, binding, form, what);
            if (binding instanceof Var v) {
                v.introduced = introduced(id);
                v.source = sourceOf(id);
            }
        }

        /** Binds the identifier lexically to a binding that may be another's, a variable's included (SRFI 212). */
        void alias(Object id, Object binding, Object form, String what) {
            add(id, form, what);
            bindLocal(symbol(id), scopes(id), binding);
            bindings.add(binding);
        }

        /**
         * A use-site scope for a use, in the body this binds in, of a keyword bound to
         * {@code binding}: a fresh scope if this binds it, else null. As Racket's expander adds
         * one (Flatt 2016): only a macro defined in the same definition context can need it.
         */
        Scope useSite(Object binding) {
            return bindings.contains(binding) ? new Scope() : null;
        }
    }

    /**
     * A body's definition of an identifier an earlier group of definitions of the body defined: its
     * group starts a nested body (D14, "Groups of definitions"). Control flow, no stack trace.
     */
    private static final class Redefinition extends RuntimeException {
        private static final long serialVersionUID = 1L;

        Redefinition() {
            super(null, null, false, false);
        }
    }

    /** Whether a macro's template introduced the identifier (its user didn't write it). */
    private static boolean introduced(Object id) {
        return scopes(id).hasIntroduction();
    }

    /**
     * The name a procedure bound to {@code v} gets for its frames (design.md D13, "Scopes, names"):
     * the variable's, unless a macro's template introduced it, which the user never wrote and a
     * frame's scope doesn't show ({@code do}'s {@code loop}); then null, and the procedure is
     * named by its location.
     */
    private static String frameName(Var v) {
        return v.introduced ? null : v.name.toString();
    }

    private Expr reference(Var v, Lambda lambda, Object id) {
        if (v.owner != lambda) {
            v.captured = true;
            for (Lambda l = lambda; l != v.owner; l = l.parent) {
                if (l == null) {
                    throw syntax("variable used outside its scope", id);
                }
                l.capture(v);
            }
        }
        return new Ast.LocalRef(v);
    }

    /** A lambda's formals and body, from {@code lambda} or {@code (define (name . formals) body ...)}. */
    private record LambdaSpec(Object formals, List<Object> body, Object form) {
    }

    /** A definition: the identifier it binds and its right-hand side (a form or a {@link LambdaSpec}). */
    private record Definition(Object id, Object value) {
    }

    /** (define id expr) or (define (id . formals) body ...). */
    private Definition parseDefine(Object form) {
        List<Object> f = list(form);
        if (f.size() >= 2 && isIdentifier(f.get(1))) {
            if (f.size() != 3) {
                throw syntax("define takes a variable and an expression", form);
            }
            return new Definition(f.get(1), f.get(2));
        }
        if (f.size() >= 3 && Syntax.e(f.get(1)) instanceof SPair p && isIdentifier(p.car)) {
            return new Definition(p.car, new LambdaSpec(p.cdr, f.subList(2, f.size()), form));
        }
        throw syntax("invalid define", form);
    }

    /** (alias identifier1 identifier2) (SRFI 212): {identifier1, identifier2}. */
    private Object[] parseAlias(Object form) {
        List<Object> f = list(form);
        if (f.size() != 3 || !isIdentifier(f.get(1)) || !isIdentifier(f.get(2))) {
            throw syntax(CoreForm.ALIAS.shown + " takes two identifiers", form);
        }
        return new Object[]{f.get(1), f.get(2)};
    }

    /**
     * (define-auxiliary-syntax keyword [name]) (SRFI 206): {keyword, the auxiliary syntax of the
     * name, the keyword's own without one}.
     */
    private Object[] parseAuxiliary(Object form) {
        List<Object> f = list(form);
        if (f.size() < 2 || f.size() > 3 || !isIdentifier(f.get(1)) || f.size() == 3 && !isIdentifier(f.get(2))) {
            throw syntax(CoreForm.DEFINE_AUXILIARY_SYNTAX.shown + " takes a keyword and, optionally, a name", form);
        }
        return new Object[]{f.get(1), top.auxiliary(symbol(f.get(f.size() - 1)))};
    }

    /** The identifier without these scopes: a definition's in a body drops its use-site and splicing scopes. */
    private static Object without(Object id, ScopeSet dropped) {
        return id instanceof Syntax s ? s.withScopes(s.scopes.minus(dropped)) : id;
    }

    /**
     * SRFI 212: "it is an error for a definition to define an identifier whose binding has to be
     * known in order to determine the meaning of any preceding definition that belongs to the same
     * group". Once a body's or unit's definitions are all found, each {identifier2, binding, form}
     * alias's identifier2 must still resolve to what it aliased.
     */
    private void checkAliases(List<Object[]> aliases) {
        for (Object[] alias : aliases) {
            if (resolve(alias[0]) != alias[1]) {
                throw syntax(CoreForm.ALIAS.shown + " of " + symbol(alias[0]) + ", which a later definition binds", alias[2]);
            }
        }
    }

    /** (define-syntax keyword spec), or define-syntax-parameter: {keyword, spec}. */
    private Object[] parseDefineSyntax(Object form, CoreForm c) {
        List<Object> f = list(form);
        if (f.size() != 3 || !isIdentifier(f.get(1))) {
            throw syntax(c.shown + " takes a keyword and a transformer", form);
        }
        return new Object[]{f.get(1), f.get(2)};
    }

    // ------------------------------------------------------------------------------------------
    // Custom macro transformers (SRFI 147, design.md D3)

    /**
     * A keyword to bind to a transformer spec once the spec is reduced, in a body's or the top
     * level's first pass: SRFI 147's {@code define-syntax}, or a binding of its {@code let-syntax} or
     * {@code letrec-syntax}. With {@code slots}, a {@code let-syntax}'s: the binding goes in
     * {@code slots[index]}, for its {@link SyntaxBody} to bind, instead of binding {@code id}.
     */
    private record SyntaxDefinition(Object id, Object spec, Object form, Object[] slots, int index) {
    }

    /**
     * SRFI 147's {@code let-syntax}'s or {@code letrec-syntax}'s own body, an expression of the
     * body their transformer specs' definitions go in: {@code let-syntax}'s binds its keywords to
     * {@code bindings} with a fresh scope first.
     */
    private record SyntaxBody(List<Object> keywords, Object[] bindings, List<Object> body, Object form) {
    }

    /**
     * A body's forms not yet taken, {@code forms} from {@code start}, each to get {@code adds} when
     * taken: so a nested group's body adds its scope to the rest of the body without copying it.
     */
    private record Rest(List<Object> forms, int start, ScopeSet adds) {
    }

    /**
     * The rest of a body from a group of definitions that defines again what an earlier group
     * defined, the body's last expression: a body of its own, nested in the earlier groups' scope
     * (SRFI 251's T, design.md D14 "Groups of definitions"). {@code taken}: its forms the outer body
     * took, with the outer body's scope, then {@code rest}; {@code useSites}: the outer body's
     * use-site and splicing scopes, which its definitions drop too.
     */
    private record GroupBody(List<Object> taken, Rest rest, ScopeSet useSites, Object where) {
    }

    /** SRFI 147's {@code letrec-syntax}'s keywords, bound to placeholders before any spec is reduced. */
    private record Placeholders(List<Object> keywords) {
    }

    /** (define-syntax keyword spec) of SRFI 147, as a {@link SyntaxDefinition}. */
    private SyntaxDefinition parseCustomDefineSyntax(Object form) {
        Object[] def = parseDefineSyntax(form, CoreForm.CUSTOM_DEFINE_SYNTAX);
        return new SyntaxDefinition(def[0], def[1], form, null, 0);
    }

    /** The macro a transformer spec's head keyword is bound to, if the spec is a macro use. */
    private Macro specMacro(Object spec) {
        return macroOf(headBinding(spec));
    }

    /**
     * A reduced spec {@code (begin definition ... spec)}: its definitions, then the definition of
     * the keyword to its last spec, to splice where {@code def} was; null for any other spec.
     */
    private List<Object> spliceSpec(Object spec, SyntaxDefinition def) {
        if (headBinding(spec) != CoreForm.BEGIN) {
            return null;
        }
        List<Object> f = list(spec);
        if (f.size() < 2) {
            throw syntax("a transformer spec's begin needs a transformer spec after its definitions", spec);
        }
        List<Object> forms = new ArrayList<>(f.subList(1, f.size() - 1));
        forms.add(new SyntaxDefinition(def.id(), f.get(f.size() - 1), def.form(), def.slots(), def.index()));
        return forms;
    }

    /**
     * What a reduced transformer spec binds its keyword to (SRFI 147): a macro for a
     * {@code syntax-rules}, or a keyword's binding, whatever its kind; anything else is a syntax
     * error.
     */
    private Object keywordBinding(Object spec) {
        Object head = headBinding(spec);
        if (head == CoreForm.SYNTAX_RULES) {
            return new Macro(new SyntaxRules(spec, this, ellipsis, underscore));
        }
        if (head == CoreForm.SYNTAX_ERROR) {
            throw syntaxErrorForm(list(spec), spec);
        }
        if (isIdentifier(spec)) {
            Object binding = resolve(spec);
            if (binding instanceof Macro m && m.transformer() == null) {
                throw syntax("letrec-syntax keyword used before its transformer is defined", spec);
            }
            if (binding instanceof Macro || binding instanceof SyntaxParameter || binding instanceof AuxiliarySyntax || binding instanceof CoreForm) {
                return binding;
            }
        }
        throw syntax("not a transformer", spec);
    }

    /**
     * (let-syntax ((keyword spec) ...) body ...) and letrec-syntax of SRFI 147: a body for their
     * specs' definitions. let-syntax's reduces each spec, between the form's outer scope and its
     * keywords', and its {@link SyntaxBody} binds the keywords; letrec-syntax's binds each keyword
     * to a placeholder, then defines it in turn, then has its body.
     */
    private Frame customLetSyntax(List<Object> f, Object form, Lambda lambda, CoreForm c) {
        if (f.size() < 3) {
            throw syntax(c.shown + " needs bindings and a body", form);
        }
        Binder binder = new Binder();
        List<Object> keywords = new ArrayList<>();
        List<Object> specs = new ArrayList<>();
        for (Object binding : list(f.get(1))) {
            List<Object> b = list(binding);
            if (b.size() != 2 || !isIdentifier(b.get(0))) {
                throw syntax("invalid syntax binding", binding);
            }
            binder.add(b.get(0), form, "keyword");
            keywords.add(b.get(0));
            specs.add(b.get(1));
        }
        List<Object> body = f.subList(2, f.size());
        List<Object> items = new ArrayList<>();
        if (c == CoreForm.CUSTOM_LETREC_SYNTAX) {
            items.add(new Placeholders(keywords));
            for (int i = 0; i < keywords.size(); i++) {
                items.add(new SyntaxDefinition(keywords.get(i), specs.get(i), form, null, 0));
            }
            items.add(new SyntaxBody(List.of(), null, body, form));
        } else {
            Object[] bindings = new Object[keywords.size()];
            for (int i = 0; i < keywords.size(); i++) {
                items.add(new SyntaxDefinition(null, specs.get(i), form, bindings, i));
            }
            items.add(new SyntaxBody(keywords, bindings, body, form));
        }
        return new BodyFrame(items, lambda, form);
    }

    // ------------------------------------------------------------------------------------------
    // The work loop

    private static final Object DONE = new Object();

    /** A form to expand in a lambda. {@code name} names a lambda (from its definition). */
    private record Expand(Object form, Lambda lambda, String name) {
    }

    private abstract static class Frame {
        /** The source of the form this frame expands, for its result (design.md D13). */
        SourceSection source;

        /** An {@link Expand}, a {@link Frame} to run, or {@link #DONE}. */
        abstract Object next();

        abstract void accept(Expr e);

        abstract Expr finish();
    }

    private Expr run(Frame root) {
        Deque<Frame> stack = new ArrayDeque<>();
        stack.push(root);
        Expr delivered = null;
        while (true) {
            Frame frame = stack.peek();
            if (delivered != null) {
                frame.accept(delivered);
                delivered = null;
            }
            Object step = frame.next();
            if (step == DONE) {
                stack.pop();
                Expr e = frame.finish();
                if (e.source == null) {
                    e.source = frame.source;
                }
                if (stack.isEmpty()) {
                    return e;
                }
                delivered = e;
            } else if (step instanceof Frame f) {
                stack.push(f);
            } else {
                Expand expand = (Expand) step;
                SourceSection source = sourceOf(expand.form());
                Object result = expand(expand);
                if (result instanceof Frame f) {
                    if (f.source == null) {
                        f.source = source;
                    }
                    stack.push(f);
                } else {
                    Expr e = (Expr) result;
                    if (e.source == null) {
                        e.source = source;
                        e.introduced = source != null && introduced(expand.form());
                    }
                    delivered = e;
                }
            }
        }
    }

    /** The source section of a form to expand, if it has one. */
    private static SourceSection sourceOf(Object form) {
        if (form instanceof Syntax s) {
            return s.source;
        }
        if (form instanceof LambdaSpec spec && spec.form() instanceof Syntax s) {
            return s.source;
        }
        return null;
    }

    /**
     * Expands a program or library body, adding this unit's top-level scope to its forms.
     * {@code closed}: no other unit can assign this unit's globals ({@link EscapeAnalysis}).
     */
    Lambda expandProgram(List<Object> forms, boolean closed) {
        Lambda program = new Lambda(null, true);
        return analyzed((Lambda) run(new ProgramFrame(topScope == null ? forms : addScope(forms, topScope), program)), closed);
    }

    /**
     * Expands REPL input (an interactive source, design.md D17) like {@link #expandProgram}, but
     * each top-level form writes its values when it completes ({@code %repl-write}): a form that
     * a top-level {@code begin} splices counts as one, whose values are its last form's, and a
     * definition writes nothing.
     */
    Lambda expandInteractive(List<Object> forms) {
        writeValues = true;
        return expandProgram(forms, false);
    }

    /**
     * Computes the unit's closure conversion facts (M5-05, {@link Closures}), then turns its
     * escape-only call/cc calls into %call/ec calls (M5-04), then contifies the loops that only
     * their non-tail calls of those calls' k kept from being contified (M9-05).
     */
    private Lambda analyzed(Lambda unit, boolean closed) {
        Set<GlobalCell> callers = Set.of(primitive("apply"), primitive("call-with-values"));
        Closures.analyze(unit, callers);
        Set<GlobalCell> callCC = Set.of(primitive("call/cc"), primitive("call-with-current-continuation"));
        Set<Var> escapes = EscapeAnalysis.rewrite(unit, closed, callCC, primitive("%call/ec"));
        if (!escapes.isEmpty()) {
            Closures.contifyEscapes(unit, callers, escapes);
        }
        return unit;
    }

    /** Whether program text starts with an import declaration, which makes it a program (R7RS §5.1, design.md D15). */
    static boolean isProgram(List<Object> forms) {
        return !forms.isEmpty() && isImportDeclaration(forms.get(0));
    }

    /** {@code (import ...)}, recognized by name: before a program's imports, nothing is bound. */
    private static boolean isImportDeclaration(Object form) {
        return Syntax.e(form) instanceof SPair p && isIdentifier(p.car) && symbol(p.car).toString().equals("import");
    }

    /**
     * Expands a program (R7RS §5.1, design.md D15) at this unit's top level, which is its own: its
     * leading import declarations give it every binding it sees besides its own definitions.
     */
    Lambda expandIsolatedProgram(List<Object> forms) {
        List<Object> scoped = addScope(forms, topScope);
        int start = 0;
        while (start < scoped.size() && isImportDeclaration(scoped.get(start))) {
            enter(scoped.get(start));
            importAll(scoped.get(start));
            start++;
        }
        // Closed: nothing outside an isolated program can name its globals (D15).
        return analyzed((Lambda) run(new ProgramFrame(scoped.subList(start, scoped.size()), new Lambda(null, true))), true);
    }

    /**
     * Expands {@code eval}'s datum (R7RS §6.12) at this unit's top level into a procedure of no
     * arguments whose body is in tail position, so {@code eval} can tail-call it (design.md D6). In
     * an immutable environment, definitions and imports are errors.
     */
    Lambda expandEval(Object datum, boolean mutable) {
        checkNotCircular(datum);
        immutableTop = !mutable;
        Lambda thunk = new Lambda(null, false);
        thunk.name = "eval";
        return analyzed((Lambda) run(new ProgramFrame(List.of(Syntax.addScope(datum, topScope)), thunk)), false);
    }

    /**
     * Expands the forms of a file for {@code load} (R7RS §6.13.1) at this unit's top level, like
     * {@link #expandEval} but for every form: one procedure of no arguments, whose last form is in
     * tail position, so {@code load} can tail-call it (design.md D6).
     */
    Lambda expandLoad(List<Object> forms, boolean mutable) {
        immutableTop = !mutable;
        Lambda thunk = new Lambda(null, false);
        thunk.name = "load";
        return analyzed((Lambda) run(new ProgramFrame(addScope(forms, topScope), thunk)), false);
    }

    /**
     * Expands code a debugger evaluates in a suspended frame (plan.md M6-05) at this unit's top
     * level: {@code (lambda (name ...) form ...)}, whose parameters are the frame's variables. A
     * parameter with {@code boxed} set gets its variable's Box as its argument and uses it as its own
     * ({@link Ast.Var#preboxed}), so {@code set!} writes the frame's variable; {@code set!} of any other
     * parameter would write only a copy, so it is a syntax error.
     */
    Lambda expandInFrame(List<Object> forms, List<SSymbol> names, boolean[] boxed, boolean frozen) {
        frozenTop = frozen;
        Object formals = SConstant.EMPTY_LIST;
        for (int i = names.size() - 1; i >= 0; i--) {
            formals = new SPair(Syntax.addScope(names.get(i), topScope), formals);
        }
        Object form = forms.isEmpty() ? formals : forms.get(0);
        Lambda fn = (Lambda) run(new LambdaFrame(formals, addScope(forms, topScope), null, "<eval>", form));
        for (int i = 0; i < fn.params.size(); i++) {
            Var v = fn.params.get(i);
            v.preboxed = boxed[i];
            if (v.assigned && !v.preboxed) {
                throw syntax("set! of a variable that the program never assigns, which the debugger can't change", names.get(i));
            }
        }
        return analyzed(fn, false);
    }

    // ------------------------------------------------------------------------------------------
    // begin, include, cond-expand and import at the top level and in bodies

    /** The forms that a begin, include or cond-expand splices in place of itself, or null for other forms. */
    private List<Object> splice(Object binding, Object form) {
        if (binding == CoreForm.BEGIN) {
            List<Object> f = list(form);
            return f.subList(1, f.size());
        } else if (binding == CoreForm.INCLUDE || binding == CoreForm.INCLUDE_CI) {
            return include(form, binding == CoreForm.INCLUDE_CI);
        } else if (binding == CoreForm.COND_EXPAND) {
            return condExpand(form);
        }
        return null;
    }

    /** (import set ...): binds each import set's names under this unit's top-level scope. */
    private void importAll(Object form) {
        if (libraries == null) {
            return;
        }
        if (topScope == null) {
            throw syntax("import needs a top level", form);
        }
        List<Object> f = list(form);
        for (Object set : f.subList(1, f.size())) {
            for (Map.Entry<SSymbol, Object> e : libraries.importSet(set, this).entrySet()) {
                bindImport(e.getKey(), e.getValue(), set);
            }
        }
    }

    /**
     * Binds an imported name at this unit's top level. R7RS §5.2: "In a program or library
     * declaration, it is an error to import the same identifier more than once with different
     * bindings ... However, a REPL should permit these actions": a syntax error, except in the
     * interaction environment, where the last import wins (design.md D18).
     */
    void bindImport(SSymbol name, Object binding, Object set) {
        ScopeSet scopes = ScopeSet.EMPTY.add(topScope);
        if (!top.isInteraction(namespace)) {
            Object old = top.bindingWith(name, scopes);
            if (old != null && old != binding) {
                throw syntax("imports " + name + (old instanceof GlobalCell c && namespace.owns(c) ? ", which it defines" : " twice, with different bindings"), set);
            }
        }
        top.bind(name, scopes, binding);
    }

    /** Whether a top-level definition of this unit binds the cell (a library's exports, R7RS §5.6.1). */
    boolean defines(GlobalCell cell) {
        return defined.contains(cell);
    }

    /**
     * (include file ...) and include-ci: every form of each file, in order, with the scopes of the
     * include form, so they mean what they would have meant written in its place.
     */
    List<Object> include(Object form, boolean foldCase) {
        List<Object> f = list(form);
        List<Object> forms = new ArrayList<>();
        ScopeSet scopes = scopes(form);
        for (Object name : f.subList(1, f.size())) {
            if (!(Syntax.e(name) instanceof SString file)) {
                throw syntax("include takes file names", form);
            }
            for (Object read : readFile(file.toString(), foldCase, form)) {
                forms.add(Syntax.adjust(read, scopes, ScopeSet.EMPTY));
            }
        }
        return forms;
    }

    /**
     * Every form in a file, as syntax. R7RS §4.1.7 leaves the search to the implementation: the
     * file is looked for next to the file the include form is in, then in {@link #dir} (the
     * program's or library's directory), then in each directory of the library path ({@code -I}),
     * since some libraries include files relative to the library root.
     */
    List<Object> readFile(String name, boolean foldCase, Object form) {
        Source source = null;
        if (dir != null) {
            if (form instanceof Syntax s && s.source != null && s.source.getSource().getPath() != null) {
                source = dir.dirOf(s.source.getSource()).find(name);
            }
            if (source == null) {
                source = dir.find(name);
            }
        }
        if (source == null && libraries != null) {
            source = libraries.findOnPath(name);
        }
        if (source == null) {
            throw syntax("cannot find file " + name, form);
        }
        return readForms(source, symbols, foldCase);
    }

    /**
     * Every form in program text, as syntax. A read error here is a syntax error, and an incomplete
     * one if the text ended inside a datum (design.md D13); {@code read} at run time raises read
     * errors instead.
     */
    @TruffleBoundary
    static List<Object> readForms(Source source, SymbolTable symbols, boolean foldCase) {
        Reader reader = Reader.forSource(source, symbols, true);
        reader.setFoldCase(foldCase);
        List<Object> forms = new ArrayList<>();
        try {
            for (Object datum = reader.readSyntax(); datum != SConstant.EOF; datum = reader.readSyntax()) {
                if (reader.lastDatumMayBeCircular()) {
                    checkNotCircular(datum);
                }
                forms.add(datum);
            }
        } catch (SchemeError e) {
            if (e.isSyntaxError()) {
                throw e;
            }
            // Where the token the reader failed on starts: its line and column (design.md D8).
            SourceSection at = source.hasCharacters() && reader.errorIndex() <= source.getLength() ? source.createSection(reader.errorIndex(), 0) : null;
            throw SchemeError.syntax("syntax error: " + reader.errorText(), null, at, reader.ranIntoEnd());
        }
        return forms;
    }

    /**
     * A syntax error if {@code form}'s code is circular (R7RS §2.4, {@link CircularCode}): expanding
     * it would never end.
     */
    @TruffleBoundary
    private static void checkNotCircular(Object form) {
        Object cycle = CircularCode.find(form);
        if (cycle != null) {
            Syntax at = form instanceof Syntax s && s.source != null ? s : null;
            throw SchemeError.syntax("syntax error: circular structure in code (outside a literal)", Syntax.toDatum(cycle), at == null ? null : at.source, false);
        }
    }

    /** (cond-expand (requirement form ...) ... [(else form ...)]): the forms of the first clause that holds. */
    List<Object> condExpand(Object form) {
        List<Object> f = list(form);
        for (Object clause : f.subList(1, f.size())) {
            List<Object> c = list(clause);
            if (c.isEmpty()) {
                throw syntax("invalid cond-expand clause", clause);
            }
            Object requirement = c.get(0);
            if (isIdentifier(requirement) && symbol(requirement).toString().equals("else") || holds(requirement, form)) {
                return c.subList(1, c.size());
            }
        }
        return List.of();
    }

    /**
     * Whether a feature requirement holds: a feature identifier, {@code (library name)},
     * {@code (and ...)}, {@code (or ...)} or {@code (not req)}. Evaluated on an explicit stack
     * (rule 4): each frame is an and, or or not with the results of its operands so far.
     */
    private boolean holds(Object requirement, Object form) {
        Deque<Object[]> stack = new ArrayDeque<>();
        Object next = requirement;
        Boolean result = null;
        while (true) {
            if (next != null) {
                Object d = Syntax.toDatum(next);
                next = null;
                if (d instanceof SSymbol feature) {
                    result = Libraries.FEATURES.contains(feature.toString());
                } else if (d instanceof SPair p && p.car instanceof SSymbol op) {
                    List<Object> args = list(d);
                    switch (op.toString()) {
                        case "library":
                            if (args.size() != 2) {
                                throw syntax("invalid feature requirement", form);
                            }
                            result = libraries != null && libraries.exists(args.get(1));
                            break;
                        case "and":
                        case "or":
                        case "not":
                            if (op.toString().equals("not") && args.size() != 2) {
                                throw syntax("invalid feature requirement", form);
                            }
                            stack.push(new Object[]{op.toString(), args, 1});
                            break;
                        default:
                            throw syntax("invalid feature requirement", form);
                    }
                } else {
                    throw syntax("invalid feature requirement", form);
                }
            }
            if (result == null) {
                // A new and/or/not frame: evaluate its first operand, or finish it if it has none.
                Object[] frame = stack.peek();
                @SuppressWarnings("unchecked")
                List<Object> args = (List<Object>) frame[1];
                if (args.size() > 1) {
                    next = args.get(1);
                    frame[2] = 2;
                    continue;
                }
                stack.pop();
                result = frame[0].equals("and");
            }
            while (true) {
                Object[] frame = stack.peek();
                if (frame == null) {
                    return result;
                }
                String op = (String) frame[0];
                @SuppressWarnings("unchecked")
                List<Object> args = (List<Object>) frame[1];
                int index = (Integer) frame[2];
                if (op.equals("not")) {
                    stack.pop();
                    result = !result;
                } else if (op.equals("and") && !result || op.equals("or") && result || index >= args.size()) {
                    stack.pop();
                } else {
                    next = args.get(index);
                    frame[2] = index + 1;
                    result = null;
                    break;
                }
            }
        }
    }

    /** One step: an Expr for simple forms, or a Frame for compound ones. */
    private Object expand(Expand step) {
        Lambda lambda = step.lambda();
        if (step.form() instanceof Expr e) {
            return e;
        }
        if (step.form() instanceof PrimCall call) {
            List<Object> parts = new ArrayList<>(call.args.length + 1);
            parts.add(new Ast.GlobalRef(call.cell));
            parts.addAll(List.of(call.args));
            return new SeqLikeFrame(parts, lambda, SeqLikeFrame.CALL);
        }
        if (step.form() instanceof LambdaSpec spec) {
            return new LambdaFrame(spec.formals(), spec.body(), lambda, step.name(), spec.form());
        }
        if (step.form() instanceof GroupBody g) {
            return new BodyFrame(g, lambda, new Scope());
        }
        if (step.form() instanceof SyntaxBody b) {
            // let-syntax's keywords get the scope of the body, whose forms all get it.
            Scope inner = new Scope();
            for (int i = 0; i < b.keywords().size(); i++) {
                Object keyword = Syntax.addScope(b.keywords().get(i), inner);
                local.bind(symbol(keyword), scopes(keyword), b.bindings()[i]);
            }
            return new BodyFrame(b.body(), lambda, b.form(), inner);
        }
        Object form = step.form();
        while (true) {
            enter(form);
            Object d = Syntax.e(form);
            if (d instanceof SSymbol) {
                Object binding = resolve(form);
                Expr reference;
                if (binding instanceof Var v) {
                    reference = reference(v, lambda, form);
                } else if (binding instanceof GlobalCell cell) {
                    reference = new Ast.GlobalRef(cell);
                } else {
                    throw syntax("syntax keyword used as an expression", form);
                }
                return expanded(reference, form, step);
            }
            if (!(d instanceof SPair p)) {
                if (d == SConstant.EMPTY_LIST) {
                    throw syntax("() is not an expression", form);
                }
                return expanded(new Ast.Const(Syntax.toLiteral(form)), form, step);
            }
            Object binding = isIdentifier(p.car) ? resolve(p.car) : null;
            Macro m = macroOf(binding);
            if (m != null) {
                form = expandMacro(m, form, null);
            } else if (binding instanceof CoreForm c) {
                return expanded(coreForm(c, form, step), form, step);
            } else if (binding instanceof AuxiliarySyntax a) {
                throw syntax(a.name + " is auxiliary syntax, which only a macro's pattern can use", form);
            } else {
                return expanded(new SeqLikeFrame(list(form), lambda, SeqLikeFrame.CALL), form, step);
            }
        }
    }

    /**
     * {@code result}, the expansion of {@code step}'s form to {@code form}, located (design.md D13,
     * "Macros"). A macro use's expansion is located at the use ({@link #run}), unless it is as a
     * whole a form with a location of its own: code the use's user wrote ({@code (or x)} to
     * {@code x}, {@code do}'s step), located where it was written, which its errors and tools then
     * show; or a variable or constant of the macro's template, located there if the template is in
     * the use's file. A template's form from another file (a library's macro) stays at the use.
     */
    private static Object expanded(Object result, Object form, Expand step) {
        SourceSection own = sourceOf(form);
        if (form == step.form() || own == null) {
            return result;
        }
        boolean introduced = introduced(form);
        SourceSection use = sourceOf(step.form());
        if (introduced && use != null && !use.getSource().equals(own.getSource())) {
            return result;
        }
        if (result instanceof Expr e && e.source == null) {
            e.source = own;
            e.introduced = introduced;
        } else if (result instanceof Frame f && f.source == null) {
            f.source = own;
        }
        return result;
    }

    private Object coreForm(CoreForm c, Object form, Expand step) {
        Lambda lambda = step.lambda();
        List<Object> f = list(form);
        switch (c) {
            case QUOTE:
                if (f.size() != 2) {
                    throw syntax("quote takes one datum", form);
                }
                return new Ast.Const(Syntax.toLiteral(f.get(1)));
            case QUASIQUOTE:
                if (f.size() != 2) {
                    throw syntax("quasiquote takes one template", form);
                }
                return quasiquote(f.get(1), lambda);
            case UNQUOTE:
            case UNQUOTE_SPLICING:
                throw syntax(c.keyword + " outside quasiquote", form);
            case IF:
                if (f.size() != 3 && f.size() != 4) {
                    throw syntax("if takes 2 or 3 subforms", form);
                }
                return new SeqLikeFrame(f.subList(1, f.size()), lambda, SeqLikeFrame.IF);
            case SET:
                if (f.size() != 3 || !isIdentifier(f.get(1))) {
                    throw syntax("set! takes a variable and an expression", form);
                }
                Object binding = resolve(f.get(1));
                Expr target;
                if (binding instanceof Var v) {
                    target = reference(v, lambda, f.get(1));
                } else if (binding instanceof GlobalCell cell) {
                    // This unit's own variable (a fresh cell of a macro-introduced definition
                    // included), or one of the library whose macro introduced the identifier.
                    if (!namespace.owns(cell) && !namespaceOf(f.get(1)).owns(cell)) {
                        throw syntax("set! of an imported variable", form);
                    }
                    if (frozenTop && namespace.owns(cell)) {
                        throw syntax("set! of a program's variable, which the debugger can't change", f.get(1));
                    }
                    target = new Ast.GlobalRef(cell);
                } else {
                    throw syntax("set! of a syntax keyword", form);
                }
                return new SetFrame(target, f.get(2), lambda);
            case LAMBDA:
                if (f.size() < 3) {
                    throw syntax("lambda needs formals and a body", form);
                }
                return new LambdaFrame(f.get(1), f.subList(2, f.size()), lambda, step.name(), form);
            case BEGIN:
                if (f.size() < 2) {
                    throw syntax("begin needs at least one expression here", form);
                }
                return new SeqLikeFrame(f.subList(1, f.size()), lambda, SeqLikeFrame.SEQ);
            case LETREC_STAR:
                return letrec(f, form, lambda);
            case LET_SYNTAX:
            case LETREC_SYNTAX:
            case SPLICING_LET_SYNTAX:
            case SPLICING_LETREC_SYNTAX:
                // In an expression, the splicing forms are let-syntax and letrec-syntax (SRFI 188).
                return letSyntax(f, form, lambda, c);
            case PROMPT:
                return prompt(f, form, lambda);
            case SYNTAX_PARAMETERIZE:
                return parameterize(f, form, lambda);
            case CUSTOM_LET_SYNTAX:
            case CUSTOM_LETREC_SYNTAX:
                return customLetSyntax(f, form, lambda, c);
            case DEFINE:
            case DEFINE_SYNTAX:
            case CUSTOM_DEFINE_SYNTAX:
            case DEFINE_SYNTAX_PARAMETER:
            case ALIAS:
            case DEFINE_AUXILIARY_SYNTAX:
                throw syntax(c.shown + " is only allowed at the top level or in a body", form);
            case INCLUDE:
            case INCLUDE_CI:
            case COND_EXPAND: {
                List<Object> forms = c == CoreForm.COND_EXPAND ? condExpand(form) : include(form, c == CoreForm.INCLUDE_CI);
                if (forms.isEmpty()) {
                    return new Ast.Const(SConstant.UNSPECIFIED);
                }
                return new SeqLikeFrame(forms, lambda, SeqLikeFrame.SEQ);
            }
            case IMPORT:
            case DEFINE_LIBRARY:
                throw syntax(c.keyword + " is only allowed at the top level", form);
            case SYNTAX_RULES:
                throw syntax("syntax-rules is only allowed as a transformer", form);
            case SYNTAX_ERROR:
                throw syntaxErrorForm(f, form);
            case ELSE:
            case ARROW:
            case ELLIPSIS:
            case UNDERSCORE:
                throw syntax(c.keyword + " is auxiliary syntax, which only a macro's pattern can use", form);
            default:
                throw new IllegalStateException("unhandled core form " + c);
        }
    }

    // ------------------------------------------------------------------------------------------
    // Frames

    /** if, begin (as an expression), and procedure calls: expand every subform in order. */
    private static final class SeqLikeFrame extends Frame {
        static final int IF = 0;
        static final int SEQ = 1;
        static final int CALL = 2;

        /** Forms to expand, frames to run, or finished expressions. */
        final List<Object> forms;
        final Lambda lambda;
        final int kind;
        final List<Expr> done = new ArrayList<>();
        int index;

        SeqLikeFrame(List<Object> forms, Lambda lambda, int kind) {
            this.forms = forms;
            this.lambda = lambda;
            this.kind = kind;
        }

        @Override
        Object next() {
            if (index == forms.size()) {
                return DONE;
            }
            Object form = forms.get(index++);
            return form instanceof Frame ? form : new Expand(form, lambda, null);
        }

        @Override
        void accept(Expr e) {
            done.add(e);
        }

        @Override
        Expr finish() {
            return switch (kind) {
                case IF -> new Ast.If(done.get(0), done.get(1), done.size() == 3 ? done.get(2) : new Ast.Const(SConstant.UNSPECIFIED));
                case SEQ -> done.size() == 1 ? done.get(0) : new Ast.Seq(done);
                default -> call(done.get(0), done.subList(1, done.size()));
            };
        }

        /**
         * A call, or, for {@code let} and {@code or} (M5-05), the {@link Ast.Let} that a literal
         * lambda in operator position with as many arguments as parameters is. A named {@code let}'s
         * {@code ((letrec* ((tag lambda)) tag) arg ...)} becomes {@code (letrec* ((tag lambda)) (tag
         * arg ...))}: the arguments can't refer to tag, and the operator is evaluated first anyway.
         * {@link Closures} then makes the let's variables locals of the root that runs it.
         */
        private Expr call(Expr procedure, List<Expr> arguments) {
            if (procedure instanceof Lambda fn && fn.rest == null && fn.params.size() == arguments.size()) {
                return new Ast.Let(fn.params, arguments, fn.body);
            }
            if (procedure instanceof Ast.Letrec l && l.body instanceof Ast.LocalRef r && l.vars.contains(r.var)) {
                Ast.Call c = new Ast.Call(l.body, arguments);
                c.source = source;
                Ast.Letrec moved = new Ast.Letrec(l.vars, l.inits, c);
                moved.source = l.source;
                return moved;
            }
            return new Ast.Call(procedure, arguments);
        }
    }

    private static final class SetFrame extends Frame {
        final Expr target;
        final Object value;
        final Lambda lambda;
        boolean started;
        Expr result;

        SetFrame(Expr target, Object value, Lambda lambda) {
            this.target = target;
            this.value = value;
            this.lambda = lambda;
            if (target instanceof Ast.LocalRef ref) {
                ref.var.assigned = true;
            }
        }

        @Override
        Object next() {
            if (started) {
                return DONE;
            }
            started = true;
            return new Expand(value, lambda, null);
        }

        @Override
        void accept(Expr e) {
            result = e;
        }

        @Override
        Expr finish() {
            if (target instanceof Ast.LocalRef ref) {
                return new Ast.LocalSet(ref.var, result);
            }
            return new Ast.GlobalSet(((Ast.GlobalRef) target).cell, result, false);
        }
    }

    /** A lambda: a fresh scope on its formals and body. */
    private final class LambdaFrame extends Frame {
        final Lambda fn;
        final List<Object> body;
        boolean started;

        LambdaFrame(Object formals, List<Object> body, Lambda outer, String name, Object form) {
            this.fn = new Lambda(outer, false);
            this.fn.name = name;
            Scope scope = new Scope();
            this.body = addScope(body, scope);
            Binder binder = new Binder();
            Object rest = Syntax.addScope(formals, scope);
            while (Syntax.e(rest) instanceof SPair p) {
                fn.params.add(parameter(p.car, binder, form));
                rest = p.cdr;
            }
            if (Syntax.e(rest) != SConstant.EMPTY_LIST) {
                fn.rest = parameter(rest, binder, form);
            }
        }

        private Var parameter(Object id, Binder binder, Object form) {
            Var v = fn.bind(binder.check(id, form, "parameter"), false);
            binder.bind(id, v, form, "parameter");
            return v;
        }

        @Override
        Object next() {
            if (started) {
                return DONE;
            }
            started = true;
            return new BodyFrame(body, fn, null);
        }

        @Override
        void accept(Expr e) {
            fn.body = e;
        }

        @Override
        Expr finish() {
            return fn;
        }
    }

    /**
     * A body (R7RS §5.3.2, design.md D14): definitions and expressions in any order, ending with an
     * expression, as {@code letrec*} over the whole body. Each form's head is expanded first to
     * find the definitions, {@code begin}s splice, and {@code define-syntax} binds a macro for the
     * rest of the body. Then the right-hand sides and expressions are expanded in order. The forms
     * run in order: an expression before a definition is an anonymous binding.
     *
     * <p>A group of definitions (adjacent ones, SRFI 251) that defines again what an earlier group
     * defined, which an expression must separate, starts a body of its own, nested in this one's
     * scope (D14, "Groups of definitions"): what this group bound is taken back, and the group and
     * the rest of the body become a {@link GroupBody}, this body's last expression.
     */
    private final class BodyFrame extends Frame {
        final Lambda lambda;
        final List<Var> vars = new ArrayList<>();
        final List<Object> inits = new ArrayList<>();
        final List<String> names = new ArrayList<>();
        final List<Object> exprs = new ArrayList<>();
        final List<Expr> initExprs = new ArrayList<>();
        final List<Expr> bodyExprs = new ArrayList<>();
        int index;

        /** {@code where} is the form the body belongs to, for errors (null for a lambda's). */
        BodyFrame(List<Object> body, Lambda lambda, Object where) {
            this(body, lambda, where, new Scope());
        }

        /** A body whose forms get {@code scope}, a fresh scope. */
        BodyFrame(List<Object> body, Lambda lambda, Object where, Scope scope) {
            this(List.of(), new Rest(body, 0, ScopeSet.EMPTY.add(scope)), ScopeSet.EMPTY, lambda, where);
        }

        /** A group's nested body: its forms, those the outer body took and the rest, get {@code scope}, a fresh scope. */
        BodyFrame(GroupBody group, Lambda lambda, Scope scope) {
            this(addScope(group.taken(), scope), new Rest(group.rest().forms(), group.rest().start(), group.rest().adds().add(scope)), group.useSites(), lambda,
                            group.where());
        }

        /**
         * A body of the forms {@code taken}, with their scopes, then the {@code rest}; {@code outerUseSites}
         * the use-site and splicing scopes of an outer body this one is a group of.
         */
        private BodyFrame(List<Object> taken, Rest rest, ScopeSet outerUseSites, Lambda lambda, Object where) {
            this.lambda = lambda;
            Deque<Object> queue = new ArrayDeque<>(taken);
            List<Object> forms = rest.forms();
            int next = rest.start();
            // The use-site scopes of the macro uses here and the scopes of the splicing forms
            // here (SRFI 188), which the identifiers that definitions here bind drop.
            ScopeSet useSites = outerUseSites;
            Binder binder = new Binder();
            binder.journal = new ArrayList<>();
            List<Object[]> aliases = new ArrayList<>();
            // The group of definitions being bound (D14, "Groups of definitions"): its forms, and
            // what the body had when it started, to take it back.
            boolean inGroup = false;
            List<Object> group = new ArrayList<>();
            List<Object> exprsBefore = List.of();
            int varsBefore = 0;
            int boundBefore = 0;
            int journalBefore = 0;
            int aliasesBefore = 0;
            while (true) {
                Object form;
                if (!queue.isEmpty()) {
                    form = queue.pollFirst();
                } else if (next < forms.size()) {
                    form = scoped(forms.get(next++), rest.adds());
                } else {
                    break;
                }
                enter(form);
                Object binding = headBinding(form);
                for (Macro m = macroOf(binding); m != null; m = macroOf(binding)) {
                    Scope useSite = binder.useSite(binding);
                    if (useSite != null) {
                        useSites = useSites.add(useSite);
                    }
                    form = expandMacro(m, form, useSite);
                    binding = headBinding(form);
                }
                List<Object> spliced = splice(binding, form);
                if (spliced == null && (binding == CoreForm.SPLICING_LET_SYNTAX || binding == CoreForm.SPLICING_LETREC_SYNTAX)) {
                    Scope splicing = new Scope();
                    useSites = useSites.add(splicing);
                    spliced = splicing((CoreForm) binding, form, splicing, binder.bindings);
                }
                if (spliced != null) {
                    for (int i = spliced.size() - 1; i >= 0; i--) {
                        queue.addFirst(spliced.get(i));
                    }
                    continue;
                }
                if (!isDefinition(form, binding)) {
                    inGroup = false;
                    exprs.add(form);
                    continue;
                }
                if (!inGroup) {
                    inGroup = true;
                    binder.group++;
                    group.clear();
                    exprsBefore = new ArrayList<>(exprs);
                    varsBefore = vars.size();
                    boundBefore = binder.bound.size();
                    journalBefore = binder.journal.size();
                    aliasesBefore = aliases.size();
                }
                group.add(form);
                try {
                    useSites = define(form, binding, binder, useSites, queue, group, aliases);
                } catch (Redefinition r) {
                    // Take back what the group bound, and nest it and the rest of the body.
                    List<Var> dropped = vars.subList(varsBefore, vars.size());
                    dropOwned(dropped);
                    dropped.clear();
                    inits.subList(varsBefore, inits.size()).clear();
                    names.subList(varsBefore, names.size()).clear();
                    exprs.clear();
                    exprs.addAll(exprsBefore);
                    binder.takeBack(boundBefore, journalBefore);
                    aliases.subList(aliasesBefore, aliases.size()).clear();
                    List<Object> nested = new ArrayList<>(group);
                    nested.addAll(queue);
                    exprs.add(new GroupBody(nested, new Rest(forms, next, rest.adds()), useSites, where));
                    break;
                }
            }
            checkAliases(aliases);
            if (exprs.isEmpty()) {
                throw syntax(vars.isEmpty() ? "a body needs at least one expression" : "a body needs at least one expression after its last definition",
                                where == null ? SConstant.EMPTY_LIST : where);
            }
        }

        /**
         * Takes the variables a group bound out of the lambda's: the last it bound, as only this body
         * binds variables in it while it finds its definitions, so from the end.
         */
        private void dropOwned(List<Var> dropped) {
            List<Var> owned = lambda.owned;
            for (int i = dropped.size() - 1; i >= 0; i--) {
                Var v = dropped.get(i);
                int at = owned.size() - 1;
                while (owned.get(at) != v) {
                    at--;
                }
                owned.remove(at);
            }
        }

        /** Whether the form, its head bound to {@code binding}, is a definition, of a variable or a keyword. */
        private boolean isDefinition(Object form, Object binding) {
            return form instanceof Placeholders || form instanceof SyntaxDefinition || binding == CoreForm.CUSTOM_DEFINE_SYNTAX || binding == CoreForm.DEFINE ||
                            binding == CoreForm.DEFINE_SYNTAX || binding == CoreForm.DEFINE_SYNTAX_PARAMETER || binding == CoreForm.ALIAS ||
                            binding == CoreForm.DEFINE_AUXILIARY_SYNTAX;
        }

        /**
         * Binds the definition, the last of {@code group}: or splices the definitions a SRFI 147
         * transformer spec has before it into {@code queue}, which then stand in the group for it.
         * The use-site scopes, with any reducing the spec added.
         */
        private ScopeSet define(Object form, Object binding, Binder binder, ScopeSet useSitesBefore, Deque<Object> queue, List<Object> group, List<Object[]> aliases) {
            ScopeSet useSites = useSitesBefore;
            if (form instanceof Placeholders p) {
                for (Object keyword : p.keywords()) {
                    binder.bindLocal(symbol(keyword), scopes(keyword), new Macro(null));
                }
            } else if (form instanceof SyntaxDefinition || binding == CoreForm.CUSTOM_DEFINE_SYNTAX) {
                SyntaxDefinition def = form instanceof SyntaxDefinition d ? d : parseCustomDefineSyntax(form);
                Object spec = def.spec();
                for (Macro m = specMacro(spec); m != null; m = specMacro(spec)) {
                    Scope useSite = binder.useSite(headBinding(spec));
                    if (useSite != null) {
                        useSites = useSites.add(useSite);
                    }
                    spec = expandMacro(m, spec, useSite);
                }
                List<Object> definitions = spliceSpec(spec, def);
                if (definitions != null) {
                    group.remove(group.size() - 1);
                    for (int i = definitions.size() - 1; i >= 0; i--) {
                        queue.addFirst(definitions.get(i));
                    }
                } else if (def.slots() != null) {
                    def.slots()[def.index()] = keywordBinding(spec);
                } else {
                    binder.bind(without(def.id(), useSites), keywordBinding(spec), def.form(), "definition of");
                }
            } else if (binding == CoreForm.DEFINE) {
                Definition def = parseDefine(form);
                Object id = without(def.id(), useSites);
                Var v = lambda.bind(binder.check(id, form, "definition of"), true);
                binder.bind(id, v, form, "definition of");
                bindExpressions();
                vars.add(v);
                inits.add(def.value());
                names.add(frameName(v));
            } else if (binding == CoreForm.DEFINE_SYNTAX) {
                Object[] def = parseDefineSyntax(form, CoreForm.DEFINE_SYNTAX);
                binder.bind(without(def[0], useSites), transformer(def[1]), form, "definition of");
            } else if (binding == CoreForm.DEFINE_SYNTAX_PARAMETER) {
                Object[] def = parseDefineSyntax(form, CoreForm.DEFINE_SYNTAX_PARAMETER);
                binder.bind(without(def[0], useSites), new SyntaxParameter(transformer(def[1])), form, "definition of");
            } else if (binding == CoreForm.ALIAS) {
                Object[] alias = parseAlias(form);
                Object aliased = resolve(alias[1]);
                binder.alias(without(alias[0], useSites), aliased, form, "definition of");
                aliases.add(new Object[]{alias[1], aliased, form});
            } else if (binding == CoreForm.DEFINE_AUXILIARY_SYNTAX) {
                Object[] def = parseAuxiliary(form);
                binder.bind(without(def[0], useSites), def[1], form, "definition of");
            }
            return useSites;
        }

        /** The expressions so far come before a definition: each becomes an anonymous binding (D14). */
        private void bindExpressions() {
            for (Object expr : exprs) {
                vars.add(lambda.bind(anonymous, false));
                inits.add(expr);
                names.add(null);
            }
            exprs.clear();
        }

        @Override
        Object next() {
            if (index < inits.size()) {
                int i = index++;
                return new Expand(inits.get(i), lambda, names.get(i));
            }
            int i = index++ - inits.size();
            return i < exprs.size() ? new Expand(exprs.get(i), lambda, null) : DONE;
        }

        @Override
        void accept(Expr e) {
            if (initExprs.size() < inits.size()) {
                initExprs.add(e);
            } else {
                bodyExprs.add(e);
            }
        }

        @Override
        Expr finish() {
            Expr body = bodyExprs.size() == 1 ? bodyExprs.get(0) : new Ast.Seq(bodyExprs);
            return vars.isEmpty() ? body : new Ast.Letrec(vars, initExprs, body);
        }
    }

    /** (letrec* ((var init) ...) body ...): a fresh scope on everything. */
    private Frame letrec(List<Object> f, Object form, Lambda lambda) {
        if (f.size() < 3) {
            throw syntax("letrec* needs bindings and a body", form);
        }
        Scope scope = new Scope();
        Binder binder = new Binder();
        List<Var> vars = new ArrayList<>();
        List<Object> inits = new ArrayList<>();
        for (Object binding : list(Syntax.addScope(f.get(1), scope))) {
            List<Object> b = list(binding);
            if (b.size() != 2) {
                throw syntax("invalid letrec* binding", binding);
            }
            Var v = lambda.bind(binder.check(b.get(0), form, "binding of"), true);
            binder.bind(b.get(0), v, form, "binding of");
            vars.add(v);
            inits.add(b.get(1));
        }
        List<Object> body = addScope(f.subList(2, f.size()), scope);
        return new Frame() {
            final List<Expr> initExprs = new ArrayList<>();
            Expr bodyExpr;
            int index;

            @Override
            Object next() {
                if (index < inits.size()) {
                    int i = index++;
                    return new Expand(inits.get(i), lambda, frameName(vars.get(i)));
                }
                if (index++ == inits.size()) {
                    return new BodyFrame(body, lambda, form);
                }
                return DONE;
            }

            @Override
            void accept(Expr e) {
                if (initExprs.size() < inits.size()) {
                    initExprs.add(e);
                } else {
                    bodyExpr = e;
                }
            }

            @Override
            Expr finish() {
                return new Ast.Letrec(vars, initExprs, bodyExpr);
            }
        };
    }

    /**
     * (let-syntax ((keyword spec) ...) body ...) and letrec-syntax: a fresh scope on the keywords and
     * body, and for letrec-syntax on the specs too. The body is a body (R7RS §4.3.1). SRFI 188's
     * splicing forms are these in an expression.
     */
    private Frame letSyntax(List<Object> f, Object form, Lambda lambda, CoreForm c) {
        if (f.size() < 3) {
            throw syntax(c.shown + " needs bindings and a body", form);
        }
        Scope scope = new Scope();
        bindKeywords(f.get(1), form, c == CoreForm.LETREC_SYNTAX || c == CoreForm.SPLICING_LETREC_SYNTAX, scope, null);
        return new BodyFrame(addScope(f.subList(2, f.size()), scope), lambda, form);
    }

    /**
     * (splicing-let-syntax ((keyword spec) ...) form ...) and splicing-letrec-syntax in a body or
     * at the top level (SRFI 188, design.md D3): binds the keywords as let-syntax does, with
     * {@code scope} (a {@linkplain Scope#topLevel() top level's} there, where a macro defined among
     * the forms may be used by other units), and returns the forms with the scope, to splice where
     * the form is, as begin's are. The caller adds the scope to those its definitions drop.
     */
    private List<Object> splicing(CoreForm c, Object form, Scope scope, Set<Object> bound) {
        List<Object> f = list(form);
        if (f.size() < 2) {
            throw syntax(c.shown + " needs bindings", form);
        }
        bindKeywords(f.get(1), form, c == CoreForm.SPLICING_LETREC_SYNTAX, scope, bound);
        return addScope(f.subList(2, f.size()), scope);
    }

    /**
     * Binds each (keyword spec) with {@code scope}; letrec-syntax's specs get the scope
     * too. Adds the macros to {@code bound}, if any: a body's, whose uses get use-site scopes.
     */
    private void bindKeywords(Object bindings, Object form, boolean recursive, Scope scope, Set<Object> bound) {
        Binder binder = new Binder();
        List<Object[]> specs = new ArrayList<>();
        for (Object binding : list(bindings)) {
            List<Object> b = list(binding);
            if (b.size() != 2 || !isIdentifier(b.get(0))) {
                throw syntax("invalid syntax binding", binding);
            }
            Object keyword = Syntax.addScope(b.get(0), scope);
            binder.add(keyword, form, "keyword");
            specs.add(new Object[]{keyword, recursive ? Syntax.addScope(b.get(1), scope) : b.get(1)});
        }
        if (recursive) {
            // Every keyword is bound (to a placeholder) before any spec is evaluated.
            for (Object[] spec : specs) {
                bindKeyword(spec[0], new Macro(null), scope);
            }
            for (Object[] spec : specs) {
                Macro macro = transformer(spec[1]);
                bindKeyword(spec[0], macro, scope);
                if (bound != null) {
                    bound.add(macro);
                }
            }
        } else {
            List<Macro> macros = new ArrayList<>();
            for (Object[] spec : specs) {
                macros.add(transformer(spec[1]));
            }
            for (int i = 0; i < specs.size(); i++) {
                bindKeyword(specs.get(i)[0], macros.get(i), scope);
            }
            if (bound != null) {
                bound.addAll(macros);
            }
        }
    }

    /** Binds a keyword of a binding form with {@code scope}: at the top level if the scope is one's, else lexically. */
    private void bindKeyword(Object keyword, Macro macro, Scope scope) {
        if (scope.keepsBindings()) {
            top.bind(symbol(keyword), scopes(keyword), macro);
        } else {
            local.bind(symbol(keyword), scopes(keyword), macro);
        }
    }

    /**
     * (syntax-parameterize ((keyword spec) ...) body ...) (SRFI 139, design.md D3): each keyword
     * must be bound to a syntax parameter, whose binding stays; its current transformer is the
     * spec's, evaluated here as let-syntax's are, while the body, a body as let-syntax's is, is
     * expanded. The frame sets them when the body starts and puts the old ones back when it is
     * done: every form of the body is expanded by frames above it on the work loop's stack.
     */
    private Frame parameterize(List<Object> f, Object form, Lambda lambda) {
        if (f.size() < 3) {
            throw syntax("syntax-parameterize needs bindings and a body", form);
        }
        List<Object> params = new ArrayList<>();
        List<Macro> macros = new ArrayList<>();
        for (Object binding : list(f.get(1))) {
            List<Object> b = list(binding);
            if (b.size() != 2 || !isIdentifier(b.get(0))) {
                throw syntax("invalid syntax-parameterize binding", binding);
            }
            // A syntax parameter, or auxiliary syntax, which SRFI 206 makes one.
            Object p = resolve(b.get(0));
            if (!isParameter(p)) {
                throw syntax(symbol(b.get(0)) + " is not a syntax parameter", b.get(0));
            }
            if (params.contains(p)) {
                throw syntax("syntax-parameterize of " + symbol(b.get(0)) + " twice", binding);
            }
            params.add(p);
            macros.add(transformer(b.get(1)));
        }
        List<Object> body = f.subList(2, f.size());
        return new Frame() {
            /** Each parameter's transformer before, null for its default; null until the body starts. */
            Macro[] saved;
            Expr result;

            @Override
            Object next() {
                if (saved != null) {
                    return DONE;
                }
                saved = new Macro[params.size()];
                for (int i = 0; i < saved.length; i++) {
                    saved[i] = parameterized.put(params.get(i), macros.get(i));
                }
                return new BodyFrame(body, lambda, form);
            }

            @Override
            void accept(Expr e) {
                result = e;
            }

            @Override
            Expr finish() {
                for (int i = 0; i < saved.length; i++) {
                    if (saved[i] == null) {
                        parameterized.remove(params.get(i));
                    } else {
                        parameterized.put(params.get(i), saved[i]);
                    }
                }
                return result;
            }
        };
    }

    // ------------------------------------------------------------------------------------------
    // quasiquote (R7RS §4.2.8)

    /** A call of a primitive, whose arguments are forms to expand, expressions, or calls. */
    private static final class PrimCall {
        final GlobalCell cell;
        final Object[] args;
        /**
         * What this call folds to: a constant if all its arguments are constants, or the spliced
         * expression itself for {@code (append e '())} (so {@code `(a ,@l)} shares l).
         */
        Object folded;

        PrimCall(GlobalCell cell, Object... args) {
            this.cell = cell;
            this.args = args;
        }
    }

    private GlobalCell primitive(String name) {
        return (libraries == null ? namespace : libraries.primitives()).cell(symbols.intern(name));
    }

    /**
     * A part of a quasiquote template to expand into {@code slot[index]}. {@code operands}: the
     * template is the operand list of an unquote, unquote-splicing or quasiquote, so its head is
     * not a keyword.
     */
    private record QTask(Object template, int depth, Object[] slot, int index, boolean operands) {
        QTask(Object template, int depth, Object[] slot, int index) {
            this(template, depth, slot, index, false);
        }
    }

    /**
     * Expands a quasiquote template into calls of the primitives cons, append and list->vector
     * (which the use site can't shadow), with constant parts folded back into literals: immutable,
     * as §4.2.8 has them (<i>"Portions that do not need to be rebuilt are always literal"</i>). Nested
     * quasiquotes raise the level that unquote must reach. Built top-down on an explicit stack
     * (rule 4).
     * <p>
     * In a list, {@code (unquote e ...)} and {@code (unquote-splicing e ...)} may have any number
     * of operands, with R6RS's meaning (§11.17): the values of all of them are inserted, or all
     * spliced. R7RS calls such templates unpredictable, so this is a compatible extension.
     */
    private Object quasiquote(Object template, Lambda lambda) {
        GlobalCell cons = primitive("cons");
        GlobalCell append = primitive("append");
        GlobalCell listToVector = primitive("list->vector");
        Object[] root = new Object[1];
        // Every call, each after the call that contains it.
        List<PrimCall> calls = new ArrayList<>();
        Deque<QTask> tasks = new ArrayDeque<>();
        tasks.push(new QTask(template, 0, root, 0));
        while (!tasks.isEmpty()) {
            QTask t = tasks.pop();
            Object d = Syntax.e(t.template());
            Object result;
            if (d instanceof SPair p) {
                CoreForm head = !t.operands() && isIdentifier(p.car) && resolve(p.car) instanceof CoreForm c ? c : null;
                boolean special = head == CoreForm.UNQUOTE || head == CoreForm.QUASIQUOTE || head == CoreForm.UNQUOTE_SPLICING;
                List<Object> operands = special ? list(t.template()) : null;
                boolean multi = special && t.depth() > 0 && head != CoreForm.QUASIQUOTE;
                if (special && !multi && operands.size() != 2) {
                    throw syntax(head.keyword + " takes one expression", t.template());
                }
                Object car = Syntax.e(p.car);
                CoreForm carHead = car instanceof SPair q && isIdentifier(q.car) && resolve(q.car) instanceof CoreForm c ? c : null;
                if (head == CoreForm.UNQUOTE && t.depth() == 0) {
                    result = operands.get(1);
                } else if (head == CoreForm.UNQUOTE_SPLICING && t.depth() == 0) {
                    throw syntax("unquote-splicing outside a list", t.template());
                } else if (special) {
                    // (unquote e ...), (unquote-splicing e ...) or (quasiquote e) at a deeper
                    // level: a list of the keyword and the operands, one level in or out.
                    int depth = t.depth() + (head == CoreForm.QUASIQUOTE ? 1 : -1);
                    PrimCall call = new PrimCall(cons, new Ast.Const(symbols.intern(head.keyword)), null);
                    calls.add(call);
                    tasks.push(new QTask(p.cdr, depth, call.args, 1, true));
                    t.slot()[t.index()] = call;
                    continue;
                } else if ((carHead == CoreForm.UNQUOTE || carHead == CoreForm.UNQUOTE_SPLICING) && t.depth() == 0) {
                    // (unquote e ...) inserts each value; (unquote-splicing e ...) splices each.
                    List<Object> unquote = list(p.car);
                    Object[] slot = t.slot();
                    int index = t.index();
                    for (Object e : unquote.subList(1, unquote.size())) {
                        PrimCall call = new PrimCall(carHead == CoreForm.UNQUOTE ? cons : append, e, null);
                        calls.add(call);
                        slot[index] = call;
                        slot = call.args;
                        index = 1;
                    }
                    tasks.push(new QTask(p.cdr, t.depth(), slot, index));
                    continue;
                } else {
                    PrimCall call = new PrimCall(cons, null, null);
                    tasks.push(new QTask(p.cdr, t.depth(), call.args, 1));
                    tasks.push(new QTask(p.car, t.depth(), call.args, 0));
                    result = call;
                }
            } else if (d instanceof SVector v) {
                Object elements = SConstant.EMPTY_LIST;
                for (int i = v.length - 1; i >= 0; i--) {
                    elements = new SPair(v.get(i), elements);
                }
                PrimCall call = new PrimCall(listToVector, (Object) null);
                tasks.push(new QTask(elements, t.depth(), call.args, 0));
                result = call;
            } else {
                result = new Ast.Const(Syntax.toLiteral(t.template()));
            }
            if (result instanceof PrimCall call) {
                calls.add(call);
            }
            t.slot()[t.index()] = result;
        }
        // Fold innermost first: a call whose arguments are all constants becomes a constant.
        for (int i = calls.size() - 1; i >= 0; i--) {
            PrimCall call = calls.get(i);
            boolean constant = true;
            for (int k = 0; k < call.args.length; k++) {
                if (call.args[k] instanceof PrimCall inner && inner.folded != null) {
                    call.args[k] = inner.folded;
                }
                constant &= call.args[k] instanceof Ast.Const;
            }
            if (call.cell == append && call.args[1] instanceof Ast.Const tail && tail.value == SConstant.EMPTY_LIST) {
                call.folded = call.args[0];
            } else if (constant && call.cell == cons) {
                call.folded = new Ast.Const(new LiteralPair(((Ast.Const) call.args[0]).value, ((Ast.Const) call.args[1]).value));
            } else if (constant && call.cell == listToVector) {
                call.folded = new Ast.Const(SVector.of(listElements(((Ast.Const) call.args[0]).value), true));
            }
        }
        Object result = root[0] instanceof PrimCall call && call.folded != null ? call.folded : root[0];
        if (result instanceof Expr e) {
            return e;
        }
        return new SeqLikeFrame(List.of(result), lambda, SeqLikeFrame.SEQ);
    }

    private static Object[] listElements(Object list) {
        List<Object> items = new ArrayList<>();
        for (Object l = list; l instanceof SPair p; l = p.cdr) {
            items.add(p.car);
        }
        return items.toArray();
    }

    /** (%prompt tag body ...): {@code (%call-with-prompt tag (lambda () body ...))} (D4). */
    private Frame prompt(List<Object> f, Object form, Lambda lambda) {
        if (f.size() < 3) {
            throw syntax("%prompt needs a tag and a body", form);
        }
        List<Object> parts = new ArrayList<>();
        parts.add(new Ast.GlobalRef((libraries == null ? namespace : libraries.primitives()).cell(callWithPrompt)));
        parts.add(f.get(1));
        parts.add(new LambdaFrame(SConstant.EMPTY_LIST, f.subList(2, f.size()), lambda, "%prompt", form));
        return new SeqLikeFrame(parts, lambda, SeqLikeFrame.CALL);
    }

    /**
     * A program or library body (design.md D6, R7RS §5.1). Like a body, in two passes: first each
     * form's head is expanded in order to find imports, macro definitions and definitions, which
     * take effect at once (so a definition covers the whole program, including references before
     * it); then the right-hand sides and expressions are expanded in order. Definitions go in this
     * unit's namespace and shadow imports of the same name; one whose identifier a macro introduced
     * binds a fresh cell instead, which only identifiers with the same scopes see (D16).
     */
    private final class ProgramFrame extends Frame {
        final Lambda program;
        final List<Expr> body = new ArrayList<>();
        /** Each a form to expand, or a {cell, value, name, source, name's source} definition. */
        final List<Object> items = new ArrayList<>();
        /**
         * With {@link #writeValues}: the indexes of the items whose values to write, the last of
         * each top-level form if it is an expression.
         */
        final Set<Integer> written = new HashSet<>();
        int index;
        GlobalCell pendingDefine;
        /** The definition's form and its name, for its statement's source section (design.md D13). */
        SourceSection pendingSource;
        SourceSection pendingName;

        ProgramFrame(List<Object> forms, Lambda program) {
            this.program = program;
            // Each form with the index of the top-level form it is part of (a begin splices).
            Deque<Object[]> queue = new ArrayDeque<>();
            for (int i = 0; i < forms.size(); i++) {
                queue.addLast(new Object[]{forms.get(i), i});
            }
            // The item a top-level form's latest part added, if an expression; else -1.
            Map<Integer, Integer> lastItem = new HashMap<>();
            // The scopes of the splicing forms here (SRFI 188), which the identifiers that
            // definitions here bind drop.
            ScopeSet splicingScopes = ScopeSet.EMPTY;
            List<Object[]> aliases = new ArrayList<>();
            while (!queue.isEmpty()) {
                Object[] entry = queue.pollFirst();
                Object form = entry[0];
                Integer origin = (Integer) entry[1];
                lastItem.put(origin, -1);
                enter(form);
                Object binding = headBinding(form);
                for (Macro m = macroOf(binding); m != null; m = macroOf(binding)) {
                    form = expandMacro(m, form, null);
                    binding = headBinding(form);
                }
                List<Object> spliced = splice(binding, form);
                if (spliced == null && (binding == CoreForm.SPLICING_LET_SYNTAX || binding == CoreForm.SPLICING_LETREC_SYNTAX)) {
                    Scope splicing = Scope.topLevel();
                    splicingScopes = splicingScopes.add(splicing);
                    spliced = splicing((CoreForm) binding, form, splicing, null);
                }
                if (spliced != null) {
                    for (int i = spliced.size() - 1; i >= 0; i--) {
                        queue.addFirst(new Object[]{spliced.get(i), origin});
                    }
                } else if (immutableTop && (binding == CoreForm.DEFINE || binding == CoreForm.DEFINE_SYNTAX || binding == CoreForm.DEFINE_SYNTAX_PARAMETER || binding == CoreForm.IMPORT ||
                                binding == CoreForm.DEFINE_LIBRARY || binding == CoreForm.ALIAS || binding == CoreForm.DEFINE_AUXILIARY_SYNTAX || binding == CoreForm.CUSTOM_DEFINE_SYNTAX)) {
                    throw syntax("definition or import in an immutable environment", form);
                } else if (form instanceof SyntaxDefinition || binding == CoreForm.CUSTOM_DEFINE_SYNTAX) {
                    SyntaxDefinition def = form instanceof SyntaxDefinition d ? d : parseCustomDefineSyntax(form);
                    Object spec = def.spec();
                    for (Macro m = specMacro(spec); m != null; m = specMacro(spec)) {
                        spec = expandMacro(m, spec, null);
                    }
                    List<Object> definitions = spliceSpec(spec, def);
                    if (definitions != null) {
                        for (int i = definitions.size() - 1; i >= 0; i--) {
                            queue.addFirst(new Object[]{definitions.get(i), origin});
                        }
                    } else {
                        Object id = without(def.id(), splicingScopes);
                        top.bind(symbol(id), scopes(id), keywordBinding(spec));
                    }
                } else if (binding == CoreForm.IMPORT) {
                    importAll(form);
                } else if (binding == CoreForm.DEFINE_LIBRARY) {
                    if (libraries == null) {
                        throw syntax("define-library needs libraries", form);
                    }
                    libraries.declare(form, dir, Expander.this);
                } else if (binding == CoreForm.DEFINE) {
                    Definition def = parseDefine(form);
                    Object id = without(def.id(), splicingScopes);
                    SSymbol name = symbol(id);
                    GlobalCell cell;
                    if (!scopes(id).equals(unitScopes)) {
                        // A macro introduced the identifier: a fresh cell, for its scopes only (D16).
                        cell = namespace.freshCell(name);
                        top.bind(name, scopes(id), cell);
                    } else {
                        cell = namespace.cell(name);
                        if (resolve(id) != cell) {
                            // Shadows an import, a macro or a keyword.
                            top.bind(name, scopes(id), cell);
                        }
                    }
                    defined.add(cell);
                    items.add(new Object[]{cell, def.value(), name.toString(), sourceOf(form), sourceOf(def.id())});
                } else if (binding == CoreForm.DEFINE_SYNTAX) {
                    Object[] def = parseDefineSyntax(form, CoreForm.DEFINE_SYNTAX);
                    Object id = without(def[0], splicingScopes);
                    top.bind(symbol(id), scopes(id), transformer(def[1]));
                } else if (binding == CoreForm.DEFINE_SYNTAX_PARAMETER) {
                    Object[] def = parseDefineSyntax(form, CoreForm.DEFINE_SYNTAX_PARAMETER);
                    Object id = without(def[0], splicingScopes);
                    top.bind(symbol(id), scopes(id), new SyntaxParameter(transformer(def[1])));
                } else if (binding == CoreForm.ALIAS) {
                    Object[] alias = parseAlias(form);
                    Object id = without(alias[0], splicingScopes);
                    Object aliased = resolve(alias[1]);
                    top.bind(symbol(id), scopes(id), aliased);
                    aliases.add(new Object[]{alias[1], aliased, form});
                } else if (binding == CoreForm.DEFINE_AUXILIARY_SYNTAX) {
                    Object[] def = parseAuxiliary(form);
                    Object id = without(def[0], splicingScopes);
                    top.bind(symbol(id), scopes(id), def[1]);
                } else {
                    items.add(form);
                    lastItem.put(origin, items.size() - 1);
                }
            }
            checkAliases(aliases);
            if (writeValues) {
                for (int item : lastItem.values()) {
                    if (item >= 0) {
                        written.add(item);
                    }
                }
            }
        }

        @Override
        Object next() {
            if (index == items.size()) {
                return DONE;
            }
            Object item = items.get(index++);
            if (item instanceof Object[] def) {
                pendingDefine = (GlobalCell) def[0];
                pendingSource = (SourceSection) def[3];
                pendingName = (SourceSection) def[4];
                return new Expand(def[1], program, (String) def[2]);
            }
            return new Expand(item, program, null);
        }

        @Override
        void accept(Expr e) {
            if (pendingDefine != null) {
                Ast.GlobalSet set = new Ast.GlobalSet(pendingDefine, e, true);
                // A definition is a statement at its form; a procedure's, whose lambda is located at
                // the form (its root's section), at its name, so the two stay apart: tools that key
                // what they count by source section (the CPU tracer) would add them up.
                set.source = e.source != null && e.source.equals(pendingSource) && pendingName != null ? pendingName : pendingSource;
                body.add(set);
                pendingDefine = null;
            } else if (written.contains(index - 1)) {
                // No source section of its own: the form's statement is the one tools see.
                body.add(new Ast.Call(new Ast.GlobalRef(primitive("%repl-write")), List.of(e)));
            } else {
                body.add(e);
            }
        }

        @Override
        Expr finish() {
            program.body = body.isEmpty() ? new Ast.Const(SConstant.UNSPECIFIED) : body.size() == 1 ? body.get(0) : new Ast.Seq(body);
            return program;
        }
    }
}
