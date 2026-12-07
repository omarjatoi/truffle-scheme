package scheme.test;

import scheme.runtime.SchemeLanguage;

/**
 * Workarounds, in tests, for the Truffle bugs docs/upstream.md records. A test class applies one
 * in its static initializer: each test class runs in a JVM of its own.
 */
public final class UpstreamWorkarounds {

    private UpstreamWorkarounds() {
    }

    /**
     * Lets {@code Context.interrupt} stop Scheme code with assertions on. An interrupt that lands
     * at the safepoint Truffle polls after a root returns fails an assertion in the generated root
     * (docs/upstream.md, "Interrupting a Bytecode DSL root as it returns";
     * {@code UpstreamInterruptTest}), and in a Scheme loop of calls most interrupts land there.
     * Without assertions, as the launcher runs, the interrupt is right. This turns them off in the
     * generated root only, which takes effect only before that class is initialized: call it from
     * the test class's static initializer.
     */
    public static void interruptsAtARootsReturn() {
        SchemeLanguage.class.getClassLoader().setClassAssertionStatus("scheme.runtime.SchemeRootNodeGen", false);
    }
}
