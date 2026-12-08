;; SRFI 38, External Representation for Data With Shared Structure (design.md D21, class b;
;; docs/srfi.md): R7RS's read, which reads datum labels, renamed; and R7RS's write-shared, which
;; labels every object that appears more than once, as SRFI 38's writer does, with SRFI 38's
;; optional third argument. SRFI 38 leaves that argument's effect unspecified, so long as the
;; output reads back; as chibi-scheme's does, a true one labels only cycles, as R7RS's write does.
(define-library (srfi 38)
  (import (scheme base) (scheme case-lambda) (scheme read) (scheme write))
  (export write-with-shared-structure write/ss
          (rename read read-with-shared-structure) (rename read read/ss))
  (begin
    (define write-with-shared-structure
      (case-lambda
        ((obj) (write-shared obj))
        ((obj port) (write-shared obj port))
        ((obj port optarg) (if optarg (write obj port) (write-shared obj port)))))
    (define write/ss write-with-shared-structure)))
