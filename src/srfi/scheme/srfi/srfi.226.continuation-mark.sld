;; SRFI 226, Control Features: continuation marks, (srfi 226 continuation-mark), the library the
;; SRFI calls (srfi :226 control continuation-marks) (design.md D4, "SRFI 226 and 248", and D21;
;; docs/srfi.md; plan.md M15-59). The marks are the runtime's: with-continuation-mark tail-calls
;; %mark-frame, which marks the frame that waits for the expression's value. Without &continuation,
;; as (srfi 226 prompt) says.
(define-library (srfi 226 continuation-mark)
  (import (scheme base)
          (scheme case-lambda)
          (only (srfi 226 prompt)
                make-continuation-violation continuation-violation?
                continuation-violation-prompt-tag)
          (rename (only (r7rs %primitives)
                        %mark-frame
                        %immediate-mark
                        %srfi-226-continuation-marks
                        %srfi-226-current-continuation-marks
                        %srfi-226-continuation-mark-set?
                        %srfi-226-continuation-mark-set->list
                        %srfi-226-continuation-mark-set->list*
                        %srfi-226-continuation-mark-set-first)
                  (%srfi-226-continuation-marks continuation-marks)
                  (%srfi-226-current-continuation-marks current-continuation-marks)
                  (%srfi-226-continuation-mark-set? continuation-mark-set?)
                  (%srfi-226-continuation-mark-set->list continuation-mark-set->list)
                  (%srfi-226-continuation-mark-set->list* continuation-mark-set->list*)
                  (%srfi-226-continuation-mark-set-first continuation-mark-set-first)))
  (export make-continuation-violation
          continuation-violation?
          continuation-violation-prompt-tag
          with-continuation-mark
          with-continuation-marks
          call-with-immediate-continuation-mark
          continuation-marks
          current-continuation-marks
          continuation-mark-set?
          continuation-mark-set->list
          continuation-mark-set->list*
          continuation-mark-set->iterator
          continuation-mark-set-first
          make-continuation-mark-key
          continuation-mark-key?)
  (begin
    (define-syntax with-continuation-mark
      (syntax-rules ()
        ((_ key value expression)
         (%mark-frame key value (lambda () expression)))))

    (define-syntax with-continuation-marks
      (syntax-rules ()
        ((_ ((key value) ...) body1 body2 ...)
         (%mark-all (list (cons key value) ...) (lambda () body1 body2 ...)))))

    (define (%mark-all marks thunk)
      (if (null? marks)
          (thunk)
          (%mark-frame (caar marks) (cdar marks) (lambda () (%mark-all (cdr marks) thunk)))))

    (define call-with-immediate-continuation-mark
      (case-lambda
        ((key proc) (call-with-immediate-continuation-mark key proc #f))
        ((key proc default)
         (if (procedure? proc)
             (%immediate-mark key default proc)
             (error "call-with-immediate-continuation-mark: argument 2 is not a procedure" proc)))))

    ;; The SRFI's definition.
    (define (continuation-mark-set->iterator . args)
      (let iterator ((vectors (apply continuation-mark-set->list* args)))
        (lambda ()
          (if (null? vectors)
              (values #f
                      (lambda ()
                        (error "continuation-mark-set->iterator: the iterator is past the end")))
              (values (car vectors) (iterator (cdr vectors)))))))

    ;; Any object may be a key; these are only distinct.
    (define-record-type <continuation-mark-key>
      (%make-continuation-mark-key name)
      continuation-mark-key?
      (name %continuation-mark-key-name))

    (define make-continuation-mark-key
      (case-lambda
        (() (%make-continuation-mark-key #f))
        ((name)
         (if (symbol? name)
             (%make-continuation-mark-key name)
             (error "make-continuation-mark-key: argument 1 is not a symbol" name)))))))
