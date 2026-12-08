;; M15-05: SRFI 38's writer and reader of shared structure, against chibi's (srfi 38). write/ss
;; labels every object it writes more than once; with a true third argument, as chibi's does, only
;; cycles; read/ss reads the labels back.
(import (scheme base) (scheme write) (srfi 38))

(define (show x . o)
  (apply write/ss x (current-output-port) o)
  (newline))

(define a (cons 1 2))
(define v (vector 'x 'y))
(define c (list 1 2 3))
(set-cdr! (cddr c) c)
(define w (vector 1 2))
(vector-set! w 1 w)

(show (list a a))
(show (list a a) #t)
(show (list a v a v))
(show c)
(show c #t)
(show (list c c))
(show w)
(show (list "s" #\a 1.5 'sym '()))
(write-with-shared-structure (list v v))
(newline)

(define (round-trip str)
  (let ((x (read/ss (open-input-string str))))
    (write/ss x)
    (newline)
    x))

(define r (round-trip "(#0=(1 . 2) #0#)"))
(write (eq? (car r) (cadr r)))
(newline)
(define s (round-trip "#0=(a b . #0#)"))
(write (eq? s (cddr s)))
(newline)
(round-trip "#0=#(1 #0# 3)")
(write (read-with-shared-structure (open-input-string "(1 2 3)")))
(newline)
