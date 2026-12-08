"""JUnit tests in the pinned JDK, without Python: `unit_tests` makes a library, a module and a test
per mode for each class (bazel/jvm_test.bzl junit_test)."""

load("@rules_java//java:defs.bzl", "java_library")
load("//bazel:java.bzl", "BYTECODE_ROOT_JAVACOPTS", "SCHEME_JAVACOPTS")
load("//bazel:java_module.bzl", "java_module_jar")
load("//bazel:jvm_test.bzl", "junit_test")

# Truffle's expensive assertions, which since GraalVM 25.6 -ea (bazel/jvm_test.bzl) no longer turns
# on by itself (GR-80770): among them, that a context reference is read with a node of its own
# language, and that a Bytecode DSL root's bytecode is valid each time it is built. The compile and
# torture modes run with them, as tests/driver's do (Launch.ASSERTION_VM_ARGS): measured on the
# executors, they cost these tests no time beyond the runs' noise (plan.md M13-13).
_DETAILED_ASSERTIONS = "-Dtruffle.DetailedAssertions=true"

# mode: (JVM options, size, tags). The JIT's background compiler threads take a second core.
_UNIT_MODES = {
    "jit": ([], "medium", ["cpu:2"]),
    "compile": ([
        "-Dpolyglot.engine.AllowExperimentalOptions=true",
        "-Dpolyglot.engine.CompileImmediately=true",
        "-Dpolyglot.engine.BackgroundCompilation=false",
        "-Dpolyglot.engine.CompilationFailureAction=Throw",
        # No on-stack replacement: with synchronous compilation, Truffle 25.6's OSR deadlocks when it
        # splits a call in the loop (docs/upstream.md, UpstreamOsrSplitDeadlockTest).
        "-Dpolyglot.engine.OSR=false",
        # No return-type speculation: a target compiled before any call of it returned in the
        # interpreter never checks its profile, which such a call can still set (docs/upstream.md,
        # UpstreamUncheckedReturnProfileTest).
        "-Dpolyglot.engine.ReturnTypeSpeculation=false",
        # A deopt may repeat once: a recursion that deopts at a level it inlined is compiled again,
        # synchronously, into the same graph before its interpreter reaches the profile
        # (docs/upstream.md, UpstreamRecursiveDeoptCycleTest).
        "-Dpolyglot.compiler.DeoptCycleDetectionAllowedRepeats=1",
        # No argument type speculation: a type only compiled code passes, at a call in a level it
        # inlined, is never profiled, and every compilation takes the same trap (docs/upstream.md,
        # UpstreamUnprofiledArgumentTest).
        "-Dpolyglot.engine.ArgumentTypeSpeculation=false",
        _DETAILED_ASSERTIONS,
    ], "large", []),
    # Torture (the constant option scheme.Torture, design.md D17 "Constant options").
    "torture": (["-Dpolyglot.scheme.Torture=shared", _DETAILED_ASSERTIONS], "medium", ["cpu:2"]),
    # Torture whose captures stay owned, so the frames are resumed in place (design.md "Owned
    # segments"); what a continuation reaches is still copied and checked.
    "torture_owned": (["-Dpolyglot.scheme.Torture=owned", _DETAILED_ASSERTIONS], "medium", ["cpu:2"]),
}

def unit_tests(name, tests, support, kinds, resources = {}, extra_srcs = {}):
    """For each test class (a file of `tests`), its library, its module (scheme.test, or
    scheme.test.upstream) and a test per mode, `<name>_<mode>_<Class>`, so editing one test class
    reruns only its tests. `kinds[Class]` is what it needs, "full" by default:

      full      the language and the launcher (//:launcher_module), and `support` (in its module)
      polyglot  full, and a second Truffle language, test-only (//bazel:test_languages, design.md D20)
      core      only the runtime and the reader (:core_module)
      upstream  only Truffle (tests/scheme/test/upstream)
      upstream_tools  upstream, and GraalVM's tools on the module path (//bazel:tools_modules), which
                its tests drive through their options

    `resources[Class]`: files the class reads as resources (from the `tests/` root);
    `extra_srcs[Class]`: other test classes it uses."""
    kinds_deps = {
        "core": (["//src/reader", "//src/runtime"], [":core_module"], ["org.graalvm.polyglot", "org.graalvm.truffle", "scheme"]),
        # jdk.management: the threads' allocation counters (TailCallCacheTest).
        "full": ([":" + support, "//src/compiler", "//src/launcher", "//src/reader", "//src/runtime"], ["//:launcher_module"],
                 ["jdk.management", "org.graalvm.polyglot", "org.graalvm.truffle", "scheme", "scheme.launcher"]),
        "polyglot": ([":" + support, "//src/compiler", "//src/launcher", "//src/reader", "//src/runtime"], ["//:launcher_module", "//bazel:test_languages"],
                     ["org.graalvm.polyglot", "org.graalvm.truffle", "scheme", "scheme.launcher"]),
        "upstream": ([], ["//bazel:truffle_modules"], ["org.graalvm.polyglot", "org.graalvm.truffle"]),
        "upstream_tools": ([], ["//bazel:truffle_modules", "//bazel:tools_modules"], ["org.graalvm.polyglot", "org.graalvm.truffle"]),
    }
    by_mode = {mode: [] for mode in _UNIT_MODES}
    for src in tests:
        cls = src.removesuffix(".java").rsplit("/", 1)[-1]
        kind = kinds.get(cls, "full")
        package = src.removesuffix(".java").rsplit("/", 1)[0].replace("/", ".")
        deps, module_deps, requires = kinds_deps[kind]
        srcs = [src] + extra_srcs.get(cls, []) + ([f for f in native.glob(["scheme/test/upstream/*.java"]) if not f.endswith("Test.java")] if kind.startswith("upstream") else [])
        java_library(
            name = "%s_lib_%s" % (name, cls),
            srcs = srcs,
            # The upstream tests' UpstreamRoot is a Bytecode DSL root.
            javacopts = BYTECODE_ROOT_JAVACOPTS if kind.startswith("upstream") else SCHEME_JAVACOPTS,
            resource_strip_prefix = native.package_name() if cls in resources else None,
            resources = resources.get(cls, []),
            deps = deps + [
                "//bazel:truffle_dsl_processor",
                "@jvm//:junit_junit",
                "@jvm//:org_graalvm_polyglot_polyglot",
                "@jvm//:org_graalvm_truffle_truffle_api",
            ],
        )
        java_module_jar(
            name = "%s_module_%s" % (name, cls),
            exports = [package + " to junit"],
            jar_name = "%s_module_%s" % (name, cls),
            libs = [":%s_lib_%s" % (name, cls)] + ([":" + support] if kind in ("full", "polyglot") else []),
            module_name = "scheme.test",
            testonly = kind == "polyglot",
            opens = [package + " to junit"],
            requires = ["junit"] + requires,
            deps = module_deps + ["@jvm//:junit_junit"],
        )
        for mode, (flags, size, tags) in _UNIT_MODES.items():
            test = "%s_%s_%s" % (name, mode, cls)
            junit_test(
                name = test,
                # Only Truffle runs the upstream tests: the language isn't there, so its options
                # (the tortures' scheme.Torture) would be unknown ones, which Truffle refuses.
                jvm_flags = [f for f in flags if not f.startswith("-Dpolyglot.scheme.")] if kind.startswith("upstream") else flags,
                module = ":%s_module_%s" % (name, cls),
                size = size,
                tags = tags,
                test_class = "%s.%s" % (package, cls),
            )
            by_mode[mode].append(test)
    for mode, tests_of_mode in by_mode.items():
        native.test_suite(name = "%s_%s" % (name, mode), tests = tests_of_mode)
    native.test_suite(name = name, tests = ["%s_%s" % (name, mode) for mode in _UNIT_MODES])
