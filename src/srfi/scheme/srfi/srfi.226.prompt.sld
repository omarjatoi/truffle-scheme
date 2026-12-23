;; SRFI 226, Control Features: continuation prompts, (srfi 226 prompt), the library the SRFI calls
;; (srfi :226 control prompts) (design.md D4, "SRFI 226 and 248", and D21; docs/srfi.md; plan.md
;; M15-59). The prompts are the runtime's.
;;
;; Not here yet: &continuation, the condition type, which is SRFI 35's to make (plan.md M15-51).
;; Until then a violation is an error object, whose one irritant is the prompt tag, and
;; make-continuation-violation, continuation-violation? and continuation-violation-prompt-tag are
;; its constructor, predicate and accessor.
(define-library (srfi 226 prompt)
  (import (scheme base)
          (scheme case-lambda)
          (only (r7rs %prelude) %rewind)
          (rename (only (r7rs %primitives)
                        %call-with-prompt
                        %current-dynamic-env
                        %srfi-226-use-prompts!
                        %srfi-226-mark-prompt
                        %srfi-226-aborted
                        %srfi-226-abort-env
                        %srfi-226-abort
                        %srfi-226-make-continuation-violation
                        %srfi-226-continuation-violation?
                        %srfi-226-continuation-violation-prompt-tag
                        %srfi-226-make-continuation-prompt-tag
                        %srfi-226-default-continuation-prompt-tag
                        %srfi-226-continuation-prompt-tag?)
                  (%srfi-226-mark-prompt %mark-prompt)
                  (%srfi-226-aborted %aborted)
                  (%srfi-226-abort-env %abort-env)
                  (%srfi-226-abort %abort)
                  (%srfi-226-make-continuation-violation make-continuation-violation)
                  (%srfi-226-continuation-violation? continuation-violation?)
                  (%srfi-226-continuation-violation-prompt-tag continuation-violation-prompt-tag)
                  (%srfi-226-make-continuation-prompt-tag make-continuation-prompt-tag)
                  (%srfi-226-default-continuation-prompt-tag default-continuation-prompt-tag)
                  (%srfi-226-continuation-prompt-tag? continuation-prompt-tag?)))
  (export make-continuation-violation
          continuation-violation?
          continuation-violation-prompt-tag
          make-continuation-prompt-tag
          default-continuation-prompt-tag
          continuation-prompt-tag?
          call-with-continuation-prompt
          abort-current-continuation)
  ;; From here on the runtime looks for prompts, and call/cc always captures.
  (begin (%srfi-226-use-prompts!))
  (include "226/prompt.scm"))
