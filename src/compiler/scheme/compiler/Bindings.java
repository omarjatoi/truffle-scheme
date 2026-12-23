package scheme.compiler;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;

import scheme.reader.ScopeSet;
import scheme.runtime.value.SSymbol;

/**
 * Bindings (Flatt 2016): for each symbol, the scope sets it is bound with and what each binding is.
 * An expansion's lexical bindings are one of these; the top-level bindings are one per scope that
 * keeps some ({@link SyntacticEnvironment}).
 */
class Bindings {

    record Entry(ScopeSet scopes, Object binding) {
    }

    // Insertion order, so the prelude image written from them is the same on every build (it caches).
    private final Map<SSymbol, List<Entry>> entries = new LinkedHashMap<>();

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

    /** Every binding of the symbol here, or an empty list. */
    List<Entry> candidates(SSymbol name) {
        return entries.getOrDefault(name, List.of());
    }

    /** Every symbol's bindings here. */
    Map<SSymbol, List<Entry>> entries() {
        return entries;
    }
}
