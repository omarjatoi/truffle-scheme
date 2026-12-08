;; SRFI 95, Sorting and Merging (design.md D21; docs/srfi.md): its own bindings, with its argument
;; order (the sequence first, then less?, then an optional key), over SRFI 132's stable merge
;; sorts and merges, so the two libraries share one implementation (95/sort.scm says how).
(define-library (srfi 95)
  (export sorted? merge merge! sort sort!)
  (import (scheme base)
          (scheme complex)
          (srfi 132))
  (include "95/sort.scm"))
