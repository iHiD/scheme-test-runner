#!/usr/bin/env sh

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, with main.scm as its entry file

# Output:
# The compiler's error output and exit code. If main.scm doesn't compile, the
# error is also sent on the calls pipe as @error_raised.
# Each .scm file in the folder is compiled to a .go file next to it, and main.scm is
# compiled with the passes in bin/pass-*.scm (see bin/compile-program.scm).

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' > "${INTEROP_CALLS}"
fi

bin_dir="$(cd "$(dirname "$0")" && pwd)"

cd "$1" || exit 1

# main.scm is compiled last, so the compiler loads the compiled form of each module it imports.
for file in *.scm; do
    [ "${file}" = main.scm ] && continue
    guild compile -L . -o "${file%.scm}.go" "${file}" > /dev/null || exit $?
done

# Each pass in bin/pass-*.scm rewrites main.scm as bin/compile-program.scm compiles it.
# If that compile fails, guild compiles main.scm on its own, so a program that doesn't
# compile gives guild's own error.
pass_errors=$(mktemp)
if guile -L . -C . "${bin_dir}/compile-program.scm" main.scm main.go 2> "${pass_errors}"; then
    cat "${pass_errors}" >&2
    rm "${pass_errors}"
    exit 0
fi
rm "${pass_errors}"

# If main.scm doesn't compile, the caller also gets the error as data, read from guild's output.
if ! errors=$(guild compile -L . -o main.go main.scm 2>&1 > /dev/null); then
    printf '%s\n' "${errors}" >&2
    if [ -n "${INTEROP_CALLS:-}" ]; then
        printf '%s\n' "${errors}" | awk -v last_line="$(wc -l < main.scm)" -f "${bin_dir}/compile-error.awk" >> "${INTEROP_CALLS}"
    fi
    exit 1
fi
[ -n "${errors}" ] && printf '%s\n' "${errors}" >&2
exit 0
