(define-module (interop)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 threads)
  #:export (exec-interop source-line))

(define lock (make-mutex))
(define calls #f)
(define replies #f)

(define (stop code)
  (flush-all-ports)
  ;; primitive-_exit raises nothing, so no handler or dynamic-wind in the program's code runs.
  (primitive-_exit code))

(define (pipe variable mode)
  (let ((path (getenv variable)))
    (unless path
      (display "INTEROP_CALLS and INTEROP_REPLIES must name the two pipes.\n" (current-error-port))
      (stop 1))
    (open-file path mode)))

(define (text value)
  (cond
   ((string? value) value)
   ((boolean? value) (if value "true" "false"))
   (else (object->string value display))))

(define (request name line args)
  (display (string-join (map text (cons* name line args)) "\t") calls)
  (newline calls)
  (force-output calls)
  (let* ((line (read-line replies))
         (reply (if (string? line) line ""))
         (tab (string-index reply #\tab))
         (status (if tab (substring reply 0 tab) reply)))
    (cond
     ((string=? status "ok") (if tab (substring reply (+ tab 1)) ""))
     ((string=? status "done") (stop 0))
     (else (stop 1)))))

;; Sends a call with the line of the student's code that made it, and returns the reply's value.
;; The build loads this file too, so the first call opens the pipes and sends program_started.
(define (exec-interop name line . args)
  (with-mutex lock
    (unless calls
      (set! calls (pipe "INTEROP_CALLS" "a"))
      (set! replies (pipe "INTEROP_REPLIES" "r"))
      (request "program_started" 0 '()))
    (request name line args)))

;; The line of a piece of the student's code, counted from 1, or 0 if Guile has no position for it.
(define (source-line stx)
  (let ((line (assq-ref (or (syntax-source stx) '()) 'line)))
    (if line (+ line 1) 0)))
