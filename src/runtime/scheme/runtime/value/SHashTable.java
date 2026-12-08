package scheme.runtime.value;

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
 * A hash table (SRFI 125, and SRFI 69's over it; design.md D21, "Hash tables"): a type of its own,
 * whatever its equivalence. Its entries are in arrays in the order they were added (key, value,
 * the key's hash), with an index of open addressing over them, as CPython's dictionaries since
 * 3.6: so its order is its keys' order of insertion, less those deleted, whatever their hashes. A
 * deletion leaves a hole in the arrays ({@code null}, never a Scheme value), which the next
 * rebuild compacts.
 *
 * <p>
 * A table over a built-in equivalence has its {@link Equivalence}, which hashes and compares keys
 * in Java, calling nothing ({@link #get}, {@link #put}, {@link #remove}). A table over any other
 * equivalence has none: Scheme calls its hash function and equality predicate (AGENTS.md rule 1),
 * finding a key among the {@link #candidates} stored under its hash, and then reads, sets or
 * deletes the entry of the key it found, by {@code eq?} ({@link #getStored}, {@link #putStored},
 * {@link #removeStored}). The primitives that call these (scheme.builtins.SrfiHashPrimitives) put
 * them behind a boundary, and check that the table is mutable before they change it.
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

    private boolean mutable;
    /** The entries' keys, null where one was deleted. */
    private Object[] keys;
    private Object[] values;
    private int[] hashes;
    /** Entries added since the last rebuild, deleted ones included. */
    private int used;
    /** Entries not deleted. */
    private int size;
    /** No entry before it is live: where {@link #pop} looks first. */
    private int first;
    /** EMPTY, DELETED or an entry's position; a power of two long, twice the entries' capacity. */
    private int[] index;

    public SHashTable(Equivalence equivalence, Object equality, Object hashFunction, Object typeTest, int capacity) {
        this.equivalence = equivalence;
        this.equality = equality;
        this.hashFunction = hashFunction;
        this.typeTest = typeTest;
        this.mutable = true;
        allocate(capacityFor(capacity));
    }

    private SHashTable(SHashTable table, boolean mutable) {
        this(table.equivalence, table.equality, table.hashFunction, table.typeTest, table.size);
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
    }

    /** Spreads a hash's bits over the low ones, which pick the index's slot. */
    private static int slot(int hash, int mask) {
        int h = hash * 0x9E3779B9;
        return (h ^ (h >>> 16)) & mask;
    }

    public int size() {
        return size;
    }

    public boolean isMutable() {
        return mutable;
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
            if (e >= 0 && hashes[e] == hash && equivalence.same(keys[e], key)) {
                return e;
            }
        }
    }

    /** The value of {@code key}, or {@code dflt}. */
    @TruffleBoundary
    public Object get(Object key, Object dflt) {
        int e = find(key, equivalence.hash(key));
        return e < 0 ? dflt : values[e];
    }

    /** Associates {@code value} with {@code key}. */
    @TruffleBoundary
    public void put(Object key, Object value) {
        int hash = equivalence.hash(key);
        int e = find(key, hash);
        if (e >= 0) {
            values[e] = value;
        } else {
            add(key, value, hash);
        }
    }

    /** Associates {@code value} with {@code key} if it has no association; whether it had none. */
    @TruffleBoundary
    public boolean putIfAbsent(Object key, Object value) {
        int hash = equivalence.hash(key);
        if (find(key, hash) >= 0) {
            return false;
        }
        add(key, value, hash);
        return true;
    }

    /** Deletes the association of {@code key}; whether there was one. */
    @TruffleBoundary
    public boolean remove(Object key) {
        int e = find(key, equivalence.hash(key));
        if (e < 0) {
            return false;
        }
        delete(e);
        return true;
    }

    // ---- Other equivalences: Scheme compares the keys --------------------------------------------

    /** The keys stored under {@code hash}, as a new list, for Scheme to compare with its key. */
    @TruffleBoundary
    public Object candidates(int hash) {
        Object list = SConstant.EMPTY_LIST;
        int mask = index.length - 1;
        for (int i = slot(hash, mask);; i = (i + 1) & mask) {
            int e = index[i];
            if (e == EMPTY) {
                return list;
            }
            if (e >= 0 && hashes[e] == hash) {
                list = new SPair(keys[e], list);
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
            if (e >= 0 && hashes[e] == hash && Intrinsics.eq(keys[e], stored)) {
                return e;
            }
        }
    }

    /** The value of the stored key {@code stored}, whose hash is {@code hash}, or {@code dflt}. */
    @TruffleBoundary
    public Object getStored(Object stored, int hash, Object dflt) {
        int e = findStored(stored, hash);
        return e < 0 ? dflt : values[e];
    }

    /**
     * Associates {@code value} with the stored key {@code key}, or adds {@code key} under
     * {@code hash}: Scheme found no key its equality calls the same.
     */
    @TruffleBoundary
    public void putStored(Object key, int hash, Object value) {
        int e = findStored(key, hash);
        if (e >= 0) {
            values[e] = value;
        } else {
            add(key, value, hash);
        }
    }

    /** Deletes the entry of the stored key {@code stored}; whether there was one. */
    @TruffleBoundary
    public boolean removeStored(Object stored, int hash) {
        int e = findStored(stored, hash);
        if (e < 0) {
            return false;
        }
        delete(e);
        return true;
    }

    // ---- Entries -----------------------------------------------------------------------------------

    private void add(Object key, Object value, int hash) {
        if (used == keys.length) {
            rebuild(capacityFor(size * 2));
        }
        int e = used++;
        keys[e] = key;
        values[e] = value;
        hashes[e] = hash;
        size++;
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
            if (oldKeys[e] != null) {
                add(oldKeys[e], oldValues[e], oldHashes[e]);
            }
        }
    }

    /** Deletes every entry. */
    @TruffleBoundary
    public void clear() {
        allocate(MIN_CAPACITY);
    }

    /**
     * Deletes the first entry, and returns its key and value, or null if there is none.
     */
    @TruffleBoundary
    public Object[] pop() {
        for (int e = first; e < used; e++) {
            if (keys[e] != null) {
                Object[] entry = {keys[e], values[e]};
                delete(e);
                first = e + 1;
                return entry;
            }
        }
        return null;
    }

    /** A new table with this one's equivalence and, unless {@code empty}, its entries. */
    @TruffleBoundary
    public SHashTable copy(boolean copyMutable, boolean empty) {
        SHashTable copy = new SHashTable(this, copyMutable);
        if (!empty) {
            for (int e = 0; e < used; e++) {
                if (keys[e] != null) {
                    copy.add(keys[e], values[e], hashes[e]);
                }
            }
        }
        return copy;
    }

    /** The entries as a new vector, each key followed by its value. */
    @TruffleBoundary
    public SVector entries() {
        Object[] out = new Object[size * 2];
        int j = 0;
        for (int e = 0; e < used; e++) {
            if (keys[e] != null) {
                out[j++] = keys[e];
                out[j++] = values[e];
            }
        }
        return new SVector(out);
    }

    /** What {@link #list} lists of each entry. */
    public enum Part {
        KEYS,
        VALUES,
        PAIRS
    }

    /** A new list of the keys, the values, or pairs of the two, in the table's order. */
    @TruffleBoundary
    public Object list(Part part) {
        Object list = SConstant.EMPTY_LIST;
        for (int e = used - 1; e >= 0; e--) {
            if (keys[e] != null) {
                Object item = switch (part) {
                    case KEYS -> keys[e];
                    case VALUES -> values[e];
                    case PAIRS -> new SPair(keys[e], values[e]);
                };
                list = new SPair(item, list);
            }
        }
        return list;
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
