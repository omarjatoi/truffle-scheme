;; SRFI 117, Queues based on lists (design.md D21; docs/srfi.md): the sample implementation, from
;; the SRFI 117 repository's list-queues/list-queues-impl.scm (commit 544dfba159ce), under its
;; BSD-3-Clause notice (the repository's LICENSES/BSD-3-Clause.txt), which 117/list-queues-impl.scm
;; keeps with what changed. Its exports are the repository's list-queues.sld's.
(define-library (srfi 117)
  (import (scheme base) (scheme case-lambda))
  (export make-list-queue list-queue list-queue-copy list-queue-unfold list-queue-unfold-right
          list-queue? list-queue-empty?
          list-queue-front list-queue-back list-queue-list list-queue-first-last
          list-queue-add-front! list-queue-add-back! list-queue-remove-front! list-queue-remove-back!
          list-queue-remove-all! list-queue-set-list!
          list-queue-append list-queue-append! list-queue-concatenate
          list-queue-map list-queue-map! list-queue-for-each)
  (include "117/list-queues-impl.scm"))
