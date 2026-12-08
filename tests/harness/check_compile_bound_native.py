"""Test: the native launcher's library fails to build past its bound on runtime-compiled methods, and
its count stays at least a floor under that bound (design.md D17, "Runtime-compiled methods").

The arguments are //:schemevm_over_bound's log (native-image's output and exit status, building
//:schemevm with the bound lowered), how much that build lowers the bound by, and the floor. It
passes when native-image refused the build because the image's runtime-compiled methods are more
than the lowered bound, and the count it printed is at least the floor under the real bound: below
it, the PR that brought the count there raises the language's share (D17)."""

import re
import sys

from harness import check, log, rlocation, tail

REFUSAL = re.compile(r'Number of methods for runtime compilation exceeds the allowed limit: (\d+) > (\d+)')
STATUS = re.compile(r'native-image exit status: (\d+)')


def compile_bound_native(path, lowered_by, floor):
    with open(rlocation(path), encoding='utf-8') as f:
        output = f.read()
    status = STATUS.findall(output)
    refusal = REFUSAL.search(output)
    check(status and status[-1] != '0' and refusal,
          'native-image should have refused the build past its bound on runtime-compiled methods; it ended with:\n' +
          tail(output, 20))
    count, lowered = (int(n) for n in refusal.groups())
    bound = lowered + lowered_by
    log(f'ok   native-image refused {count} runtime-compiled methods over a bound of {lowered} '
        f'(exit status {status[-1]})')
    margin = bound - count
    check(margin >= floor,
          f'{count} runtime-compiled methods leave {margin} under //:scheme-native\'s bound of {bound}, '
          f'less than the floor of {floor}: raise the language\'s share (-H:MaxRuntimeCompileMethods in '
          'src/runtime/META-INF/native-image/org.r7rs/scheme/native-image.properties) by hundreds, to a '
          'margin of about 300, with the per-class diff of -H:+PrintRuntimeCompileMethods\'s lists as '
          'the evidence (design.md D17, "Runtime-compiled methods")')
    log(f'ok   {count} runtime-compiled methods, {margin} under the bound of {bound} (floor {floor})')


if __name__ == '__main__':
    compile_bound_native(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]))
