package scheme.reader;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * An immutable set of {@link Scope}s, ordered by id (design.md D3, "Scope sets"). Most sets have a
 * few scopes, and are a sorted array. A set of more than {@link #SMALL} is a big-endian Patricia
 * trie on the ids (Okasaki and Gill 1998, "Fast Mergeable Integer Maps"), persistent, so a set made
 * from another shares all but the path it changed: each level of a nested binding form adds a scope
 * to everything inside it, so an identifier at depth d has d scopes, and copying them a level at a
 * time made 20,000 nested let-syntax forms take more than 8 GB. Each size has one representation
 * (nothing, a leaf, an array, a trie) and a trie one shape per set of ids, so equal sets have equal
 * representations. The trie's operations recurse at most once per bit of an id (64), never in
 * proportion to a program's depth (AGENTS.md rule 4).
 */
public abstract sealed class ScopeSet permits ScopeSet.Small, ScopeSet.Leaf, ScopeSet.Branch {

    /** The most scopes a set keeps in an array. */
    static final int SMALL = 64;

    public static final ScopeSet EMPTY = new Small(new Scope[0], 0);

    private final int size;
    /** The sum of the scopes' {@link #mix}es: the same for a set however it is represented. */
    private final int hash;
    /** Whether a scope of the set is a macro-introduction scope ({@link Scope#introduction()}). */
    private final boolean introduction;
    /** Whether a scope of the set may keep top-level bindings ({@link Scope#keepsBindings()}). */
    private final boolean keepsBindings;

    ScopeSet(int size, int hash, boolean introduction, boolean keepsBindings) {
        this.size = size;
        this.hash = hash;
        this.introduction = introduction;
        this.keepsBindings = keepsBindings;
    }

    /** No scope or 2 to {@link #SMALL} of them, sorted by id. */
    static final class Small extends ScopeSet {
        final Scope[] scopes;

        Small(Scope[] scopes, int hash) {
            super(scopes.length, hash, anyIntroduction(scopes), anyKeepsBindings(scopes));
            this.scopes = scopes;
        }
    }

    /** One scope: its {@link Scope#singleton}, as a set and as a trie's leaf. */
    static final class Leaf extends ScopeSet {
        final Scope scope;

        Leaf(Scope scope) {
            super(1, mix(scope), scope.isIntroduction(), scope.keepsBindings());
            this.scope = scope;
        }
    }

    /** A trie of more scopes: they share their bits above {@code bit}; those with it clear are on the left. */
    static final class Branch extends ScopeSet {
        final long prefix;
        final long bit;
        final ScopeSet left;
        final ScopeSet right;

        Branch(long prefix, long bit, ScopeSet left, ScopeSet right) {
            super(left.size + right.size, left.hash + right.hash, left.introduction || right.introduction, left.keepsBindings || right.keepsBindings);
            this.prefix = prefix;
            this.bit = bit;
            this.left = left;
            this.right = right;
        }
    }

    private static boolean anyIntroduction(Scope[] scopes) {
        for (Scope scope : scopes) {
            if (scope.isIntroduction()) {
                return true;
            }
        }
        return false;
    }

    private static boolean anyKeepsBindings(Scope[] scopes) {
        for (Scope scope : scopes) {
            if (scope.keepsBindings()) {
                return true;
            }
        }
        return false;
    }

    /** Whether a scope of the set is a macro-introduction scope: a macro's template made what has it. */
    public final boolean hasIntroduction() {
        return introduction;
    }

    private static int mix(Scope scope) {
        return Long.hashCode(scope.id * 0x9E3779B97F4A7C15L);
    }

    public final int size() {
        return size;
    }

    public final boolean isEmpty() {
        return size == 0;
    }

    /** The {@code i}th scope, in id order. */
    public final Scope get(int i) {
        if (i < 0 || i >= size) {
            throw new IndexOutOfBoundsException(i);
        }
        if (this instanceof Small s) {
            return s.scopes[i];
        }
        ScopeSet t = this;
        int index = i;
        while (t instanceof Branch b) {
            if (index < b.left.size) {
                t = b.left;
            } else {
                index -= b.left.size;
                t = b.right;
            }
        }
        return ((Leaf) t).scope;
    }

    public final boolean contains(Scope scope) {
        if (this instanceof Small s) {
            return s.scopes.length != 0 && Arrays.binarySearch(s.scopes, scope) >= 0;
        }
        long k = scope.id;
        ScopeSet t = this;
        while (t instanceof Branch b) {
            if (!matches(k, b.prefix, b.bit)) {
                return false;
            }
            t = (k & b.bit) == 0 ? b.left : b.right;
        }
        return ((Leaf) t).scope == scope;
    }

    public final ScopeSet add(Scope scope) {
        if (this instanceof Branch) {
            return insert(this, scope);
        }
        if (this instanceof Leaf l) {
            if (l.scope == scope) {
                return this;
            }
            Scope[] two = l.scope.id < scope.id ? new Scope[]{l.scope, scope} : new Scope[]{scope, l.scope};
            return new Small(two, hash + mix(scope));
        }
        Scope[] scopes = ((Small) this).scopes;
        if (scopes.length == 0) {
            return scope.singleton;
        }
        int i = Arrays.binarySearch(scopes, scope);
        if (i >= 0) {
            return this;
        }
        int at = -i - 1;
        Scope[] result = new Scope[scopes.length + 1];
        System.arraycopy(scopes, 0, result, 0, at);
        result[at] = scope;
        System.arraycopy(scopes, at, result, at + 1, scopes.length - at);
        return of(result, hash + mix(scope));
    }

    public final ScopeSet remove(Scope scope) {
        if (this instanceof Branch) {
            ScopeSet result = delete(this, scope);
            return result == this || result.size > SMALL ? result : of(result.scopes().toArray(new Scope[0]), result.hash);
        }
        if (this instanceof Leaf l) {
            return l.scope == scope ? EMPTY : this;
        }
        Scope[] scopes = ((Small) this).scopes;
        int i = scopes.length == 0 ? -1 : Arrays.binarySearch(scopes, scope);
        if (i < 0) {
            return this;
        }
        Scope[] result = new Scope[scopes.length - 1];
        System.arraycopy(scopes, 0, result, 0, i);
        System.arraycopy(scopes, i + 1, result, i, scopes.length - i - 1);
        return of(result, hash - mix(scope));
    }

    /** Adds the scope if absent, removes it if present (macro-introduction scopes). */
    public final ScopeSet flip(Scope scope) {
        return contains(scope) ? remove(scope) : add(scope);
    }

    /** This set plus every scope in {@code other}: this set itself if it has them all. */
    public final ScopeSet union(ScopeSet other) {
        if (other == this || other.size == 0) {
            return this;
        }
        if (size == 0) {
            return other;
        }
        if (this instanceof Branch && other instanceof Branch) {
            return merge(this, other);
        }
        if (this instanceof Branch || other instanceof Branch) {
            ScopeSet big = this instanceof Branch ? this : other;
            ScopeSet result = big;
            for (Scope s : (big == this ? other : this).scopes()) {
                result = insert(result, s);
            }
            return result;
        }
        // Both small: merge the sorted arrays.
        Scope[] a = elements(this);
        Scope[] b = elements(other);
        Scope[] merged = new Scope[a.length + b.length];
        int i = 0;
        int j = 0;
        int n = 0;
        int h = 0;
        while (i < a.length || j < b.length) {
            Scope next;
            if (j == b.length || i < a.length && a[i].id < b[j].id) {
                next = a[i++];
            } else if (i == a.length || b[j].id < a[i].id) {
                next = b[j++];
            } else {
                next = a[i++];
                j++;
            }
            merged[n++] = next;
            h += mix(next);
        }
        if (n == a.length) {
            return this;
        }
        if (n == b.length) {
            return other;
        }
        return of(Arrays.copyOf(merged, n), h);
    }

    /** Flips every scope in {@code other}: the symmetric difference. */
    public final ScopeSet flipAll(ScopeSet other) {
        if (other.size == 0) {
            return this;
        }
        if (size == 0) {
            return other;
        }
        ScopeSet small = other.size <= size ? other : this;
        ScopeSet result = small == other ? this : other;
        if (small instanceof Leaf l) {
            return result.flip(l.scope);
        }
        for (Scope s : small.scopes()) {
            result = result.flip(s);
        }
        return result;
    }

    /** This set without any scope in {@code other}. */
    public final ScopeSet minus(ScopeSet other) {
        if (other.size == 0 || size == 0) {
            return this;
        }
        if (other instanceof Leaf l) {
            return remove(l.scope);
        }
        ScopeSet result = this;
        if (other.size <= size) {
            for (Scope s : other.scopes()) {
                result = result.remove(s);
            }
        } else {
            for (Scope s : scopes()) {
                if (other.contains(s)) {
                    result = result.remove(s);
                }
            }
        }
        return result;
    }

    public final boolean isSubsetOf(ScopeSet other) {
        if (this == other || size == 0) {
            return true;
        }
        if (size > other.size) {
            return false;
        }
        if (this instanceof Branch) {
            // other is bigger, so a trie too.
            return subset(this, other);
        }
        if (this instanceof Leaf l) {
            return other.contains(l.scope);
        }
        for (Scope s : ((Small) this).scopes) {
            if (!other.contains(s)) {
                return false;
            }
        }
        return true;
    }

    /** The scopes, in id order. */
    public final List<Scope> scopes() {
        if (this instanceof Small s) {
            return Arrays.asList(s.scopes);
        }
        List<Scope> result = new ArrayList<>(size);
        // A trie is at most 64 branches deep, and no deeper than it has scopes.
        ScopeSet[] stack = new ScopeSet[Math.min(size, 65)];
        int top = 0;
        stack[top++] = this;
        while (top > 0) {
            ScopeSet t = stack[--top];
            if (t instanceof Branch b) {
                stack[top++] = b.right;
                stack[top++] = b.left;
            } else {
                result.add(((Leaf) t).scope);
            }
        }
        return result;
    }

    /**
     * The scopes that may keep top-level bindings ({@link Scope#keepsBindings()}), in id order: a few
     * of a deeply nested identifier's many, found without walking the others.
     */
    public final List<Scope> bindingScopes() {
        if (!keepsBindings) {
            return List.of();
        }
        if (this instanceof Leaf l) {
            return List.of(l.scope);
        }
        List<Scope> result = new ArrayList<>(4);
        if (this instanceof Small s) {
            for (Scope scope : s.scopes) {
                if (scope.keepsBindings()) {
                    result.add(scope);
                }
            }
        } else {
            addBindingScopes(this, result);
        }
        return result;
    }

    /** Adds a trie's scopes that may keep bindings, in id order; it recurses at most once per bit of an id. */
    private static void addBindingScopes(ScopeSet t, List<Scope> result) {
        ScopeSet rest = t;
        while (rest.keepsBindings) {
            if (rest instanceof Branch b) {
                addBindingScopes(b.left, result);
                rest = b.right;
            } else {
                result.add(((Leaf) rest).scope);
                return;
            }
        }
    }

    private static Scope[] elements(ScopeSet set) {
        return set instanceof Leaf l ? new Scope[]{l.scope} : ((Small) set).scopes;
    }

    /** The set of these scopes, sorted by id, whose mixes sum to {@code hash}, in its size's representation. */
    private static ScopeSet of(Scope[] scopes, int hash) {
        if (scopes.length == 0) {
            return EMPTY;
        }
        if (scopes.length == 1) {
            return scopes[0].singleton;
        }
        if (scopes.length <= SMALL) {
            return new Small(scopes, hash);
        }
        ScopeSet trie = scopes[0].singleton;
        for (int i = 1; i < scopes.length; i++) {
            trie = insert(trie, scopes[i]);
        }
        return trie;
    }

    // The trie: its nodes are leaves and branches.

    /** Whether {@code k}'s bits above {@code bit} are {@code prefix}. */
    private static boolean matches(long k, long prefix, long bit) {
        return (k & highBits(bit)) == prefix;
    }

    /** The mask of the bits above {@code bit}. */
    private static long highBits(long bit) {
        return -(bit << 1);
    }

    /** The branch holding {@code a} and {@code b}, whose ids' prefixes {@code pa} and {@code pb} differ. */
    private static ScopeSet join(long pa, ScopeSet a, long pb, ScopeSet b) {
        long bit = Long.highestOneBit(pa ^ pb);
        long prefix = pa & highBits(bit);
        return (pa & bit) == 0 ? new Branch(prefix, bit, a, b) : new Branch(prefix, bit, b, a);
    }

    private static ScopeSet insert(ScopeSet t, Scope scope) {
        long k = scope.id;
        if (t instanceof Leaf l) {
            return l.scope == scope ? t : join(k, scope.singleton, l.scope.id, t);
        }
        Branch b = (Branch) t;
        if (!matches(k, b.prefix, b.bit)) {
            return join(k, scope.singleton, b.prefix, t);
        }
        if ((k & b.bit) == 0) {
            ScopeSet l = insert(b.left, scope);
            return l == b.left ? t : new Branch(b.prefix, b.bit, l, b.right);
        }
        ScopeSet r = insert(b.right, scope);
        return r == b.right ? t : new Branch(b.prefix, b.bit, b.left, r);
    }

    private static ScopeSet delete(ScopeSet t, Scope scope) {
        if (t instanceof Leaf l) {
            return l.scope == scope ? EMPTY : t;
        }
        Branch b = (Branch) t;
        long k = scope.id;
        if (!matches(k, b.prefix, b.bit)) {
            return t;
        }
        if ((k & b.bit) == 0) {
            ScopeSet l = delete(b.left, scope);
            return l == b.left ? t : l.size == 0 ? b.right : new Branch(b.prefix, b.bit, l, b.right);
        }
        ScopeSet r = delete(b.right, scope);
        return r == b.right ? t : r.size == 0 ? b.left : new Branch(b.prefix, b.bit, b.left, r);
    }

    /** The id of a leaf, the prefix of a branch. */
    private static long key(ScopeSet t) {
        return t instanceof Leaf l ? l.scope.id : ((Branch) t).prefix;
    }

    /** {@code s} plus {@code t}, sharing what either has; {@code s} itself when it has all of {@code t}. */
    private static ScopeSet merge(ScopeSet s, ScopeSet t) {
        if (s == t) {
            return s;
        }
        if (t instanceof Leaf l) {
            return insert(s, l.scope);
        }
        if (s instanceof Leaf l) {
            return insert(t, l.scope);
        }
        Branch a = (Branch) s;
        Branch b = (Branch) t;
        if (a.bit == b.bit && a.prefix == b.prefix) {
            ScopeSet l = merge(a.left, b.left);
            ScopeSet r = merge(a.right, b.right);
            return l == a.left && r == a.right ? s : l == b.left && r == b.right ? t : new Branch(a.prefix, a.bit, l, r);
        }
        if (Long.compareUnsigned(a.bit, b.bit) > 0 && matches(b.prefix, a.prefix, a.bit)) {
            if ((b.prefix & a.bit) == 0) {
                ScopeSet l = merge(a.left, t);
                return l == a.left ? s : new Branch(a.prefix, a.bit, l, a.right);
            }
            ScopeSet r = merge(a.right, t);
            return r == a.right ? s : new Branch(a.prefix, a.bit, a.left, r);
        }
        if (Long.compareUnsigned(b.bit, a.bit) > 0 && matches(a.prefix, b.prefix, b.bit)) {
            if ((a.prefix & b.bit) == 0) {
                ScopeSet l = merge(s, b.left);
                return l == b.left ? t : new Branch(b.prefix, b.bit, l, b.right);
            }
            ScopeSet r = merge(s, b.right);
            return r == b.right ? t : new Branch(b.prefix, b.bit, b.left, r);
        }
        return join(key(s), s, key(t), t);
    }

    private static boolean subset(ScopeSet s, ScopeSet t) {
        if (s == t) {
            return true;
        }
        if (s.size > t.size) {
            return false;
        }
        if (s instanceof Leaf l) {
            return t.contains(l.scope);
        }
        Branch a = (Branch) s;
        Branch b = (Branch) t;
        if (a.bit == b.bit && a.prefix == b.prefix) {
            return subset(a.left, b.left) && subset(a.right, b.right);
        }
        if (Long.compareUnsigned(b.bit, a.bit) > 0 && matches(a.prefix, b.prefix, b.bit)) {
            return subset(s, (a.prefix & b.bit) == 0 ? b.left : b.right);
        }
        return false;
    }

    private static boolean same(ScopeSet s, ScopeSet t) {
        if (s == t) {
            return true;
        }
        if (s.size != t.size || s.hash != t.hash) {
            return false;
        }
        if (s instanceof Small a) {
            return t instanceof Small b && Arrays.equals(a.scopes, b.scopes);
        }
        if (s instanceof Leaf a) {
            return t instanceof Leaf b && a.scope == b.scope;
        }
        Branch a = (Branch) s;
        return t instanceof Branch b && a.prefix == b.prefix && a.bit == b.bit && same(a.left, b.left) && same(a.right, b.right);
    }

    @Override
    public final boolean equals(Object o) {
        return o instanceof ScopeSet s && same(this, s);
    }

    @Override
    public final int hashCode() {
        return hash;
    }

    @Override
    public final String toString() {
        return scopes().toString();
    }
}
