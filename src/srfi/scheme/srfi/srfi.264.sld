;; SRFI 264, String Syntax for Scheme Regular Expressions (design.md D21; docs/srfi.md): the SRFI's
;; sample implementation (Sergei Egorov, MIT), 264/ssre.scm, over (srfi 115)'s regexps and (srfi
;; 14)'s char-sets. Its library imported SRFI 39 for make-parameter, which is R7RS's (scheme
;; base)'s here (SRFI 39 is in R7RS-small, D21).
(define-library (srfi 264)
  (export ssre->sre ssre->regexp sre->ssre ssre-definitions ssre-bind ssre-unbind)
  (import (scheme base) (scheme char) (scheme cxr) (scheme write)
          (srfi 14) (srfi 115))
  (include "264/ssre.scm"))
