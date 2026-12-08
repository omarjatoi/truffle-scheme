;; SRFI 41, Streams: its primitive layer, the library the SRFI names (streams primitive), as (srfi 41
;; primitive) (design.md D21). Philip L. Bewig's sample, under its MIT-style notice, which
;; 41/primitive.scm keeps and says what changed.
(define-library (srfi 41 primitive)
  (import (scheme base) (scheme lazy))
  (export stream-null stream-cons stream? stream-null? stream-pair?
          stream-car stream-cdr stream-lambda)
  (include "41/primitive.scm"))
