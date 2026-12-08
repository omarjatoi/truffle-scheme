;; SRFI 134, Immutable Deques (design.md D21; docs/srfi.md): the sample implementation, the SRFI
;; 134 repository's srfi/134.sld (commit 287fb12c08e7), Wolfgang Corcoran-Mathe's banker's deque
;; on SRFI 41's streams, from Shiro Kawai's, under their notice, which 134/ideque.scm keeps with
;; its body. Its imports and exports are that file's.
(define-library (srfi 134)
  (import (scheme base)
          (scheme case-lambda)
          (srfi 1)
          (srfi 41)
          (only (srfi 158) generator->list))
  (export ideque ideque-tabulate ideque-unfold ideque-unfold-right
          ideque? ideque-empty? ideque= ideque-any ideque-every

          ideque-front ideque-add-front ideque-remove-front
          ideque-back  ideque-add-back  ideque-remove-back

          ideque-ref
          ideque-take ideque-take-right ideque-drop ideque-drop-right
          ideque-split-at

          ideque-length ideque-append ideque-reverse
          ideque-count ideque-zip

          ideque-map ideque-filter-map
          ideque-for-each ideque-for-each-right
          ideque-fold ideque-fold-right
          ideque-append-map

          ideque-filter ideque-remove ideque-partition

          ideque-find ideque-find-right
          ideque-take-while ideque-take-while-right
          ideque-drop-while ideque-drop-while-right
          ideque-span ideque-break

          list->ideque ideque->list
          generator->ideque ideque->generator)
  (include "134/ideque.scm"))
