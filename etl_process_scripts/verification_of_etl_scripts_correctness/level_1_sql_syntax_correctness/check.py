"""Level 1: is the SQL syntax correct?

Every ETL script and every SQL taken out of EXEC / OPENQUERY is parsed by
SQLFluff (T-SQL dialect). Each syntax error is reported with file, line and column.
"""


def check(parts, report):
    errors = sum(check_syntax(part, report) for part in parts)
    if errors == 0:
        report.ok(f"Every SQL part ({len(parts)} checked) was parsed without syntax errors.")


def check_syntax(part, report):
    """Reports every syntax error that SQLFluff found in one part and returns their number."""
    parsed = part.parsed
    for error in parsed.violations:
        report.fail(f"{part.label}:{error.line_no}:{error.line_pos} — {error.desc()}")
    return len(parsed.violations)
