;; SRFI 206, Auxiliary Syntax Keywords (design.md D3, "Auxiliary syntax keywords"; D21;
;; docs/srfi.md): the expander's core form define-auxiliary-syntax, imported from
;; (r7rs %primitives) under a SRFI primitive's name and renamed here; and auxiliary-syntax-name,
;; SRFI 213's property key, which with no SRFI 213 (D21) is the auxiliary syntax of that name.
;; (srfi 206 all) is no file: Libraries gives an import set of it the auxiliary syntax of each
;; name it lists.
(define-library (srfi 206)
  (import (rename (only (r7rs %primitives) %srfi-206-define-auxiliary-syntax)
                  (%srfi-206-define-auxiliary-syntax define-auxiliary-syntax)))
  (export define-auxiliary-syntax auxiliary-syntax-name)
  (begin
    (define-auxiliary-syntax auxiliary-syntax-name)))
