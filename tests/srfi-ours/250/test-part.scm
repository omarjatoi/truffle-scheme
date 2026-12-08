;; SRFI 250's own test, tests/srfi/250/test-on-r7rs.scm with the test-srfi-250.scm it includes, run
;; unedited (tests/srfi/README.md) in parts: test-<k>.scm includes this and calls (run-part k), and
;; tests.tsv's parts row runs the parts, each in a fresh context, in place of the program.
;;
;; - The test is 21,967,641 checks of (chibi test), almost all of them in its stress tests: a table
;;   built up to a million entries, twice, checking each entry as it goes, and tables of a thousand
;;   entries added and deleted in turn, checking every entry after each step. Run whole, it takes
;;   minutes in every mode, and its output, a line a check, is most of a gigabyte. Its stress tests
;;   are a few top-level test groups, whose groups inside are made in loops (one per step of a list
;;   of steps), so no part can be a list of top-level forms, as tests/lib's (tests parts) makes them.
;; - So a part selects test groups by their path, the names of the groups around them, as they run:
;;   it reads the program and the test as data and evaluates them in the interaction environment,
;;   where import is a form like the others, the test's forms in place of the program's include,
;;   with test-group defined again to run a group only if its path is one of the part's, or within
;;   one, or around one (where only groups are, so its other forms run in each part that reaches
;;   into it: (set! size 1000)). A group no part names doesn't run at all.
;; - The parts table below gives each part's paths. A part refuses to run unless each of the test's
;;   top-level groups is the first name of some path, and a top-level group named whole is in no
;;   other path; and it fails if a path of its own named no group that ran. That every group runs
;;   once is checked by the counts: the parts' tests, counted by the runner, must add up to the
;;   test's own, which tests.tsv gives (21,967,641: the whole program run once, every check passing).

(define program-file "test-on-r7rs.scm")
(define test-file "test-srfi-250.scm")

(define adding-and-deleting "Stress tests: adding and deleting")

;; Each part's paths, in the test's order. The stress tests run few procedures, many times; the
;; other groups run many, a few times each, and compiled at once, their compiling takes the time:
;; together, they took over ConformanceRunner's 120 s on the executors.
(define parts
  `((("Stress tests: building" "incremental building up to 1000000 entries"))
    (("Stress tests: building" "adding with pre-determined capacity of 1000000 entries")
     ("Stress tests: building" "incremental building with a terrible hash function"))
    (("Stress tests: deletion"))
    ((,adding-and-deleting "Add 2 then delete 1"))
    ((,adding-and-deleting "Add 3 then delete 1" "With correct capacity"))
    ((,adding-and-deleting "Add 3 then delete 1" "Building incrementally"))
    ((,adding-and-deleting "Add 3 then delete 2" "With correct capacity"))
    ((,adding-and-deleting "Add 3 then delete 2" "Building incrementally"))
    ((,adding-and-deleting "Add 4 then delete 1" "With correct capacity"))
    ((,adding-and-deleting "Add 4 then delete 1" "Building incrementally"))
    ((,adding-and-deleting "Add 4 then delete 3" "With correct capacity"))
    ((,adding-and-deleting "Add 4 then delete 3" "Building incrementally"))
    (("Stress tests: replacing")
     ("Stress tests: Replacing doesn’t add and vice-versa")
     ("Avoid basic implementation errors")
     ("Constructors")
     ("Predicates")
     ("Accessors"))
    (("Mutators" "Hash-table-set!") ("Mutators" "Hash-table-delete!"))
    (("Mutators" "Hash-table-intern!")
     ("Mutators" "Hash-table-update!")
     ("Mutators" "Hash-table-update!/default")
     ("Mutators" "Hash-table-pop!")
     ("Mutators" "Hash-table-clear!"))
    (("The whole hash table") ("Low-level iteration"))
    (("Mapping and folding"))
    (("Copying and conversion") ("Hash tables as sets"))))

(define (read-forms file)
  (call-with-input-file file
    (lambda (in)
      (let loop ((forms '()))
        (let ((form (read in)))
          (if (eof-object? form)
              (reverse forms)
              (loop (cons form forms))))))))

(define (who k) (string-append "test-" (number->string k) ".scm"))

;; Each top-level group is the first name of a path, and one named whole is named in no other path.
(define (check-table k forms)
  (let ((paths (apply append parts)))
    (for-each
     (lambda (form)
       (if (and (pair? form) (eq? (car form) 'test-group))
           (let* ((name (cadr form))
                  (under (let loop ((ps paths) (n 0))
                           (cond ((null? ps) n)
                                 ((equal? (caar ps) name) (loop (cdr ps) (+ n 1)))
                                 (else (loop (cdr ps) n))))))
             (cond ((= under 0) (error (string-append (who k) ": no part runs a top-level group") name))
                   ((and (member (list name) paths) (> under 1))
                    (error (string-append (who k) ": a top-level group named whole is in another path too") name))))))
     forms)))

(define (run-part k)
  (let ((env (interaction-environment))
        (forms (read-forms test-file)))
    (if (not (and (exact-integer? k) (<= 1 k (length parts))))
        (error "run-part: no such part" k))
    (check-table k forms)
    (for-each
     (lambda (form)
       (if (and (pair? form) (eq? (car form) 'include))
           (begin
             (eval `(define %paths ',(list-ref parts (- k 1))) env)
             (eval '(define %path '()) env)
             (eval '(define %ran '()) env)
             (eval '(define (%prefix? a b)
                      (or (null? a) (and (pair? b) (equal? (car a) (car b)) (%prefix? (cdr a) (cdr b)))))
                   env)
             (eval '(define (%group name thunk)
                      (let ((path (append %path (list name))))
                        (if (let loop ((ps %paths))
                              (and (pair? ps) (or (%prefix? (car ps) path) (%prefix? path (car ps)) (loop (cdr ps)))))
                            (let ((around %path))
                              (if (member path %paths) (set! %ran (cons path %ran)))
                              (set! %path path)
                              (test-begin name)
                              (thunk)
                              (test-end name)
                              (set! %path around)))))
                   env)
             (eval '(define-syntax test-group
                      (syntax-rules ()
                        ((_ name body ...) (%group name (lambda () body ... (if #f #f))))))
                   env)
             (for-each (lambda (form) (eval form env)) forms)
             (eval `(for-each (lambda (path)
                                (if (not (member path %ran))
                                    (error ,(string-append (who k) ": a path of the part named no group that ran") path)))
                              %paths)
                   env))
           (eval form env)))
     (read-forms program-file))))
