package scheme.test.upstream;

import com.oracle.truffle.api.bytecode.BytecodeRootNode;
import com.oracle.truffle.api.bytecode.GenerateBytecode;
import com.oracle.truffle.api.bytecode.Operation;
import com.oracle.truffle.api.dsl.Specialization;
import com.oracle.truffle.api.frame.FrameDescriptor;
import com.oracle.truffle.api.nodes.RootNode;

/**
 * A Bytecode DSL root that can yield and has boxing elimination for {@code long}, for
 * UpstreamResumedOperandTest (docs/upstream.md).
 */
@GenerateBytecode(languageClass = UpstreamLanguage.class, enableYield = true, boxingEliminationTypes = {long.class})
public abstract class UpstreamUnboxedYieldRoot extends RootNode implements BytecodeRootNode {

    protected UpstreamUnboxedYieldRoot(UpstreamLanguage language, FrameDescriptor frameDescriptor) {
        super(language, frameDescriptor);
    }

    @Override
    public String getName() {
        return "unboxed-yield";
    }

    @Override
    public String toString() {
        return getName();
    }

    /** Adds two {@code long}s: once it has run, it reads its operands unboxed. */
    @Operation
    public static final class Add {
        @Specialization
        static long doLong(long a, long b) {
            return a + b;
        }
    }

    /** A boxed {@code Long} unboxed: the yield's value, which is an object, as a {@code long}. */
    @Operation
    public static final class Unbox {
        @Specialization
        static long doLong(Object value) {
            return (Long) value;
        }
    }
}
