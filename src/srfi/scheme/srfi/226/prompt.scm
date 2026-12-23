;; SRFI 226's prompts, over D4's. This procedure's frame waits for the prompt, and %mark-prompt marks
;; it with the prompt's tag, so the dynamic environment has every prompt in it, each below what is
;; installed inside it. An abort makes the prompt return what %aborted knows, once the after-thunks
;; have run: the handler is then called here, in tail position, in place of the prompt.
(define call-with-continuation-prompt
  (case-lambda
    ((thunk) (call-with-continuation-prompt thunk (default-continuation-prompt-tag) #f))
    ((thunk prompt-tag) (call-with-continuation-prompt thunk prompt-tag #f))
    ((thunk prompt-tag abort-handler)
     (let* ((result (%mark-prompt prompt-tag (lambda () (%call-with-prompt prompt-tag thunk))))
            (objs (%aborted result)))
       (cond ((not objs) result)
             (abort-handler (apply abort-handler objs))
             (else (apply (lambda (thunk) (call-with-continuation-prompt thunk prompt-tag #f))
                          objs)))))))

;; The root prompt (a program's, a REPL form's), the outermost default one, has the default handler:
;; it is still there when the thunk is called, so there is nothing to reinstate.
(define (abort-current-continuation prompt-tag . objs)
  (%rewind (%current-dynamic-env) (%abort-env prompt-tag))
  (%abort prompt-tag (lambda (thunk) (thunk)) objs))
