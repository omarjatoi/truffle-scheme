;; A fixture (tests/srfi-ours/README.md): a test that runs only in parts, as it uses the
;; (chibi test) its part programs import; run whole, it fails.
(import (scheme base))
(test-begin "fixture 9011")
(test-group "a" (test 1 1))
(test-group "b" (test 2 2) (test 3 3))
(test-end)
