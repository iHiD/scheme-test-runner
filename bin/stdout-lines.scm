;; The procedures that main.scm calls, once bin/pass-stdout.scm has rewritten
;; it, so that each print reaches the calls pipe as @stdout_written with the
;; line of main.scm that printed it. bin/compile-program.scm compiles this
;; module into the program's folder.
(define-module (stdout-lines)
  #:use-module (rnrs io ports)
  #:export (start! on-line on-line-procedure))

(define (escape text)
  (call-with-output-string
    (lambda (port)
      (string-for-each
       (lambda (char)
         (case char
           ((#\\) (display "\\\\" port))
           ((#\tab) (display "\\t" port))
           ((#\newline) (display "\\n" port))
           ((#\return) (display "\\r" port))
           (else (write-char char port))))
       text))))

;; The text that the print that is running has written so far.
(define written (make-fluid #f))

(define calls #f)

;; A print that the pass didn't see, such as one inside a library, names the
;; innermost line of main.scm on the stack, or no line.
(define (line-on-stack)
  (let ((stack (make-stack #t)))
    (let loop ((index 0))
      (if (>= index (stack-length stack))
          ""
          (let ((source (frame-source (stack-ref stack index))))
            (if (and source (equal? (cadr source) "main.scm"))
                (number->string (+ (caddr source) 1))
                (loop (+ index 1))))))))

(define (send line text)
  (unless (string-null? text)
    (display (string-append "@stdout_written\t" line "\t" (escape text) "\n") calls)
    (force-output calls)))

;; Puts a port in place of the program's output that sends what is written to
;; it as @stdout_written. main.scm calls this before its first form.
(define (start!)
  (let ((path (getenv "INTEROP_CALLS")))
    (when path
      (set! calls (open-file path "a"))
      (let ((port (make-custom-textual-output-port
                   "stdout"
                   (lambda (text start count)
                     (let ((text (substring text start (+ start count)))
                           (so-far (fluid-ref written)))
                       (if so-far
                           (fluid-set! written (cons text so-far))
                           (send (line-on-stack) text)))
                     count)
                   #f #f #f)))
        ;; Guile writes some values a character at a time, so on-line gathers
        ;; the text, and with no buffer each piece reaches it straight away.
        (setvbuf port 'none)
        (set-current-output-port port)))))

;; Runs a print, such as display, and sends what it wrote as one event, with
;; its line.
(define (on-line line print . args)
  (if (or (not calls) (fluid-ref written))
      (apply print args)
      (with-fluids ((written '()))
        (dynamic-wind
          (lambda () #f)
          (lambda () (apply print args))
          (lambda ()
            (send (number->string line) (string-concatenate-reverse (fluid-ref written)))
            (fluid-set! written '()))))))

;; A print passed as a value, as in (for-each display items).
(define (on-line-procedure line print)
  (lambda args (apply on-line line print args)))
