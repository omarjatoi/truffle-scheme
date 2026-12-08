;; SRFI 149, Basic syntax-rules template extensions (design.md D3, "Template extensions"; D18; D21;
;; docs/srfi.md): R7RS's syntax-rules here already accepts more ellipses after a pattern variable
;; in a template than in its pattern, and consecutive ellipses, with SRFI 149's meaning, so this
;; library re-exports it, the same binding as (scheme base)'s, as the SRFI asks.
(define-library (srfi 149)
  (import (only (scheme base) syntax-rules))
  (export syntax-rules))
