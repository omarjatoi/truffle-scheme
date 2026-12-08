package scheme.reader;

import java.util.ArrayList;
import java.util.List;

/**
 * An immutable set of {@link Scope}s, ordered by id: a big-endian Patricia trie on the ids (Okasaki
 * and Gill 1998, "Fast Mergeable Integer Maps"), persistent, so a set made from another shares all
 * but the path it changed (design.md D3, "Scope sets"). Each level of a nested binding form adds a
 * scope to everything inside it, so an identifier at depth d has d scopes; with a sorted array per
 * set, 20,000 nested let-syntax forms took gigabytes, with this they take a few nodes a level. A
 * trie is canonical, one shape per set of ids, so equality compares shapes. Operations recurse at
 * most once per bit of an id (64), never in proportion to a program's depth (AGENTS.md rule 4).
 *
 * <p>A node is the empty set, a leaf (one scope, its {@link Scope#singleton}), or a branch: the ids
 * below it share the bits above {@code bit}, and those with {@code bit} clear are on the left.
 */
public final class ScopeSet {

    public static final ScopeSet EMPTY = new ScopeSet(null, 0, 0, null, null, 0, 0);

    /** The scope of a leaf; null in a branch or the empty set. */
    private final Scope leaf;
    /** A branch's ids' bits above {@link #bit} (the others clear), and its branching bit. */
    private final long prefix;
    private final long bit;
    private final ScopeSet left;
    private final ScopeSet right;
    private final int size;
    private final int hash;

    private ScopeSet(Scope leaf, long prefix, long bit, ScopeSet left, ScopeSet right, int size, int hash) {
        this.leaf = leaf;
        this.prefix = prefix;
        this.bit = bit;
        this.left = left;
        this.right = right;
        this.size = size;
        this.hash = hash;
    }

    /** The set of one scope, made once for each (Scope's constructor). */
    static ScopeSet leaf(Scope scope) {
        return new ScopeSet(scope, 0, 0, null, null, 1, Long.hashCode(scope.id * 0x9E3779B97F4A7C15L));
    }

    private static ScopeSet branch(long prefix, long bit, ScopeSet left, ScopeSet right) {
        return new ScopeSet(null, prefix, bit, left, right, left.size + right.size, left.hash * 31 + right.hash);
    }

    public int size() {
        return size;
    }

    public boolean isEmpty() {
        return size == 0;
    }

    /** The {@code i}th scope, in id order. */
    public Scope get(int i) {
        if (i < 0 || i >= size) {
            throw new IndexOutOfBoundsException(i);
        }
        ScopeSet t = this;
        int index = i;
        while (t.leaf == null) {
            if (index < t.left.size) {
                t = t.left;
            } else {
                index -= t.left.size;
                t = t.right;
            }
        }
        return t.leaf;
    }

    public boolean contains(Scope scope) {
        long k = scope.id;
        ScopeSet t = this;
        while (t.size > 1) {
            if (!matches(k, t.prefix, t.bit)) {
                return false;
            }
            t = (k & t.bit) == 0 ? t.left : t.right;
        }
        return t.leaf == scope;
    }

    public ScopeSet add(Scope scope) {
        return insert(this, scope);
    }

    public ScopeSet remove(Scope scope) {
        return delete(this, scope);
    }

    /** Adds the scope if absent, removes it if present (macro-introduction scopes). */
    public ScopeSet flip(Scope scope) {
        ScopeSet removed = delete(this, scope);
        return removed != this ? removed : insert(this, scope);
    }

    /** This set plus every scope in {@code other}: this set itself if it has them all. */
    public ScopeSet union(ScopeSet other) {
        return merge(this, other);
    }

    /** Flips every scope in {@code other}: the symmetric difference. */
    public ScopeSet flipAll(ScopeSet other) {
        if (other.isEmpty()) {
            return this;
        }
        if (isEmpty()) {
            return other;
        }
        ScopeSet small = other.size <= size ? other : this;
        ScopeSet result = small == other ? this : other;
        for (Scope s : small.scopes()) {
            result = result.flip(s);
        }
        return result;
    }

    /** This set without any scope in {@code other}. */
    public ScopeSet minus(ScopeSet other) {
        if (other.isEmpty() || isEmpty()) {
            return this;
        }
        ScopeSet result = this;
        if (other.size <= size) {
            for (Scope s : other.scopes()) {
                result = delete(result, s);
            }
        } else {
            for (Scope s : scopes()) {
                if (other.contains(s)) {
                    result = delete(result, s);
                }
            }
        }
        return result;
    }

    public boolean isSubsetOf(ScopeSet other) {
        return subset(this, other);
    }

    /** The scopes, in id order. */
    public List<Scope> scopes() {
        List<Scope> result = new ArrayList<>(size);
        if (size == 0) {
            return result;
        }
        ScopeSet[] stack = new ScopeSet[65];
        int top = 0;
        stack[top++] = this;
        while (top > 0) {
            ScopeSet t = stack[--top];
            if (t.leaf != null) {
                result.add(t.leaf);
            } else {
                stack[top++] = t.right;
                stack[top++] = t.left;
            }
        }
        return result;
    }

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
        return (pa & bit) == 0 ? branch(prefix, bit, a, b) : branch(prefix, bit, b, a);
    }

    /** The id of a leaf, the prefix of a branch: the bits its ids share. */
    private static long key(ScopeSet t) {
        return t.leaf != null ? t.leaf.id : t.prefix;
    }

    private static ScopeSet insert(ScopeSet t, Scope scope) {
        if (t.size == 0) {
            return scope.singleton;
        }
        long k = scope.id;
        if (t.leaf != null) {
            return t.leaf == scope ? t : join(k, scope.singleton, t.leaf.id, t);
        }
        if (!matches(k, t.prefix, t.bit)) {
            return join(k, scope.singleton, t.prefix, t);
        }
        if ((k & t.bit) == 0) {
            ScopeSet l = insert(t.left, scope);
            return l == t.left ? t : branch(t.prefix, t.bit, l, t.right);
        }
        ScopeSet r = insert(t.right, scope);
        return r == t.right ? t : branch(t.prefix, t.bit, t.left, r);
    }

    private static ScopeSet delete(ScopeSet t, Scope scope) {
        if (t.size == 0) {
            return t;
        }
        if (t.leaf != null) {
            return t.leaf == scope ? EMPTY : t;
        }
        long k = scope.id;
        if (!matches(k, t.prefix, t.bit)) {
            return t;
        }
        if ((k & t.bit) == 0) {
            ScopeSet l = delete(t.left, scope);
            return l == t.left ? t : l.size == 0 ? t.right : branch(t.prefix, t.bit, l, t.right);
        }
        ScopeSet r = delete(t.right, scope);
        return r == t.right ? t : r.size == 0 ? t.left : branch(t.prefix, t.bit, t.left, r);
    }

    /** {@code s} plus {@code t}, sharing what either has; {@code s} itself when it has all of {@code t}. */
    private static ScopeSet merge(ScopeSet s, ScopeSet t) {
        if (s == t || t.size == 0) {
            return s;
        }
        if (s.size == 0) {
            return t;
        }
        if (t.leaf != null) {
            return insert(s, t.leaf);
        }
        if (s.leaf != null) {
            return insert(t, s.leaf);
        }
        if (s.bit == t.bit && s.prefix == t.prefix) {
            ScopeSet l = merge(s.left, t.left);
            ScopeSet r = merge(s.right, t.right);
            return l == s.left && r == s.right ? s : l == t.left && r == t.right ? t : branch(s.prefix, s.bit, l, r);
        }
        if (Long.compareUnsigned(s.bit, t.bit) > 0 && matches(t.prefix, s.prefix, s.bit)) {
            if ((t.prefix & s.bit) == 0) {
                ScopeSet l = merge(s.left, t);
                return l == s.left ? s : branch(s.prefix, s.bit, l, s.right);
            }
            ScopeSet r = merge(s.right, t);
            return r == s.right ? s : branch(s.prefix, s.bit, s.left, r);
        }
        if (Long.compareUnsigned(t.bit, s.bit) > 0 && matches(s.prefix, t.prefix, t.bit)) {
            if ((s.prefix & t.bit) == 0) {
                ScopeSet l = merge(s, t.left);
                return l == t.left ? t : branch(t.prefix, t.bit, l, t.right);
            }
            ScopeSet r = merge(s, t.right);
            return r == t.right ? t : branch(t.prefix, t.bit, t.left, r);
        }
        return join(s.prefix, s, t.prefix, t);
    }

    private static boolean subset(ScopeSet s, ScopeSet t) {
        if (s == t || s.size == 0) {
            return true;
        }
        if (s.size > t.size) {
            return false;
        }
        if (s.leaf != null) {
            return t.contains(s.leaf);
        }
        if (s.bit == t.bit && s.prefix == t.prefix) {
            return subset(s.left, t.left) && subset(s.right, t.right);
        }
        if (Long.compareUnsigned(t.bit, s.bit) > 0 && matches(s.prefix, t.prefix, t.bit)) {
            return subset(s, (s.prefix & t.bit) == 0 ? t.left : t.right);
        }
        return false;
    }

    private static boolean same(ScopeSet a, ScopeSet b) {
        if (a == b) {
            return true;
        }
        if (a.size != b.size || a.hash != b.hash || a.leaf != b.leaf || a.prefix != b.prefix || a.bit != b.bit) {
            return false;
        }
        return a.leaf != null || same(a.left, b.left) && same(a.right, b.right);
    }

    @Override
    public boolean equals(Object o) {
        return o instanceof ScopeSet s && same(this, s);
    }

    @Override
    public int hashCode() {
        return hash;
    }

    @Override
    public String toString() {
        return scopes().toString();
    }
}
