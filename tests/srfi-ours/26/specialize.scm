;; SRFI 26 (ours, beside its repository's check.scm, which cut-check.scm runs): the document's
;; examples; <> and <...> as a program writes them, unbound, and as a program may rebind them, when
;; they are no longer slots (R7RS 4.3.2: a literal matches an identifier with the same binding,
;; or both unbound); a renamed import; and when cute evaluates its non-slot expressions.
(import (scheme base) (chibi test) (srfi 1) (rename (srfi 26) (cut specialize)) (srfi 26))

(test-begin "srfi-26")

;; The document's specification examples.
(test '(2 . 3) ((cut cons (+ 1 1) <>) 3))
(test '(1 2 3 4 5) ((cut list 1 <> 3 <> 5) 2 4))
(test '() ((cut list)))
(test '(1 2 3 4 5) ((cut list 1 <> 3 <...>) 2 4 5))
(test 3 ((cut <> 1 2) +))

;; The rationale's examples.
(test '(2 4 6 8) (map (cut * 2 <>) '(1 2 3 4)))
(test '#(0 0 c) (let ((x (vector 'a 'b 'c))) (for-each (cut vector-set! x <> 0) '(0 1)) x))
(test '(1 9) (map (cut <> 1 9 5) (list min max)))
(test '(a b) (let ((seen '()))
               (for-each (cut <>) (list (lambda () (set! seen (cons 'a seen)))
                                        (lambda () (set! seen (cons 'b seen)))))
               (reverse seen)))

;; cute evaluates its non-slot expressions once, when it makes the procedure; cut at each call.
(test '(1) (let ((n 0))
             (let ((f (cute list (begin (set! n (+ n 1)) n))))
               (f) (f)
               (f))))
(test '(3) (let ((n 0))
             (let ((f (cut list (begin (set! n (+ n 1)) n))))
               (f) (f)
               (f))))
(test '(5 1 2) ((cute list (+ 2 3) <...>) 1 2))
(test '(a 7) ((cute <> 'a 7) list))

;; A program that binds <> has a variable, not a slot.
(test '(5) (let ((<> 5)) ((cut list <>))))
(test '(5 1) (let ((<...> 5)) ((cut list <...> <>) 1)))
;; The same macro under another name.
(test '(1 2) ((specialize list 1 <>) 2))

;; With SRFI 1, as the SRFIs are used together.
(test '(2 3 4) (map (cut + 1 <>) '(1 2 3)))
(test '(3 4) (filter (cut < 2 <>) '(1 2 3 4)))
(test 10 (fold (cut + <> <>) 0 '(1 2 3 4)))

(test-end)
