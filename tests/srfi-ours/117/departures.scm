;; SRFI 117, what tests/diff/srfi-117-list-queues.scm can't compare with chibi-scheme (that file's
;; header gives the SRFI's text), and the queue list-queue-append! returns, which the sample
;; implementation left with its first queue's last pair (117/list-queues-impl.scm).
(import (scheme base) (chibi test) (srfi 117))

(test-begin "srfi-117-departures")

;; The back after list-queue-remove-back!.
(test 2 (let ((q (list-queue 1 2 3))) (list-queue-remove-back! q) (list-queue-back q)))
(test '(1 2 4)
      (let ((q (list-queue 1 2 3)))
        (list-queue-remove-back! q)
        (list-queue-add-back! q 4)
        (list-queue-list q)))

;; list-queue-set-list! with the empty list.
(test #t (let ((q (list-queue 1 2))) (list-queue-set-list! q '()) (list-queue-empty? q)))
(test '(5) (let ((q (list-queue 1 2)))
             (list-queue-set-list! q '())
             (list-queue-add-back! q 5)
             (list-queue-list q)))

;; list-queue-append!'s queue: its back, and adding to it, with empty queues among its arguments.
(test 4 (list-queue-back (list-queue-append! (list-queue 1 2) (list-queue 3 4))))
(test '(1 2 3 4 5)
      (let ((q (list-queue-append! (list-queue 1 2) (list-queue 3 4))))
        (list-queue-add-back! q 5)
        (list-queue-list q)))
(test '(1 2 3)
      (let ((q (list-queue-append! (list-queue) (list-queue 1) (list-queue) (list-queue 2))))
        (list-queue-add-back! q 3)
        (list-queue-list q)))
(test #t (list-queue-empty? (list-queue-append! (list-queue) (list-queue))))

;; Errors where the SRFI says "it is an error": the front and back of an empty queue.
(test-error (list-queue-front (list-queue)))
(test-error (list-queue-back (list-queue)))
(test-error (list-queue-remove-front! (list-queue)))
(test-error (list-queue-remove-back! (list-queue)))

(test-end "srfi-117-departures")
