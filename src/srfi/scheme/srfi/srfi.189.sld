;; SRFI 189, Maybe and Either: optional container types (design.md D21, "Boxes"; docs/srfi.md;
;; plan.md M15-52): the SRFI's sample implementation, 189/189.scm, unchanged, its Justs, Lefts and
;; Rights records of its own over a list of their values. The sample's library imports (srfi 1),
;; and (srfi 145)'s assume where there is one, as here, so its assumptions are checked.
(define-library (srfi 189)
  (import (scheme base)
          (scheme case-lambda)
          (srfi 1)
          (srfi 145))
  (export maybe? either? just nothing left right nothing? just? maybe= left?
          right? either= either-swap

          maybe-ref maybe-ref/default either-ref either-ref/default

          maybe-join maybe-bind maybe-compose either-join either-bind
          either-compose

          maybe-length maybe-filter maybe-remove either-length
          either-filter either-remove
          maybe-sequence either-sequence

          maybe->either either->maybe list->just list->right maybe->list
          either->list maybe->truth either->truth truth->maybe maybe->values
          maybe->two-values values->maybe either->values values->either
          two-values->maybe maybe-for-each either-for-each maybe->generation
          generation->maybe list->left list->maybe list->either
          maybe->list-truth either->list-truth list-truth->maybe
          list-truth->either truth->either
          either->generation generation->either
          exception->either either-guard

          maybe-map maybe-fold maybe-unfold either-map either-fold
          either-unfold

          tri-not tri=? tri-and tri-or tri-merge

          maybe-and maybe-or maybe-let* either-and either-or either-let*
          maybe-let*-values either-let*-values
          maybe-if)
  (include "189/189.scm"))
