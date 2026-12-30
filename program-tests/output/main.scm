(import (maze))

(define (greet name)
  (display "Hello, ")
  (display name))

(greet "maze")
(newline)
(move)
(write "a\tb")
(format #t "~a moves~%" 2)
(for-each display (list 1 2))
