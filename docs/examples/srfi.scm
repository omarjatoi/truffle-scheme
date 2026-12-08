(import (scheme base) (scheme write) (srfi 16) (srfi define-values))

;; (srfi 16) is case-lambda; (srfi define-values) is SRFI 244 by its name.
(define area
  (case-lambda
    ((side) (* side side))
    ((width height) (* width height))))

(define-values (q r) (floor/ (area 7) (area 2 3)))
(write (list (area 3) (area 2 5) q r))
(newline)

;; cond-expand's (library ...) sees every name of a SRFI.
(write (cond-expand ((library (srfi :16 case-lambda)) 'case-lambda) (else 'none)))
(newline)
