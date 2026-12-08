;; The driver of an r6rs-program (tests/srfi-ours/README.md, design.md D21 "How the tests run"):
;; a vendored R6RS top-level program, run without editing it.
;;
;;   r6rs-program.scm FILE
;;
;; It reads FILE as data, its #!r6rs taken as the comment R6RS §4.2.3 makes it and its brackets
;; as the parentheses R6RS §4.2.1 makes them (R7RS reserves them); rewrites the import form's
;; library names, (rnrs ...) to tests/lib's (tests rnrs), without R6RS's version references, and a
;; SRFI library's R6RS name to its R7RS one where the SRFI gives both; and evaluates the program's body as one body (R6RS §8.1: a top-level program's
;; body is a lambda body, whose definitions and expressions may mix, design.md D14) in the
;; environment of those import sets. An error, a failing assert among them, ends the program
;; with it, which the runner counts as the file's one test failing.
(import (scheme base) (scheme eval) (scheme file) (scheme process-context) (scheme read))

;; The text of the file, a line at a time, with an #!r6rs at the start of a line blanked, and its
;; brackets parentheses.
(define (program-text file)
  (call-with-input-file file
    (lambda (in)
      (let ((out (open-output-string)))
        (let loop ()
          (let ((line (read-line in)))
            (unless (eof-object? line)
              (write-string (blank-directive line) out)
              (newline out)
              (loop))))
        (parenthesize (get-output-string out))))))

;; Each [ and ] outside a string, a |symbol|, a character and a comment as ( and ). The state is
;; code, string, bar (a |symbol|), line (a ; comment) or a block comment's depth.
(define (parenthesize text)
  (let loop ((chars (string->list text)) (out '()) (state 'code))
    (define (next n new-state)
      (loop (list-tail chars n) (append (reverse (list-head chars n)) out) new-state))
    (cond ((null? chars) (list->string (reverse out)))
          ((integer? state)
           (cond ((starts-with? chars '(#\| #\#)) (next 2 (if (= state 1) 'code (- state 1))))
                 ((starts-with? chars '(#\# #\|)) (next 2 (+ state 1)))
                 (else (next 1 state))))
          ((memq state '(string bar))
           (let ((end (if (eq? state 'string) #\" #\|)))
             (cond ((char=? (car chars) #\\) (next (if (pair? (cdr chars)) 2 1) state))
                   ((char=? (car chars) end) (next 1 'code))
                   (else (next 1 state)))))
          ((eq? state 'line) (next 1 (if (char=? (car chars) #\newline) 'code 'line)))
          ((starts-with? chars '(#\# #\|)) (next 2 1))
          ((starts-with? chars '(#\# #\\)) (next (if (pair? (cddr chars)) 3 2) 'code))
          ((char=? (car chars) #\") (next 1 'string))
          ((char=? (car chars) #\|) (next 1 'bar))
          ((char=? (car chars) #\;) (next 1 'line))
          ((char=? (car chars) #\[) (loop (cdr chars) (cons #\( out) 'code))
          ((char=? (car chars) #\]) (loop (cdr chars) (cons #\) out) 'code))
          (else (next 1 'code)))))

(define (list-head chars n)
  (if (= n 0) '() (cons (car chars) (list-head (cdr chars) (- n 1)))))

;; As a list of characters: a loop of string-ref here meets a deoptimization cycle when compiled
;; at once (the PR of plan.md M15-03, "Follow-ups").
(define (blank-directive line)
  (let skip ((chars (string->list line)) (blanks '()))
    (cond ((and (pair? chars) (memv (car chars) '(#\space #\tab)))
           (skip (cdr chars) (cons (car chars) blanks)))
          ((starts-with? chars (string->list "#!r6rs"))
           (list->string (append (reverse blanks) (string->list "      ") (list-tail chars 6))))
          (else line))))

(define (starts-with? chars prefix)
  (or (null? prefix)
      (and (pair? chars) (char=? (car chars) (car prefix)) (starts-with? (cdr chars) (cdr prefix)))))

(define (read-all text)
  (let ((in (open-input-string text)))
    (let loop ((forms '()))
      (let ((form (read in)))
        (if (eof-object? form)
            (reverse forms)
            (loop (cons form forms)))))))

;; An R6RS import set as R7RS's environment takes it.
(define (import-set set)
  (cond ((and (pair? set) (memq (car set) '(only except prefix rename)) (pair? (cdr set)) (pair? (cadr set)))
         (cons (car set) (cons (import-set (cadr set)) (cddr set))))
        ((and (pair? set) (eq? (car set) 'for) (pair? (cdr set)))
         (import-set (cadr set)))
        ((and (pair? set) (eq? (car set) 'library) (pair? (cdr set)))
         (library-name (cadr set)))
        (else (library-name set))))

;; Without a version reference (a list, last), (rnrs ...) as (tests rnrs), and a SRFI library
;; as R7RS names it.
(define (library-name name)
  (let ((name (if (pair? (list-ref name (- (length name) 1)))
                  (reverse (cdr (reverse name)))
                  name)))
    (cond ((eq? (car name) 'rnrs) '(tests rnrs))
          ((assoc name r6rs-srfi-names) => cdr)
          (else name))))

;; The SRFI libraries whose R6RS name is not (srfi :N ...)'s rewrite to (srfi N ...) (the name
;; table, design.md D21), each with the R7RS name the SRFI gives it: SRFI 227's definitions
;; ("exported by the (srfi :227 opt-lambda definitions) sublibrary (for R6RS systems) and by the
;; (srfi 227 definition) sublibrary (for R7RS systems)").
(define r6rs-srfi-names
  '(((srfi :227 opt-lambda definitions) . (srfi 227 definition))))

(let* ((forms (read-all (program-text (cadr (command-line)))))
       (imports (car forms)))
  (unless (and (pair? imports) (eq? (car imports) 'import))
    (error "not an R6RS top-level program: its first form is no import" imports))
  (eval `(%driver-let () ,@(cdr forms) #t)
        (apply environment
               '(rename (only (scheme base) let) (let %driver-let))
               (map import-set (cdr imports)))))
