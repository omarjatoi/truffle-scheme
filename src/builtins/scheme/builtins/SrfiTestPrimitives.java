package scheme.builtins;

import java.util.List;

import scheme.runtime.PrimitiveSpec;

/**
 * The Java primitives of the SRFI group TEST (docs/srfi.md, "Groups and order"; AGENTS.md "Areas").
 * Each is named {@code %srfi-<N>-<name>}, for its SRFI's number, and its library renames it on
 * export (design.md D21). Leaves only, as every primitive (AGENTS.md rule 1).
 */
final class SrfiTestPrimitives {

    private SrfiTestPrimitives() {
    }

    /** This group's primitives, as {@code Builtins} registers them. */
    static List<PrimitiveSpec> primitives() {
        return List.of();
    }
}
