"""Reads an SQL script and replaces its sqlcmd parts, so that it can be parsed."""

import re

from .parser import SqlPart


# Test values for the sqlcmd variables $(...). Nothing is executed, the values
# only need to give valid SQL text.
VALUES = {
    "fromdate": "2024-01-01",
    "todate": "2024-12-31",
    "csvpart": "1",
    "sourcedir": "/fixture",
    "keeptemporary": "0",
    "sourcehost": "fixture",
    "sourceuser": "fixture",
    "sourcepassword": "placeholder",
    # "sourcepasswordhex": "00", # ADDED AFTER SECURITY FIXES
}


def read_script(path, report):
    """Returns the file as an SqlPart, with the sqlcmd variables and directives replaced.

    sqlcmd is the tool that runs the scripts; $(Name) and lines like ":on error exit"
    belong to sqlcmd, not to SQL, so the parser would not understand them.
    """
    sql = path.read_text(encoding="utf-8-sig")

    def variable(match):
        # $(FromDate) -> 2024-01-01. An unknown variable is a FAIL and stays as it is.
        name = match[1].lower()
        if name not in VALUES:
            report.fail(f"{path.name} — unknown sqlcmd variable {match[0]}.")
        return VALUES.get(name, match[0])

    def directive(match):
        # Only ":on error exit" is expected. It is replaced with spaces,
        # so the line and column numbers in error messages stay the same.
        if match[0].strip().lower().split() != [":on", "error", "exit"]:
            report.fail(f"{path.name} — unknown sqlcmd command {match[0].strip()}.")
        return " " * len(match[0])

    sql = re.sub(r"(?m)^[ \t]*:\w+[^\r\n]*", directive, sql)
    sql = re.sub(r"\$\((\w+)\)", variable, sql)
    return SqlPart(path.name, sql)
