(import (scheme base) (scheme char) (scheme process-context) (scheme write) (srfi 115))

;; M15-43: SRFI 115's matching over strings of a million characters, under -Xss256k: its NFA
;; advances every state together, one character at a time, so nothing may take Java stack (or
;; Scheme frames) in proportion to the string (AGENTS.md rule 4). A whole-string match, searches
;; that find a match at the very end (submatches, a case-insensitive one, a non-greedy one),
;; extracting, replacing and splitting at 200,000 matches, and a pattern of 100,000 characters.
;; Prints the length when every result is right.
(define n 1000000)

(define (check name ok)
  (if (not ok)
      (begin (display name) (display " is wrong") (newline) (exit 1))))

;; A million a's but an x three from the end.
(define as (let ((s (make-string n #\a))) (string-set! s (- n 3) #\x) s))
;; "word " 200,000 times.
(define words
  (let ((p (open-output-string)))
    (let loop ((i 0))
      (cond ((< i 200000) (write-string "word " p) (loop (+ i 1)))))
    (get-output-string p)))

(check "regexp-matches?" (regexp-matches? '(* alpha) as))
(check "regexp-matches? that fails at the end" (not (regexp-matches? '(* "a") as)))
(let ((m (regexp-search '(: "x" ($ (+ "a")) eos) as)))
  (check "regexp-search" (and m (= (regexp-match-submatch-start m 0) (- n 3))
                              (equal? (regexp-match-submatch m 1) "aa"))))
(let ((m (regexp-search '(w/nocase "XAA") as)))
  (check "regexp-search, case-insensitive" (and m (= (regexp-match-submatch-start m 0) (- n 3)))))
(let ((m (regexp-search '(: ($ (*? any)) "x") as)))
  (check "regexp-search, non-greedy" (and m (= (string-length (regexp-match-submatch m 1)) (- n 3)))))
(check "regexp-search that finds nothing" (not (regexp-search '(: "x" (= 3 "a")) as)))
(check "regexp-extract" (= (length (regexp-extract '(+ alpha) words)) 200000))
(check "regexp-replace-all" (= (string-length (regexp-replace-all '(+ space) words "__")) (* 6 200000)))
(check "regexp-split" (= (length (regexp-split " " words)) 200001))
(check "regexp-fold"
       (= (regexp-fold 'word (lambda (i m str acc) (+ acc 1)) 0 words) 200000))
(let ((pattern (make-string 100000 #\a)))
  (check "a pattern of 100,000 characters"
         (equal? (regexp-match-submatch-start (regexp-search pattern as) 0) 0)))

(display (string-length as))
(newline)
