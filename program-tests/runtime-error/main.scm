(import (maze))

(define (first-step steps)
  (car steps))

(define (walk steps)
  (move)
  (list (first-step steps)))

(walk (cdr (command-line)))
