# Reads what guild printed when main.scm didn't compile, and prints the
# @error_raised event for it. Guild names the place as main.scm:<line>:<column>.
# A macro's error comes after a line "Syntax error:", and its column counts from
# 0. Any other error is the reader's, and its column is the one after the
# character that it stopped at. If the reader stopped at the end of the file,
# the line is the file's last line, which the build passes as last_line.
function escape(text) {
    gsub(/\\/, "\\\\", text)
    gsub(/\t/, "\\t", text)
    gsub(/\r/, "\\r", text)
    return text
}

{
    raw = raw (NR > 1 ? "\\n" : "") escape($0)
    if ($0 == "Syntax error:") syntax = 1
    if (line == "" && match($0, /^main\.scm:[0-9]+:[0-9]+: /)) {
        split(substr($0, 1, RLENGTH - 2), place, ":")
        line = place[2] + 0
        column = place[3] + 1
        message = substr($0, RLENGTH + 1)
    }
    if ($0 != "") last = $0
}

END {
    if (line == "") {
        printf "@error_raised\tcompile\t\t\t%s\traw\t%s\n", escape(last), raw
    } else {
        if (!syntax) column = column > 2 ? column - 2 : 1
        if (last_line > 0 && line > last_line) line = last_line
        printf "@error_raised\tsyntax\t%d\t%s\t%s\tfile\tmain.scm\tstart_column\t%d\traw\t%s\n", line, syntax ? "syntax-error" : "read-error", escape(message), column, raw
    }
}
