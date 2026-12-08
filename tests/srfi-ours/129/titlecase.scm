;; SRFI 129's own test, tests/srfi/129/titlecase/titlecase-test.scm, as an R7RS program. Upstream
;; wrote it for CHICKEN: its test egg's API is (chibi test)'s, but it loads modules with (use ...)
;; and writes characters as #\uXXXX and string escapes as \uXXXX, where R7RS has #\xXXXX and
;; \xXXXX; (as its own comment says). So this reads the file as text, rewrites those escapes, reads
;; its forms, drops the (use ...) ones and evaluates the others with (chibi test) and (srfi 129):
;; the vendored file is unedited (tests/srfi/README.md). It is in the working directory, which
;; links the files of both test directories (tests/srfi-ours/README.md).
(import (scheme base) (scheme char) (scheme eval) (scheme file) (scheme read))

(define (hex? c) (or (char-numeric? c) (memv (char-downcase c) '(#\a #\b #\c #\d #\e #\f))))

;; text with each \uXXXX after a # (a character) as \xXXXX, and each other one (in a string) as
;; \xXXXX;.
(define (rewrite text)
  (let ((in (open-input-string text))
        (out (open-output-string)))
    (let loop ((previous #f))
      (let ((c (read-char in)))
        (cond ((eof-object? c) (get-output-string out))
              ((and (char=? c #\\) (eqv? (peek-char in) #\u))
               (read-char in)
               (let ((digits (read-string 4 in)))
                 (if (and (string? digits) (= (string-length digits) 4)
                          (hex? (string-ref digits 0)) (hex? (string-ref digits 1))
                          (hex? (string-ref digits 2)) (hex? (string-ref digits 3)))
                     (begin (write-string "\\x" out)
                            (write-string digits out)
                            (unless (eqv? previous #\#) (write-char #\; out)))
                     (begin (write-string "\\u" out)
                            (when (string? digits) (write-string digits out))))
                 (loop #f)))
              (else (write-char c out) (loop c)))))))

(define forms
  (let ((in (open-input-string
             (rewrite (call-with-input-file "titlecase/titlecase-test.scm"
                        (lambda (port)
                          (let loop ((chunks '()))
                            (let ((chunk (read-string 4096 port)))
                              (if (eof-object? chunk)
                                  (apply string-append (reverse chunks))
                                  (loop (cons chunk chunks)))))))))))
    (let loop ((forms '()))
      (let ((form (read in)))
        (if (eof-object? form) (reverse forms) (loop (cons form forms)))))))

(define env (environment '(scheme base) '(scheme char) '(chibi test) '(srfi 129)))

(for-each (lambda (form)
            (unless (and (pair? form) (eq? (car form) 'use))
              (eval form env)))
          forms)
