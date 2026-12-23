package scheme.runtime;

import java.lang.ref.ReferenceQueue;
import java.lang.ref.WeakReference;
import java.util.HashMap;
import java.util.Map;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.UnsupportedMessageException;

/**
 * One Scheme object per foreign value that has identity (design.md D10). Truffle wraps a Java
 * object or a proxy afresh each time it crosses into the context, and makes a new value of a class
 * each time {@code java-type} looks it up, so the same value passed twice would be two foreign
 * values that {@code eq?} tells apart. Interop says which values are the same one:
 * {@code isIdentical}, with {@code identityHashCode} as its hash. The context keeps the first
 * value of each identity it sees and hands that one out again, holding it weakly: once Scheme has
 * dropped it, a later crossing gets a new one, and nothing could tell. So a class and its static
 * members, which wrap the same Java object but which interop tells apart, are two Scheme objects.
 */
final class ForeignIdentities {

    /** A weak key compared as interop compares identities. */
    private static final class Key extends WeakReference<Object> {
        private final int hash;

        Key(Object referent, int hash, ReferenceQueue<Object> queue) {
            super(referent, queue);
            this.hash = hash;
        }

        @Override
        public int hashCode() {
            return hash;
        }

        @Override
        public boolean equals(Object other) {
            if (this == other) {
                return true;
            }
            if (!(other instanceof Key k) || hash != k.hash) {
                return false;
            }
            Object a = get();
            Object b = k.get();
            return a != null && b != null && InteropLibrary.getUncached(a).isIdentical(a, b, InteropLibrary.getUncached(b));
        }
    }

    /** Each key maps to itself: its referent is the value Scheme has of that identity. */
    private final Map<Key, Key> values = new HashMap<>();
    private final ReferenceQueue<Object> cleared = new ReferenceQueue<>();

    /**
     * The Scheme object for {@code value}, a foreign value that came in: the value of its identity
     * seen first and still alive, or {@code value} itself if it has none.
     */
    @TruffleBoundary
    Object canonical(Object value) {
        InteropLibrary interop = InteropLibrary.getUncached(value);
        int hash;
        try {
            if (!interop.hasIdentity(value)) {
                return value;
            }
            hash = interop.identityHashCode(value);
        } catch (UnsupportedMessageException e) {
            // It said it has identity, then refused: a bug in the other language.
            throw new IllegalStateException(e);
        }
        for (Object stale = cleared.poll(); stale != null; stale = cleared.poll()) {
            values.remove(stale);
        }
        Key known = values.get(new Key(value, hash, null));
        Object canonical = known == null ? null : known.get();
        if (canonical == null) {
            Key key = new Key(value, hash, cleared);
            values.put(key, key);
            canonical = value;
        }
        return canonical;
    }
}
