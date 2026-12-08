;; SRFI 158, Generators and Accumulators (design.md D21; docs/srfi.md): the sample, from the SRFI
;; 158 repository, under the SRFI's MIT licence, in 158/158.scm; and SRFI 221's additions, its
;; sample from the SRFI 221 repository in 221/221.scm, which SRFI 221 recommends (srfi 158)
;; export, and (srfi 221) re-exports. Each file keeps its notice and says what changed. 221's
;; generator->stream and stream->generator are over (srfi 41)'s streams.
(define-library (srfi 158)
  (import (scheme base)
          (scheme case-lambda)
          (only (srfi 41) stream-lambda stream-cons stream-take-while stream-null? stream-car
                stream-cdr))
  (export generator circular-generator make-iota-generator make-range-generator
          make-coroutine-generator list->generator vector->generator
          reverse-vector->generator string->generator
          bytevector->generator
          make-for-each-generator make-unfold-generator)
  (export gcons* gappend gcombine gfilter gremove
          gtake gdrop gtake-while gdrop-while
          gflatten ggroup gmerge gmap gstate-filter
          gdelete gdelete-neighbor-dups gindex gselect)
  (export generator->list generator->reverse-list
          generator->vector generator->vector!  generator->string
          generator-fold generator-map->list generator-for-each generator-find
          generator-count generator-any generator-every generator-unfold)
  (export make-accumulator count-accumulator list-accumulator
          reverse-list-accumulator vector-accumulator
          reverse-vector-accumulator vector-accumulator!
          string-accumulator bytevector-accumulator bytevector-accumulator!
          sum-accumulator product-accumulator)
  ;; SRFI 221's.
  (export accumulate-generated-values gdelete-duplicates genumerate
          gcompose-left gcompose-right gchoice
          generator->stream stream->generator)
  (include "158/158.scm" "221/221.scm"))
