;; SRFI 251, Mixing groups of definitions with expressions within bodies (design.md D14, "Groups of
;; definitions"; D21; docs/srfi.md): the SRFI defines no binding, only bodies, which are its own
;; with or without this import: D14's one recursive scope over the whole body, a group that
;; defines again what an earlier group defined nesting its scope. The library says a program
;; relies on them, to (import (srfi 251)) and cond-expand's (library (srfi 251)).
(define-library (srfi 251)
  (export))
