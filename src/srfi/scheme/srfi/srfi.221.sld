;; SRFI 221, Generator/accumulator sub-library (design.md D21; docs/srfi.md): its procedures are
;; (srfi 158)'s, as SRFI 221 recommends, so this re-exports them, and importing both is one
;; binding twice. The sample's code is src/srfi/scheme/srfi/221/221.scm, which (srfi 158)
;; includes.
(define-library (srfi 221)
  (import (srfi 158))
  (export accumulate-generated-values gdelete-duplicates genumerate
          gcompose-left gcompose-right gchoice
          generator->stream stream->generator))
