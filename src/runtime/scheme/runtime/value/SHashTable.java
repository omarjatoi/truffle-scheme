package scheme.runtime.value;

import java.lang.ref.ReferenceQueue;
import java.lang.ref.WeakReference;
import java.util.Arrays;

import com.oracle.truffle.api.CompilerDirectives.TruffleBoundary;
import com.oracle.truffle.api.interop.InteropLibrary;
import com.oracle.truffle.api.interop.TruffleObject;
import com.oracle.truffle.api.library.ExportLibrary;
import com.oracle.truffle.api.library.ExportMessage;

import scheme.runtime.InteropValues;
import scheme.runtime.Intrinsics;
import scheme.runtime.SchemeLanguage;

/**
 * A hash table (SRFI 125, 126 and 250, and SRFI 69's over 125; design.md D21, "Hash tables"): a
 * type of its own, whatever its equivalence. Its entries are in arrays in the order they were added
 * (key, value, the key's hash), with an index of open addressing over them, as CPython's
 * dictionaries since 3.6: so its order is its keys' order of insertion, less those deleted,
 * whatever their hashes. A deletion leaves a hole in the arrays ({@code null}, never a Scheme
 * value), which the next rebuild compacts. An entry's position in the arrays is SRFI 250's cursor:
 * it holds until the next rebuild.
 *
 * <p>
 * A table over a built-in equivalence has its {@link Equivalence}, which hashes and compares keys
 * in Java, calling nothing ({@link #get}, {@link #put}, {@link #remove}). A table over any other
 * equivalence has none: Scheme calls its hash function and equality predicate (AGENTS.md rule 1),
 * finding a key among the {@link #candidates} stored under its hash, and then reads, sets or
 * deletes the entry of the key it found, by {@code eq?} ({@link #getStored}, {@link #putStored},
 * {@link #removeStored}). The primitives that call these (scheme.builtins.SrfiHashPrimitives) put
 * them behind a boundary, and check that the table is mutable before they change it.
 *
 * <p>
 * A weak table (SRFI 126's weakness, {@link Weakness}) holds its weak keys or values as
 * {@link Weak} references in the arrays, in place of the objects, registered with a queue of its
 * own: each operation first takes what the queue holds and deletes the entries whose key or value
 * was collected ({@link #expunge}), and a walk skips an entry whose reference was cleared but not
 * yet queued. A value a program can't tell from a new one ({@link #heldStrongly}) is held strongly
 * even in a weak table, as SRFI 126 recommends.
 */
@ExportLibrary(InteropLibrary.class)
public final class SHashTable implements TruffleObject {

    /** A built-in equivalence: its hash and its equality, which call nothing. */
    public interface Equivalence {
        /** The key's hash, or a {@link scheme.runtime.SchemeError} for a key it doesn't compare. */
        int hash(Object key);

        /** Whether the stored key and this key are the same key. */
        boolean same(Object stored, Object key);
    }

    /** What a table holds weakly (SRFI 126's weakness, less the ephemeral ones). */
    public enum Weakness {
        NONE,
        KEY,
        VALUE,
        KEY_AND_VALUE;

        boolean weakKeys() {
            return this == KEY || this == KEY_AND_VALUE;
        }

        boolean weakValues() {
            return this == VALUE || this == KEY_AND_VALUE;
        }
    }

    /** A key or value a weak table holds weakly, in place of the object, in its arrays. */
    private static final class Weak extends WeakReference<Object> {
        Weak(Object referent, ReferenceQueue<Object> queue) {
            super(referent, queue);
        }
    }

    private static final int EMPTY = -1;
    private static final int DELETED = -2;
    private static final int MIN_CAPACITY = 8;

    /** The built-in equivalence, or null: Scheme compares the keys. */
    public final Equivalence equivalence;
    /** The equality predicate the table was made with, as given. */
    public final Object equality;
    /** The hash function the table was made with, or {@code #f}. */
    public final Object hashFunction;
    /** The comparator's type test, which Scheme calls on a key, or {@code #f}. */
    public final Object typeTest;
    /** What the table holds weakly. */
    public final Weakness weakness;
    /** Where the collector queues a {@link Weak} it cleared; null for a table that holds nothing weakly. */
    private final ReferenceQueue<Object> queue;

    private boolean mutable;
    /** The entries' keys, null where one was deleted; a {@link Weak} for a key held weakly. */
    private Object[] keys;
    /** The entries' values; a {@link Weak} for a value held weakly. */
    private Object[] values;
    private int[] hashes;
    /** Entries added since the last rebuild, deleted ones included. */
    private int used;
    /** Entries not deleted. */
    private int size;
    /** No entry before it is live: where {@link #pop} looks first. */
    private int first;
    /** No entry from it on is live: where {@link #popLast} looks first. */
    private int end;
    /** EMPTY, DELETED or an entry's position; a power of two long, twice the entries' capacity. */
    private int[] index;

    public SHashTable(Equivalence equivalence, Object equality, Object hashFunction, Object typeTest, int capacity) {
        this(equivalence, equality, hashFunction, typeTest, capacity, Weakness.NONE);
    }

    public SHashTable(Equivalence equivalence, Object equality, Object hashFunction, Object typeTest, int capacity, Weakness weakness) {
        this.equivalence = equivalence;
        this.equality = equality;
        this.hashFunction = hashFunction;
        this.typeTest = typeTest;
        this.weakness = weakness;
        this.queue = weakness == Weakness.NONE ? null : new ReferenceQueue<>();
        this.mutable = true;
        allocate(capacityFor(capacity));
    }

    private SHashTable(SHashTable table, boolean mutable, Weakness weakness) {
        this(table.equivalence, table.equality, table.hashFunction, table.typeTest, table.size, weakness);
        this.mutable = mutable;
    }

    private static int capacityFor(int entries) {
        int capacity = MIN_CAPACITY;
        while (capacity < entries && capacity < (1 << 29)) {
            capacity <<= 1;
        }
        return capacity;
    }

    private void allocate(int capacity) {
        keys = new Object[capacity];
        values = new Object[capacity];
        hashes = new int[capacity];
        index = new int[capacity * 2];
        Arrays.fill(index, EMPTY);
        used = 0;
        size = 0;
        first = 0;
        end = 0;
    }

    /** Spreads a hash's bits over the low ones, which pick the index's slot. */
    private static int slot(int hash, int mask) {
        int h = hash * 0x9E3779B9;
        return (h ^ (h >>> 16)) & mask;
    }

    public int size() {
        if (queue != null) {
            expunge();
        }
        return size;
    }

    public boolean isMutable() {
        return mutable;
    }

    // ---- Weak entries ------------------------------------------------------------------------------

    /**
     * Whether a weak table holds {@code x} strongly all the same: a value {@code eqv?} makes anew
     * (a number, a character, a boolean), a symbol, which its context interns, or a constant (SRFI
     * 126: "Booleans, characters, numbers, symbols, and the empty list are recommended, but not
     * required, to never be stored weakly"). A fixnum or a flonum is a Java box that a weak
     * reference would lose at once.
     */
    private static boolean heldStrongly(Object x) {
        return x instanceof Long || x instanceof Double || x instanceof SBigInteger || x instanceof SRational || x instanceof SComplex || x instanceof SChar ||
                        x instanceof Boolean || x instanceof SSymbol || x instanceof SConstant;
    }

    private Object holdKey(Object key) {
        return weakness.weakKeys() && !heldStrongly(key) ? new Weak(key, queue) : key;
    }

    private Object holdValue(Object value) {
        return weakness.weakValues() && !heldStrongly(value) ? new Weak(value, queue) : value;
    }

    /**
     * Drops a reference the arrays no longer hold, so that the collector doesn't queue it: what
     * the queue holds is then only of entries to delete.
     */
    private static void release(Object x) {
        if (x instanceof Weak w) {
            w.clear();
        }
    }

    /** What a key or value the arrays hold is: the object, or null for one collected. */
    private static Object held(Object x) {
        return x instanceof Weak w ? w.get() : x;
    }

    /**
     * The key of entry {@code e}, or null if it was deleted or its key or value was collected. The
     * key it returns stays; the value may be collected at any time after, so whoever reads it next
     * ({@link #held}) checks it for null.
     */
    private Object liveKey(int e) {
        Object key = keys[e];
        if (queue == null || key == null) {
            return key;
        }
        key = held(key);
        return key == null || held(values[e]) == null ? null : key;
    }

    /**
     * Deletes the entries whose key or value was collected, if the collector has queued any
     * reference of this table since the last time.
     */
    @TruffleBoundary
    private void expunge() {
        boolean queued = false;
        while (queue.poll() != null) {
            queued = true;
        }
        if (!queued) {
            return;
        }
        for (int e = 0; e < used; e++) {
            if (keys[e] != null && liveKey(e) == null) {
                delete(e);
            }
        }
    }

    // ---- Built-in equivalences -------------------------------------------------------------------

    /** The position of the entry of {@code key}, whose hash is {@code hash}, or -1. */
    private int find(Object key, int hash) {
        int mask = index.length - 1;
        for (int i = slot(hash, mask);; i = (i + 1) & mask) {
            int e = index[i];
            if (e == EMPTY) {
                return -1;
            }
            if (e >= 0 && hashes[e] == hash) {
                Object stored = liveKey(e);
                if (stored != null && equivalence.same(stored, key)) {
                    return e;
                }
            }
        }
    }

    /** The value of {@code key}, or {@code dflt}. */
    @TruffleBoundary
    public Object get(Object key, Object dflt) {
        if (queue != null) {
            expunge();
        }
        return valueOr(find(key, equivalence.hash(key)), dflt);
    }

    /** The value of entry {@code e}, or {@code dflt} if {@code e} is -1 or the value was collected since it was found. */
    private Object valueOr(int e, Object dflt) {
        Object value = e < 0 ? null : held(values[e]);
        return value == null ? dflt : value;
    }

    /** Associates {@code value} with {@code key}. */
    @TruffleBoundary
    public void put(Object key, Object value) {
        if (queue != null) {
            expunge();
        }
        int hash = equivalence.hash(key);
        int e = find(key, hash);
        if (e >= 0) {
            release(values[e]);
            values[e] = holdValue(value);
        } else {
            add(holdKey(key), holdValue(value), hash);
        }
    }

    /** Associates {@code value} with {@code key} if it has no association; whether it had none. */
    @TruffleBoundary
    public boolean putIfAbsent(Object key, Object value) {
        if (queue != null) {
            expunge();
        }
        int hash = equivalence.hash(key);
        if (find(key, hash) >= 0) {
            return false;
        }
        add(holdKey(key), holdValue(value), hash);
        return true;
    }

    /** Deletes the association of {@code key}; whether there was one. */
    @TruffleBoundary
    public boolean remove(Object key) {
        if (queue != null) {
            expunge();
        }
        int e = find(key, equivalence.hash(key));
        if (e < 0) {
            return false;
        }
        delete(e);
        return true;
    }

    /** The position of the entry of {@code key}, or -1: SRFI 250's cursor for it. */
    @TruffleBoundary
    public int position(Object key) {
        if (queue != null) {
            expunge();
        }
        return find(key, equivalence.hash(key));
    }

    // ---- Other equivalences: Scheme compares the keys --------------------------------------------

    /** The keys stored under {@code hash}, as a new list, for Scheme to compare with its key. */
    @TruffleBoundary
    public Object candidates(int hash) {
        if (queue != null) {
            expunge();
        }
        Object list = SConstant.EMPTY_LIST;
        int mask = index.length - 1;
        for (int i = slot(hash, mask);; i = (i + 1) & mask) {
            int e = index[i];
            if (e == EMPTY) {
                return list;
            }
            if (e >= 0 && hashes[e] == hash) {
                Object stored = liveKey(e);
                if (stored != null) {
                    list = new SPair(stored, list);
                }
            }
        }
    }

    /** The position of the entry whose key is {@code eq?} to {@code stored}, under {@code hash}, or -1. */
    private int findStored(Object stored, int hash) {
        int mask = index.length - 1;
        for (int i = slot(hash, mask);; i = (i + 1) & mask) {
            int e = index[i];
            if (e == EMPTY) {
                return -1;
            }
            if (e >= 0 && hashes[e] == hash) {
                Object key = liveKey(e);
                if (key != null && Intrinsics.eq(key, stored)) {
                    return e;
                }
            }
        }
    }

    /** The value of the stored key {@code stored}, whose hash is {@code hash}, or {@code dflt}. */
    @TruffleBoundary
    public Object getStored(Object stored, int hash, Object dflt) {
        if (queue != null) {
            expunge();
        }
        return valueOr(findStored(stored, hash), dflt);
    }

    /**
     * Associates {@code value} with the stored key {@code key}, or adds {@code key} under
     * {@code hash}: Scheme found no key its equality calls the same.
     */
    @TruffleBoundary
    public void putStored(Object key, int hash, Object value) {
        if (queue != null) {
            expunge();
        }
        int e = findStored(key, hash);
        if (e >= 0) {
            release(values[e]);
            values[e] = holdValue(value);
        } else {
            add(holdKey(key), holdValue(value), hash);
        }
    }

    /** Deletes the entry of the stored key {@code stored}; whether there was one. */
    @TruffleBoundary
    public boolean removeStored(Object stored, int hash) {
        if (queue != null) {
            expunge();
        }
        int e = findStored(stored, hash);
        if (e < 0) {
            return false;
        }
        delete(e);
        return true;
    }

    /** The position of the entry of the stored key {@code stored}, or -1: SRFI 250's cursor for it. */
    @TruffleBoundary
    public int positionStored(Object stored, int hash) {
        if (queue != null) {
            expunge();
        }
        return findStored(stored, hash);
    }

    // ---- Entries -----------------------------------------------------------------------------------

    /** Adds an entry of a key and a value as the arrays hold them (each maybe a {@link Weak}). */
    private void add(Object key, Object value, int hash) {
        if (used == keys.length) {
            rebuild(capacityFor(size * 2));
        }
        int e = used++;
        keys[e] = key;
        values[e] = value;
        hashes[e] = hash;
        size++;
        end = used;
        int mask = index.length - 1;
        int i = slot(hash, mask);
        while (index[i] >= 0) {
            i = (i + 1) & mask;
        }
        index[i] = e;
    }

    private void delete(int e) {
        int mask = index.length - 1;
        int i = slot(hashes[e], mask);
        while (index[i] != e) {
            i = (i + 1) & mask;
        }
        index[i] = DELETED;
        release(keys[e]);
        release(values[e]);
        keys[e] = null;
        values[e] = null;
        size--;
    }

    /** The live entries, compacted into new arrays of {@code capacity} entries. */
    private void rebuild(int capacity) {
        Object[] oldKeys = keys;
        Object[] oldValues = values;
        int[] oldHashes = hashes;
        int oldUsed = used;
        allocate(capacity);
        for (int e = 0; e < oldUsed; e++) {
            Object key = oldKeys[e];
            if (key != null && held(key) != null && held(oldValues[e]) != null) {
                add(key, oldValues[e], oldHashes[e]);
            }
        }
    }

    /** Deletes every entry. */
    @TruffleBoundary
    public void clear() {
        clear(MIN_CAPACITY);
    }

    /** Deletes every entry, leaving room for about {@code capacity} entries (SRFI 126). */
    @TruffleBoundary
    public void clear(int capacity) {
        allocate(capacityFor(capacity));
    }

    /** Deletes the entry at {@code e}, and returns its key and value, or null if it isn't live. */
    private Object[] take(int e) {
        Object key = liveKey(e);
        Object value = held(values[e]);
        if (key == null || value == null) {
            return null;
        }
        delete(e);
        return new Object[]{key, value};
    }

    /**
     * Deletes the first entry, and returns its key and value, or null if there is none.
     */
    @TruffleBoundary
    public Object[] pop() {
        if (queue != null) {
            expunge();
        }
        for (int e = first; e < used; e++) {
            Object[] entry = take(e);
            if (entry != null) {
                first = e + 1;
                return entry;
            }
        }
        return null;
    }

    /**
     * Deletes the last entry, the one added most recently (SRFI 250's {@code hash-table-pop!}), and
     * returns its key and value, or null if there is none.
     */
    @TruffleBoundary
    public Object[] popLast() {
        if (queue != null) {
            expunge();
        }
        for (int e = end - 1; e >= first; e--) {
            Object[] entry = take(e);
            if (entry != null) {
                end = e;
                return entry;
            }
        }
        end = first;
        return null;
    }

    /** A new table with this one's equivalence and weakness and, unless {@code empty}, its entries. */
    @TruffleBoundary
    public SHashTable copy(boolean copyMutable, boolean empty) {
        return copy(copyMutable, empty, weakness);
    }

    /** A new table with this one's equivalence, {@code copyWeakness} and, unless {@code empty}, its entries. */
    @TruffleBoundary
    public SHashTable copy(boolean copyMutable, boolean empty, Weakness copyWeakness) {
        if (queue != null) {
            expunge();
        }
        SHashTable copy = new SHashTable(this, copyMutable, copyWeakness);
        if (!empty) {
            for (int e = 0; e < used; e++) {
                Object key = liveKey(e);
                Object value = held(values[e]);
                if (key != null && value != null) {
                    copy.add(copy.holdKey(key), copy.holdValue(value), hashes[e]);
                }
            }
        }
        return copy;
    }

    /** The entries as a new vector, each key followed by its value. */
    @TruffleBoundary
    public SVector entries() {
        if (queue != null) {
            expunge();
        }
        Object[] out = new Object[size * 2];
        int j = 0;
        for (int e = 0; e < used; e++) {
            Object key = liveKey(e);
            Object value = held(values[e]);
            if (key != null && value != null) {
                out[j++] = key;
                out[j++] = value;
            }
        }
        return new SVector(j == out.length ? out : Arrays.copyOf(out, j));
    }

    /** What {@link #list} and {@link #vector} give of each entry. */
    public enum Part {
        KEYS,
        VALUES,
        PAIRS
    }

    /** The part of entry {@code e}, or null if it isn't live. */
    private Object part(Part part, int e) {
        Object key = liveKey(e);
        Object value = held(values[e]);
        if (key == null || value == null) {
            return null;
        }
        return switch (part) {
            case KEYS -> key;
            case VALUES -> value;
            case PAIRS -> new SPair(key, value);
        };
    }

    /** A new list of the keys, the values, or pairs of the two, in the table's order. */
    @TruffleBoundary
    public Object list(Part part) {
        if (queue != null) {
            expunge();
        }
        Object list = SConstant.EMPTY_LIST;
        for (int e = used - 1; e >= 0; e--) {
            Object x = part(part, e);
            if (x != null) {
                list = new SPair(x, list);
            }
        }
        return list;
    }

    /** A new list of pairs of the keys and values, in the reverse of the table's order (SRFI 250). */
    @TruffleBoundary
    public Object reverseAlist() {
        if (queue != null) {
            expunge();
        }
        Object list = SConstant.EMPTY_LIST;
        for (int e = 0; e < used; e++) {
            Object pair = part(Part.PAIRS, e);
            if (pair != null) {
                list = new SPair(pair, list);
            }
        }
        return list;
    }

    /** A new vector of the keys or the values, in the table's order (SRFI 126's and 250's). */
    @TruffleBoundary
    public SVector vector(Part part) {
        if (queue != null) {
            expunge();
        }
        Object[] out = new Object[size];
        int j = 0;
        for (int e = 0; e < used; e++) {
            Object x = part(part, e);
            if (x != null) {
                out[j++] = x;
            }
        }
        return new SVector(j == out.length ? out : Arrays.copyOf(out, j));
    }

    // ---- Positions: SRFI 250's cursors ---------------------------------------------------------------

    /** The position of the first entry, or -1. */
    @TruffleBoundary
    public int firstPosition() {
        if (queue != null) {
            expunge();
        }
        return nextPosition(first - 1);
    }

    /** The position of the last entry, or -1. */
    @TruffleBoundary
    public int lastPosition() {
        if (queue != null) {
            expunge();
        }
        return previousPosition(end);
    }

    /** The position of the first entry after {@code position}, or -1. */
    @TruffleBoundary
    public int nextPosition(int position) {
        for (int e = Math.max(position + 1, first); e < end; e++) {
            if (liveKey(e) != null) {
                return e;
            }
        }
        return -1;
    }

    /** The position of the last entry before {@code position}, or -1. */
    @TruffleBoundary
    public int previousPosition(int position) {
        for (int e = Math.min(position, end) - 1; e >= first; e--) {
            if (liveKey(e) != null) {
                return e;
            }
        }
        return -1;
    }

    /** Whether {@code position} is an entry's. */
    public boolean isPosition(int position) {
        return position >= 0 && position < used && keys[position] != null;
    }

    /** The key of the entry at {@code position}, an entry's ({@link #isPosition}), or null if it was collected. */
    @TruffleBoundary
    public Object keyAt(int position) {
        return liveKey(position);
    }

    /** The value of the entry at {@code position}, an entry's, or null if its key or value was collected. */
    @TruffleBoundary
    public Object valueAt(int position) {
        return liveKey(position) == null ? null : held(values[position]);
    }

    /** Sets the value of the entry at {@code position}, an entry's. */
    @TruffleBoundary
    public void setValueAt(int position, Object value) {
        release(values[position]);
        values[position] = holdValue(value);
    }

    // Interop (design.md D10): a table is opaque, a value with a meta object and a display string.

    @ExportMessage
    boolean hasLanguageId() {
        return true;
    }

    @ExportMessage
    String getLanguageId() {
        return SchemeLanguage.ID;
    }

    @ExportMessage
    boolean hasMetaObject() {
        return true;
    }

    @ExportMessage
    Object getMetaObject() {
        return SchemeType.HASH_TABLE;
    }

    @ExportMessage
    Object toDisplayString(@SuppressWarnings("unused") boolean allowSideEffects) {
        return InteropValues.display(this);
    }
}
