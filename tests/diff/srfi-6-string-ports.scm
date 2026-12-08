;; M15-05: SRFI 6's string ports, re-exported from (scheme base), against chibi's (srfi 6).
(import (scheme base) (scheme read) (scheme write) (srfi 6))

(define p (open-input-string "(a . (b . (c . ()))) 34 \"str\" #\\x"))
;; let* reads in order: chibi evaluates a call's arguments right to left.
(write (let* ((a (read p)) (b (read p)) (c (read p)) (d (read p)))
         (list (input-port? p) a b c d (eof-object? (peek-char p)))))
(newline)

(define q (open-output-string))
(write 'a q)
(write '(b c) q)
(display (get-output-string q))
(newline)
(write-string " more" q)
(write (get-output-string q))
(newline)
(write (list (read-line (open-input-string "line one\nline two")) (read-char (open-input-string ""))))
(newline)
