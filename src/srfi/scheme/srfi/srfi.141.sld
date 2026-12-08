;; SRFI 141, Integer division (docs/srfi.md; plan.md M15-32): six division operators, each a family
;; of three procedures, <op>/ (the quotient and the remainder), <op>-quotient and <op>-remainder.
;; The floor and truncate families are R7RS's, re-exported (design.md D21). The ceiling, round,
;; Euclidean and balanced ones are Java primitives (SrfiNumPrimitives): a specialization on fixnums,
;; and exact integers of any size and inexact integers behind it, the result inexact if an argument
;; is, as SRFI 141 says. An argument that is no integer, or a zero denominator, is an error, raised
;; (SRFI 141: "It is an error if any of the arguments are not integers"). Ours: the sample's
;; srfi-141-impl.scm, by Taylor R. Campbell and William D Clinger, computed them in Scheme over R7RS's
;; quotient and remainder.
(define-library (srfi 141)
  (import (scheme base)
          (rename (only (r7rs %primitives)
                        %srfi-141-ceiling/ %srfi-141-ceiling-quotient %srfi-141-ceiling-remainder
                        %srfi-141-round/ %srfi-141-round-quotient %srfi-141-round-remainder
                        %srfi-141-euclidean/ %srfi-141-euclidean-quotient
                        %srfi-141-euclidean-remainder %srfi-141-balanced/
                        %srfi-141-balanced-quotient %srfi-141-balanced-remainder)
                  (%srfi-141-ceiling/ ceiling/)
                  (%srfi-141-ceiling-quotient ceiling-quotient)
                  (%srfi-141-ceiling-remainder ceiling-remainder)
                  (%srfi-141-round/ round/)
                  (%srfi-141-round-quotient round-quotient)
                  (%srfi-141-round-remainder round-remainder)
                  (%srfi-141-euclidean/ euclidean/)
                  (%srfi-141-euclidean-quotient euclidean-quotient)
                  (%srfi-141-euclidean-remainder euclidean-remainder)
                  (%srfi-141-balanced/ balanced/)
                  (%srfi-141-balanced-quotient balanced-quotient)
                  (%srfi-141-balanced-remainder balanced-remainder)))
  (export ceiling/ ceiling-quotient ceiling-remainder)
  (export floor/ floor-quotient floor-remainder)
  (export truncate/ truncate-quotient truncate-remainder)
  (export round/ round-quotient round-remainder)
  (export euclidean/ euclidean-quotient euclidean-remainder)
  (export balanced/ balanced-quotient balanced-remainder))
