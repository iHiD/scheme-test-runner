#!/usr/bin/env sh

# Synopsis:
# Run the program in a folder once, after bin/build-program.sh has built it.

# Arguments:
# $1: path to the folder that holds the program

# Environment:
# INTEROP_CALLS and INTEROP_REPLIES are the paths of two named pipes, set by the caller.
# The program inherits them, and its library uses them to talk to the caller.

# Output:
# The program's output, error output and exit code. If the program stops with an
# error, the error is also sent on the calls pipe as @error_raised.

# Example:
# INTEROP_CALLS=/tmp/calls INTEROP_REPLIES=/tmp/replies ./bin/run-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/run-program.sh path/to/program/folder/" >&2
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
fi

bin_dir="$(cd "$(dirname "$0")" && pwd)"

cd "$1" || exit 1

if [ ! -f main.go ]; then
    echo "$1 has no built program. Run bin/build-program.sh first." >&2
    exit 1
fi

# If the program stops with an error that nothing catches, report-errors sends it
# on the calls pipe as data, and prints it as Guile does.
exec guile -L . -C . -l "${bin_dir}/report-errors.scm" -c '(report-errors (lambda () (load-compiled "main.go")))'
