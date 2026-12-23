;; SRFI 226, Control Features: inspection, (srfi 226 inspection), the library the SRFI calls
;; (srfi :226 control inspection) (design.md D4, "SRFI 226 and 248", and D21; docs/srfi.md;
;; plan.md M15-59).
(define-library (srfi 226 inspection)
  (import (only (r7rs %primitives)
                %srfi-226-continuation?
                %srfi-226-non-composable-continuation?))
  (export (rename %srfi-226-continuation? continuation?)
          (rename %srfi-226-non-composable-continuation? non-composable-continuation?)))
