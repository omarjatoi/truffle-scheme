;; SRFI 226, Control Features: continuations, (srfi 226 continuation), the library the SRFI calls
;; (srfi :226 control continuations) (design.md D4, "SRFI 226 and 248", and D21; docs/srfi.md;
;; plan.md M15-59). call/cc, call-with-current-continuation and dynamic-wind are R7RS's. Without
;; &continuation, as (srfi 226 prompt) says.
(define-library (srfi 226 continuation)
  (import (scheme base)
          (only (srfi 226 prompt)
                make-continuation-violation continuation-violation?
                continuation-violation-prompt-tag call-with-continuation-prompt)
          (only (r7rs %prelude) %rewind)
          (rename (only (r7rs %primitives)
                        %current-dynamic-env
                        %continuation-here
                        %continuation-dynamic-env
                        %srfi-226-barrier-tag
                        %srfi-226-continuation-of
                        %srfi-226-call-in
                        %srfi-226-non-composable-continuation?
                        %srfi-226-call-with-non-composable-continuation
                        %srfi-226-call-with-composable-continuation
                        %srfi-226-continuation-prompt-available?)
                  (%srfi-226-barrier-tag %barrier-tag)
                  (%srfi-226-continuation-of %continuation-of)
                  (%srfi-226-call-in %call-in)
                  (%srfi-226-non-composable-continuation? non-composable-continuation?)
                  (%srfi-226-call-with-non-composable-continuation
                   call-with-non-composable-continuation)
                  (%srfi-226-call-with-composable-continuation call-with-composable-continuation)
                  (%srfi-226-continuation-prompt-available? continuation-prompt-available?)))
  (export make-continuation-violation
          continuation-violation?
          continuation-violation-prompt-tag
          call-with-non-composable-continuation
          call-with-current-continuation
          call/cc
          call-with-composable-continuation
          call-in-continuation
          call-in
          return-to
          call-with-continuation-barrier
          continuation-prompt-available?
          dynamic-wind
          unwind-protect)
  (include "226/continuation.scm"))
