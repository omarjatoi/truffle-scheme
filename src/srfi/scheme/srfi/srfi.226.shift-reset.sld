;; SRFI 226, Control Features: shift and reset, (srfi 226 shift-reset), the library the SRFI calls
;; (srfi :226 control shift-reset) (design.md D4, "SRFI 226 and 248", and D21; docs/srfi.md;
;; plan.md M15-59).
(define-library (srfi 226 shift-reset)
  (import (scheme base)
          (only (srfi 226 prompt)
                default-continuation-prompt-tag call-with-continuation-prompt
                abort-current-continuation)
          (only (srfi 226 continuation) call-with-composable-continuation))
  (export reset-at shift-at reset shift)
  (begin
    (define-syntax reset-at
      (syntax-rules ()
        ((reset-at prompt-tag body1 body2 ...)
         (call-with-continuation-prompt (lambda () body1 body2 ...) prompt-tag))))

    (define-syntax shift-at
      (syntax-rules ()
        ((shift-at prompt-tag k body1 body2 ...)
         (%shift prompt-tag (lambda (k) body1 body2 ...)))))

    (define-syntax reset
      (syntax-rules ()
        ((reset body1 body2 ...)
         (reset-at (default-continuation-prompt-tag) body1 body2 ...))))

    (define-syntax shift
      (syntax-rules ()
        ((shift k body1 body2 ...)
         (shift-at (default-continuation-prompt-tag) k body1 body2 ...))))

    (define (%shift prompt-tag receiver)
      (call-with-composable-continuation
       (lambda (c)
         (abort-current-continuation prompt-tag
           (lambda ()
             (receiver (lambda args (reset-at prompt-tag (apply c args)))))))
       prompt-tag))))
