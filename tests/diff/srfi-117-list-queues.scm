;; SRFI 117 against chibi-scheme's: every procedure it exports, and a queue used after
;; list-queue-append! (its result's back, and adding to it), which the sample implementation got
;; wrong (src/srfi/scheme/srfi/117/list-queues-impl.scm says what changed). What the SRFI leaves to
;; the implementation is left out: the results of the mutators, and whether a result shares
;; structure with an argument. Two departures of chibi's are left out, which
;; tests/srfi-ours/117/departures.scm checks of ours: after its list-queue-remove-back!,
;; list-queue-back still gives the element removed, where SRFI 117's "Returns the last element of
;; list-queue"; and its list-queue-set-list! fails on the empty list, where SRFI 117's "Replaces the
;; list associated with list-queue with list".
(import (scheme base) (scheme write) (srfi 117))

(define-syntax show
  (syntax-rules ()
    ((_ expr) (begin (write 'expr) (display " => ") (write expr) (newline)))))

(define (contents q) (list-queue-list q))

;; Constructors
(show (contents (make-list-queue '(1 2 3))))
(show (let* ((l (list 1 2 3)) (q (make-list-queue l (cddr l)))) (list (contents q) (list-queue-back q))))
(show (contents (list-queue 1 2 3)))
(show (contents (list-queue)))
(show (let* ((q (list-queue 1 2)) (c (list-queue-copy q)))
        (list-queue-add-back! c 3)
        (list (contents q) (contents c))))
(show (contents (list-queue-unfold (lambda (x) (> x 3)) (lambda (x) (* x 2)) (lambda (x) (+ x 1)) 0)))
(show (contents (list-queue-unfold (lambda (x) (> x 3)) (lambda (x) (* x 2)) (lambda (x) (+ x 1)) 0
                                   (list-queue 8))))
(show (contents (list-queue-unfold-right (lambda (x) (> x 3)) (lambda (x) (* x 2)) (lambda (x) (+ x 1)) 0)))
(show (contents (list-queue-unfold-right (lambda (x) (> x 3)) (lambda (x) (* x 2)) (lambda (x) (+ x 1)) 0
                                         (list-queue 8))))

;; Predicates and accessors
(show (list (list-queue? (list-queue)) (list-queue? '()) (list-queue? 5)))
(show (list (list-queue-empty? (list-queue)) (list-queue-empty? (list-queue 1))))
(show (let ((q (list-queue 1 2 3))) (list (list-queue-front q) (list-queue-back q))))
(show (call-with-values (lambda () (list-queue-first-last (list-queue 1 2 3))) list))
(show (call-with-values (lambda () (list-queue-first-last (list-queue))) list))

;; Mutators
(show (let ((q (list-queue 2)))
        (list-queue-add-front! q 1)
        (list-queue-add-back! q 3)
        (list (contents q) (list-queue-front q) (list-queue-back q))))
(show (let ((q (list-queue)))
        (list-queue-add-front! q 'a)
        (list (contents q) (list-queue-back q))))
(show (let ((q (list-queue)))
        (list-queue-add-back! q 'a)
        (list-queue-add-back! q 'b)
        (list (contents q) (list-queue-front q))))
(show (let* ((q (list-queue 1 2 3)) (x (list-queue-remove-front! q)))
        (list x (contents q) (list-queue-back q))))
(show (let* ((q (list-queue 1 2 3)) (x (list-queue-remove-back! q)))
        (list x (contents q))))
(show (let* ((q (list-queue 1)) (x (list-queue-remove-back! q)))
        (list x (list-queue-empty? q))))
(show (let* ((q (list-queue 1)) (x (list-queue-remove-front! q)))
        (list-queue-add-back! q 2)
        (list x (contents q) (list-queue-front q) (list-queue-back q))))
(show (let* ((q (list-queue 1 2 3)) (all (list-queue-remove-all! q)))
        (list all (list-queue-empty? q))))
(show (let ((q (list-queue 1 2)))
        (list-queue-set-list! q (list 7 8 9))
        (list-queue-add-back! q 10)
        (list (contents q) (list-queue-back q))))
(show (let ((q (list-queue 1 2)) (l (list 7 8 9)))
        (list-queue-set-list! q l (cddr l))
        (list (contents q) (list-queue-back q))))

;; The whole queue
(show (let* ((a (list-queue 1 2)) (b (list-queue 3)) (c (list-queue-append a b)))
        (list-queue-add-back! c 4)
        (list (contents c) (contents a) (contents b))))
(show (contents (list-queue-append)))
(show (contents (list-queue-append (list-queue) (list-queue 1) (list-queue))))
(show (let ((c (list-queue-concatenate (list (list-queue 1) (list-queue 2 3)))))
        (list-queue-add-back! c 4)
        (list (contents c) (list-queue-back c))))
(show (let ((c (list-queue-append! (list-queue 1 2) (list-queue 3 4))))
        (list (contents c) (list-queue-front c) (list-queue-back c))))
(show (let ((c (list-queue-append! (list-queue 1 2) (list-queue 3 4))))
        (list-queue-add-back! c 5)
        (list (contents c) (list-queue-back c))))
(show (let ((c (list-queue-append! (list-queue) (list-queue 1) (list-queue) (list-queue 2 3))))
        (list-queue-add-back! c 4)
        (list (contents c) (list-queue-back c))))
(show (contents (list-queue-append!)))
(show (contents (list-queue-append! (list-queue 1))))
(show (contents (list-queue-map (lambda (x) (* x 10)) (list-queue 1 2 3))))
(show (let ((q (list-queue 1 2 3)))
        (list-queue-map! (lambda (x) (* x 10)) q)
        (contents q)))
(show (let ((acc '()))
        (list-queue-for-each (lambda (x) (set! acc (cons x acc))) (list-queue 1 2 3))
        acc))
