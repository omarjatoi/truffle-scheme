;; SRFI 41, Streams: its derived layer, the library the SRFI names (streams derived), as (srfi 41
;; derived) (design.md D21). Philip L. Bewig's sample, under its MIT-style notice, which
;; 41/derived.scm keeps and says what changed. Its _ is R7RS's, which stream-match's patterns
;; match.
(define-library (srfi 41 derived)
  (import (scheme base) (srfi 41 primitive))
  (export define-stream list->stream port->stream stream stream->list
          stream-append stream-concat stream-constant stream-drop
          stream-drop-while stream-filter stream-fold stream-for-each stream-from
          stream-iterate stream-length stream-let stream-map stream-match _
          stream-of stream-range stream-ref stream-reverse stream-scan stream-take
          stream-take-while stream-unfold stream-unfolds stream-zip)
  (include "41/derived.scm"))
