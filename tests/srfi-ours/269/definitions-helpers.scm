;; What definitions.scm and definitions-2.scm share, which each includes: one program of tests compiled at
;; once for more than a minute on the executors, now two (tests/srfi-ours/README.md).

;; The messages thunk sends, under a runner that logs them and returns value.
(define (messages-with value thunk)
  (let ((log '()))
    (parameterize ((current-test-runner (lambda (message)
                                          (set! log (cons message log))
                                          value)))
      (thunk))
    (reverse log)))

(define (messages thunk)
  (messages-with 'runner-value thunk))

(define (ref alist key)
  (let ((entry (assq key alist)))
    (if entry (cdr entry) (list 'missing key))))

(define (keys alist)
  (map car alist))

(define (raises? thunk)
  (guard (e (#t #t))
    (thunk)
    #f))

;; The SRFI 64 results of running thunk under the default runner: each test's name, its kind and
;; its group path, and the counts.
(define (results thunk)
  (let ((runner (test-runner-null))
        (seen '()))
    (test-runner-on-test-end! runner
                              (lambda (r)
                                (set! seen (cons (list (test-runner-test-name r)
                                                       (test-result-kind r)
                                                       (test-runner-group-path r))
                                                 seen))))
    (test-with-runner runner (thunk))
    (list (reverse seen)
          (list (test-runner-pass-count runner) (test-runner-fail-count runner)
                (test-runner-xfail-count runner) (test-runner-xpass-count runner)
                (test-runner-skip-count runner)))))
