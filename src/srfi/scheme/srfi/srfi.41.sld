;; SRFI 41, Streams (design.md D21; docs/srfi.md): Philip L. Bewig's sample, from the SRFI 41
;; repository, under the MIT-style notice its files keep. As the sample's (streams), the union of
;; its two sublibraries, (srfi 41 primitive) and (srfi 41 derived), whose streams are R7RS's
;; promises (41/primitive.scm says what changed).
(define-library (srfi 41)
  (import (srfi 41 primitive) (srfi 41 derived))
  (export stream-null stream-cons stream? stream-null? stream-pair? stream-car
          stream-cdr stream-lambda define-stream list->stream port->stream stream
          stream->list stream-append stream-concat stream-constant stream-drop
          stream-drop-while stream-filter stream-fold stream-for-each stream-from
          stream-iterate stream-length stream-let stream-map stream-match _
          stream-of stream-range stream-ref stream-reverse stream-scan stream-take
          stream-take-while stream-unfold stream-unfolds stream-zip))
