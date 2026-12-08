;; SRFI 269's definitions (its "Test definition primitives"): ours, written from the SRFI's
;; document (src/srfi/scheme/srfi/srfi.269.sld). Each of is, test and suite makes an entity, an
;; alist, and sends it in a message to (current-test-runner); testing only extends the assertion
;; context. No entity has a location: there is no source location to give without syntax-case.

;;; current-test-runner

;; Until a runner is set, a message gets a diagnostic (the SRFI's "current-test-runner
;; parameter"); runner.scm sets the default when the library loads.
(define (no-test-runner message)
  (error "SRFI 269: no test runner is configured (set-default-test-runner!)" message))

(define current-test-runner (make-parameter no-test-runner))

;; A parameter called with a value sets its innermost binding (control.scm's make-parameter): at
;; top level, its default.
(define (set-default-test-runner! runner)
  (unless (procedure? runner)
    (error "set-default-test-runner!: not a procedure" runner))
  (current-test-runner runner))

(define (send message)
  ((current-test-runner) message))

;;; Checks of what the forms are given

(define (alist? object)
  (and (list? object)
       (let loop ((object object))
         (or (null? object)
             (and (pair? (car object)) (loop (cdr object)))))))

(define (check-description who description)
  (unless (string? description)
    (error (string-append who ": the description is not a string") description)))

(define (check-metadata who metadata)
  (unless (alist? metadata)
    (error (string-append who ": the metadata is not an association list") metadata)))

;;; is and testing

;; The descriptions of the dynamically enclosing testing forms, outermost first.
(define assertion-context (make-parameter '()))

(define-syntax is
  (syntax-rules ()
    ((_ expression)
     (make-assertion 'expression (lambda () expression) #f #f))
    ((_ expression description)
     (make-assertion 'expression (lambda () expression) #t description))))

(define (make-assertion body thunk described? description)
  (when described?
    (check-description "is" description))
  (let ((context (assertion-context)))
    (send `((type . runner/run-assertion)
            (assertion . ((assertion/body-thunk
                           . ,(lambda ()
                                (parameterize ((assertion-context context))
                                  (thunk))))
                          (assertion/body . ,body)
                          (assertion/context . ,context)
                          ,@(if described?
                                `((assertion/description . ,description))
                                '())))))))

(define-syntax testing
  (syntax-rules ()
    ((_ description body1 body2 ...)
     (in-context description (lambda () body1 body2 ...)))))

(define (in-context description thunk)
  (check-description "testing" description)
  (parameterize ((assertion-context (append (assertion-context) (list description))))
    (thunk)))

;;; metadata, test and test-loader

(define-syntax metadata
  (syntax-rules ()
    ((_ . arguments)
     (syntax-error "metadata is only a clause of test, test-loader, suite, suite-loader and define-suite"))))

;; A body that may be empty.
(define-syntax body
  (syntax-rules ()
    ((_) (if #f #f))
    ((_ form ...) (let () form ...))))

(define-syntax test-loader
  (syntax-rules (metadata)
    ((_ description () (metadata alist) form ...)
     (make-test-loader description alist (lambda (context) (body form ...))))
    ((_ description (context) (metadata alist) form ...)
     (make-test-loader description alist (lambda (context) (body form ...))))
    ((_ description () form ...)
     (make-test-loader description '() (lambda (context) (body form ...))))
    ((_ description (context) form ...)
     (make-test-loader description '() (lambda (context) (body form ...))))))

(define-syntax test
  (syntax-rules ()
    ((_ . arguments)
     ((test-loader . arguments)))))

(define (make-test-loader description metadata procedure)
  (check-description "test" description)
  (check-metadata "test" metadata)
  (let ((entity `((test/body-procedure . ,procedure)
                  (test/description . ,description)
                  (test/metadata . ,metadata))))
    (case-lambda
      (()
       (load-entity 'runner/load-test 'test entity '()))
      ((load-metadata)
       (check-metadata "test-loader" load-metadata)
       (load-entity 'runner/load-test 'test entity `((load/metadata . ,load-metadata)))))))

;; Loading a test or a suite in the dynamic extent of testing is an error (the SRFI's testing).
(define (load-entity type key entity rest)
  (unless (null? (assertion-context))
    (error "a test or a suite is loaded inside testing" (assertion-context)))
  (send `((type . ,type) (,key . ,entity) ,@rest)))

;;; suite, suite-loader and define-suite

(define-syntax suite-loader
  (syntax-rules (metadata)
    ((_ description (metadata alist) form ...)
     (make-suite-loader description alist (lambda () (body form ...))))
    ((_ description form ...)
     (make-suite-loader description '() (lambda () (body form ...))))))

(define-syntax suite
  (syntax-rules ()
    ((_ . arguments)
     ((suite-loader . arguments)))))

(define-syntax define-suite
  (syntax-rules ()
    ((_ (name) form ...)
     (define name (suite-loader (symbol->string 'name) form ...)))))

;; Every suite loader made, for suite-loader? (the SRFI lets "a global registry" mark them). It
;; holds each for as long as the program runs: a program makes its suite loaders once, as it
;; defines them.
(define suite-loaders '())

(define (make-suite-loader description metadata thunk)
  (check-description "suite" description)
  (check-metadata "suite" metadata)
  (let* ((entity `((suite/body-thunk . ,thunk)
                   (suite/description . ,description)
                   (suite/metadata . ,metadata)))
         (loader (case-lambda
                   (()
                    (load-entity 'runner/load-suite 'suite entity '()))
                   ((load-metadata)
                    (check-metadata "suite-loader" load-metadata)
                    (load-entity 'runner/load-suite 'suite entity `((load/metadata . ,load-metadata)))))))
    (set! suite-loaders (cons loader suite-loaders))
    loader))

;;; Predicates

(define (test? object)
  (and (alist? object)
       (assq 'test/body-procedure object)
       (assq 'test/description object)
       #t))

(define (suite? object)
  (and (alist? object)
       (assq 'suite/body-thunk object)
       (assq 'suite/description object)
       #t))

(define (suite-loader? object)
  (and (procedure? object)
       (memq object suite-loaders)
       #t))
