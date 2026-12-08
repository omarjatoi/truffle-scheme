;; SRFI 9, Defining Record Types (plan.md M15-05): define-record-type, which (srfi 9) exports,
;; from the SRFI's examples, imported beside (scheme base), whose binding it re-exports.
(import (scheme base) (srfi 9) (srfi :9) (chibi test))

(test-begin "srfi-9")

;; The SRFI's example.
(define-record-type :pare
  (kons x y)
  pare?
  (x kar set-kar!)
  (y kdr))

(test #t (pare? (kons 1 2)))
(test #f (pare? (cons 1 2)))
(test 1 (kar (kons 1 2)))
(test 2 (kdr (kons 1 2)))
(test 3 (let ((k (kons 1 2)))
          (set-kar! k 3)
          (kar k)))

;; A constructor that takes some of the fields, in another order; a field with no accessor.
(define-record-type node
  (make-node right left)
  node?
  (left node-left)
  (right node-right set-node-right!)
  (mark node-mark set-node-mark!))

(test '(l r) (let ((n (make-node 'r 'l))) (list (node-left n) (node-right n))))
(test 'marked (let ((n (make-node 1 2))) (set-node-mark! n 'marked) (node-mark n)))

;; A record is none of the other types (SRFI 9: "Records are disjoint from the types listed in
;; Section 4.2 of R5RS").
(test '(#f #f #f #f #f)
      (let ((k (kons 1 2)))
        (list (vector? k) (pair? k) (procedure? k) (node? k) (string? k))))
(test #f (pare? (make-node 1 2)))

(test-end)
