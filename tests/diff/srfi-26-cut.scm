;; SRFI 26 against chibi-scheme's: cut and cute with slots, a rest-slot, a slot in the
;; procedure's position, and the document's examples, from a program, whose <> and <...> are
;; unbound as the library's literals are; and when each evaluates its non-slot expressions.
(import (scheme base) (scheme write) (srfi 26))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

(show ((cut list)))
(show ((cut list <...>) 1 2 3))
(show ((cut cons (+ 1 1) <>) 3))
(show ((cut list 1 <> 3 <> 5) 2 4))
(show ((cut list 1 <> 3 <...>) 2 4 5 6))
(show ((cut <> 1 2) +))
(show ((cut <> <> <>) - 10 3))
(show ((cute list)))
(show ((cute cons (+ 1 1) <>) 3))
(show ((cute list 1 <> 3 <...>) 2 4 5 6))
(show ((cute <> 1 2) *))

(show (map (cut * 2 <>) '(1 2 3 4)))
(show (let ((v (vector 'a 'b 'c 'd))) (for-each (cut vector-set! v <> 0) '(1 3)) v))
(show (map (cut <> 4 2 9) (list min max +)))
(show (let ((out '())) (for-each (cut <>) (list (lambda () (set! out (cons 1 out))) (lambda () (set! out (cons 2 out))))) out))

;; cut evaluates its non-slots at each call, cute once.
(define n 0)
(define (next!) (set! n (+ n 1)) n)
(define f (cut list (next!) <>))
(show (let* ((a (f 'a)) (b (f 'b))) (list a b n)))
(set! n 0)
(define g (cute list (next!) <>))
(show (let* ((a (g 'a)) (b (g 'b))) (list a b n)))
(show (let* ((x 'wrong) (y (cut list x))) (set! x 'ok) (y)))
(show (let* ((x 'early) (y (cute list x))) (set! x 'late) (y)))
