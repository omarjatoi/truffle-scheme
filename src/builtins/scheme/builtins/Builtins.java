package scheme.builtins;

import java.util.ArrayList;
import java.util.List;

import scheme.runtime.BuiltinLibrary;
import scheme.runtime.PrimitiveSpec;

/**
 * Every primitive, from the fan-out areas and the SRFI groups (AGENTS.md "Areas", design.md D21),
 * as the internal library {@code (r7rs %primitives)} (design.md D7). Fixed: an area or a group adds
 * its primitives to its own file, never here. Every one is a leaf: none calls Scheme (AGENTS.md
 * rule 1).
 */
public final class Builtins implements BuiltinLibrary {

    @Override
    public List<PrimitiveSpec> primitives() {
        List<PrimitiveSpec> all = new ArrayList<>();
        all.addAll(NumberPrimitives.primitives());
        all.addAll(CharStringPrimitives.primitives());
        all.addAll(ListVectorPrimitives.primitives());
        all.addAll(BytevectorPrimitives.primitives());
        all.addAll(ControlPrimitives.primitives());
        all.addAll(IoPrimitives.primitives());
        all.addAll(EvalPrimitives.primitives());
        all.addAll(ProcessTimePrimitives.primitives());
        // Not an area: (graalvm polyglot)'s %-names (design.md D20).
        all.addAll(PolyglotPrimitives.primitives());
        // Not areas either: the SRFI groups' (docs/srfi.md, "Groups and order"; design.md D21).
        List<List<PrimitiveSpec>> srfiGroups = List.of(SrfiTestPrimitives.primitives(), SrfiListPrimitives.primitives(), SrfiSynPrimitives.primitives(),
                        SrfiHashPrimitives.primitives(), SrfiGenPrimitives.primitives(), SrfiNumPrimitives.primitives(), SrfiVecPrimitives.primitives(),
                        SrfiStrPrimitives.primitives(), SrfiFmtPrimitives.primitives(), SrfiRecPrimitives.primitives(), SrfiExpPrimitives.primitives(),
                        SrfiCtlPrimitives.primitives(), SrfiIoPrimitives.primitives(), SrfiArrPrimitives.primitives(), SrfiRdrPrimitives.primitives(),
                        SrfiMiscPrimitives.primitives(), SrfiThrPrimitives.primitives());
        for (List<PrimitiveSpec> group : srfiGroups) {
            for (PrimitiveSpec spec : group) {
                if (!isSrfiName(spec.name())) {
                    throw new IllegalStateException("a SRFI primitive's name is %srfi-<N>-<name> (design.md D21), not " + spec.name());
                }
            }
            all.addAll(group);
        }
        return all;
    }

    /** Whether the name is {@code %srfi-<N>-<name>}: its SRFI's number, then its own name. */
    static boolean isSrfiName(String name) {
        String prefix = "%srfi-";
        int i = prefix.length();
        while (i < name.length() && name.charAt(i) >= '0' && name.charAt(i) <= '9') {
            i++;
        }
        return name.startsWith(prefix) && i > prefix.length() && (name.charAt(prefix.length()) != '0' || i == prefix.length() + 1) && i + 1 < name.length() &&
                        name.charAt(i) == '-';
    }
}
