;; SRFI 194's own test, tests/srfi/194/srfi-194-test.scm (with zipf-test.scm and sphere-test.scm,
;; which it includes), run unedited (tests/srfi/README.md) in parts: srfi-194-test-<k>.scm includes
;; this and calls (run-part k), and tests.tsv runs the parts, each in a fresh context.
;;
;; - Upstream begins the test with a cond-expand whose else clause imports (scheme base) and (srfi
;;   133), so it is no R7RS program as it stands (vendored.tsv: included). A part reads its forms
;;   as data and evaluates them in the interaction environment, where import is a form like the
;;   others: the cond-expands, as for an implementation that is neither Gambit, Gauche nor chibi
;;   ((srfi 133), (srfi 158) and (srfi 64)), the imports, the definitions, test-begin and test-end,
;;   and its share of the test groups, which `parts` below names. Compiled at once, the whole test
;;   compiles for more than two minutes, longer than ConformanceRunner gives a file; in parts, each
;;   compiles what its groups call. "Test sphere" alone compiles for a minute, so it is split too.
;; - A unit is a test group, or a section of one: a group's body is what comes before its first
;;   (reset-source!) or (reset-source!*), which every section gets (sphere-test.scm's include), and
;;   then a section from each reset to the next. Each section starts by setting the default
;;   source's state, so a section draws the same numbers in a part of its own as in the whole test,
;;   and the parts run the same checks, with the same results, as the whole test would. A part
;;   refuses to run unless `parts` names every unit of the file once.
;; - The checks are statistical (a histogram within six standard deviations, a mean near zero),
;;   and deterministic here: each section sets the source's state first, (srfi 27)'s generator is
;;   the sample's MRG32k3a, so its draws are the same in every run, and exp, log, sin, cos and atan
;;   are StrictMath's, so what the test computes from them is the same in every mode and on every
;;   platform. zipf-test.scm's three tries per check, for an unlucky draw, take the same course
;;   every time.
;; - SRFI 64 prints each part's summary, which counts its tests.

(define test-file "srfi-194-test.scm")

;; Each part's units: a group's name, its sections all, or a list of the name and section numbers
;; (from 1).
(define parts
  '(("Test clamp real number" "Test with-random-source basic syntax"
     "Test make-random-source-generator" "Test random int" "Test random real")
    ("Test complex rectangular" "Test complex polar")
    ("Test random bool" "Test random char" "Test random string" "Test Bernoulli"
     "Test categorical")
    ("Test poisson" "Test normal" "Test exponential" "Test geometric")
    ("Test uniform sampling" "Test binomial")
    ("Test Zipf sampling")
    (("Test sphere" 1 2 3))
    (("Test sphere" 4 5))))

(define (read-forms file)
  (call-with-input-file file
    (lambda (in)
      (let loop ((forms '()))
        (let ((form (read in)))
          (if (eof-object? form)
              (reverse forms)
              (loop (cons form forms))))))))

(define (test-group? form)
  (and (pair? form) (eq? (car form) 'test-group)))

(define (reset? form)
  (and (pair? form) (memq (car form) '(reset-source! reset-source!*)) #t))

;; A group's body: (prefix section ...), each section a list of forms starting with a reset.
(define (split-body body)
  (let loop ((forms body) (prefix '()))
    (if (or (null? forms) (reset? (car forms)))
        (cons (reverse prefix)
              (let sections ((forms forms) (acc '()))
                (if (null? forms)
                    (reverse acc)
                    (let take ((rest (cdr forms)) (section (list (car forms))))
                      (if (or (null? rest) (reset? (car rest)))
                          (sections rest (cons (reverse section) acc))
                          (take (cdr rest) (cons (car rest) section)))))))
        (loop (cdr forms) (cons (car forms) prefix)))))

(define (iota-from-1 n)
  (let loop ((i n) (acc '()))
    (if (= i 0) acc (loop (- i 1) (cons i acc)))))

;; Every (name . section) the parts name, in order.
(define (named-units)
  (apply append
         (map (lambda (part)
                (apply append
                       (map (lambda (unit)
                              (if (string? unit)
                                  (list (cons unit 'all))
                                  (map (lambda (i) (cons (car unit) i)) (cdr unit))))
                            part)))
              parts)))

;; The file's units, (name . section), with 'all for a group of one section, as named-units names
;; it; signals an error unless the parts name each once.
(define (check-parts groups)
  (let ((file-units
         (apply append
                (map (lambda (group)
                       (let ((n (length (cdr (split-body (cddr group))))))
                         (if (= n 1)
                             (list (cons (cadr group) 'all))
                             (map (lambda (i) (cons (cadr group) i)) (iota-from-1 n)))))
                     groups)))
        (named (named-units)))
    (if (not (and (= (length file-units) (length named))
                  (let loop ((units file-units))
                    (or (null? units)
                        (and (= 1 (length (filter-equal (car units) named)))
                             (loop (cdr units)))))))
        (error "srfi-194-test-part.scm: the parts don't name each unit of the test once"
               file-units named))))

(define (filter-equal x lst)
  (let loop ((lst lst) (acc '()))
    (cond ((null? lst) acc)
          ((equal? x (car lst)) (loop (cdr lst) (cons x acc)))
          (else (loop (cdr lst) acc)))))

;; Group as the part runs it, or #f if the part runs none of it.
(define (group-of-part group part)
  (let* ((name (cadr group))
         (split (split-body (cddr group)))
         (sections (cdr split))
         (unit (let loop ((units part))
                 (cond ((null? units) #f)
                       ((and (string? (car units)) (string=? (car units) name)) 'all)
                       ((and (pair? (car units)) (string=? (caar units) name)) (cdar units))
                       (else (loop (cdr units)))))))
    (and unit
         `(test-group ,name
                      ,@(car split)
                      ,@(if (eq? unit 'all)
                            (apply append sections)
                            (apply append (map (lambda (i) (list-ref sections (- i 1))) unit)))))))

(define (run-part k)
  (let* ((env (interaction-environment))
         (forms (read-forms test-file))
         (part (list-ref parts (- k 1))))
    (check-parts (let loop ((forms forms) (acc '()))
                   (cond ((null? forms) (reverse acc))
                         ((test-group? (car forms)) (loop (cdr forms) (cons (car forms) acc)))
                         (else (loop (cdr forms) acc)))))
    (for-each (lambda (form)
                (if (test-group? form)
                    (let ((group (group-of-part form part)))
                      (if group (eval group env)))
                    (eval form env)))
              forms)))
