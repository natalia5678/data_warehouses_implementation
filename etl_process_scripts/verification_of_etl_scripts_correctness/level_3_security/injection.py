"""Level 3 (part 2): SQL injection risk.

SQL injection happens when outside text is pasted into an SQL command, so it can
change the command. Two places are checked:
1. sqlcmd variables $(...): sqlcmd pastes their values into the script text.
2. Dynamic SQL: what the text passed to EXEC / sp_executesql is built from.
"""

import re
from collections import defaultdict

from ..utils.parser import child, nodes, normalized, object_name


SQLCMD_VARIABLE = re.compile(r"\$\(([A-Za-z_][A-Za-z_0-9]*)\)")
# Variables considered safe: in 02_ETL.py they are validated dates, an int, a 0/1 flag,
# or fixed constants (container mount path, docker service hostname, fixed 'sa' login).
RESTRICTED_INPUTS = {
    "fromdate",
    "todate",
    "csvpart",
    "keeptemporary",
    "sourcedir",
    "sourcehost",
    "sourceuser",
    # "sourcepasswordhex", # ADDED FOR SECURITY LVL AFTER ETL VERIFICATION
}


def check_sqlcmd_inputs(paths, report):
    """Checks the $(...) variables in the original files (before read_script() replaces them).

    $(SourcePassword) is a FAIL: it is a user-supplied password pasted directly into SQL.
    Any other variable not on the safe list is a REVIEW.
    """
    errors_before = report.errors
    reviews_before = report.reviews
    for path in paths:
        sql = path.read_text(encoding="utf-8-sig")
        for match in SQLCMD_VARIABLE.finditer(sql):
            name = match[1]
            line = sql.count("\n", 0, match.start()) + 1
            if name.lower() == "sourcepassword":
                report.fail(
                    f"SQL injection: {path.name}:{line} — the input text $({name}) "
                    "is pasted directly into SQL. Pass the password safely instead of string substitution."
                )
            elif name.lower() not in RESTRICTED_INPUTS:
                report.review(
                    f"SQL injection: {path.name}:{line} — check the source and type of the variable $({name})."
                )
    if report.errors == errors_before and report.reviews == reviews_before:
        report.ok("No unsafe sqlcmd input variables found.")


def _assignments(tree):
    """Returns {variable: [expressions assigned to it]} from DECLARE, SET and SELECT @x = / += ..."""
    result = defaultdict(list)
    for statement in nodes(
        tree,
        "declare_segment",
        "set_local_variable_segment",
        "select_variable_assignment",
        "select_clause_element",
    ):
        variable = None
        has_assign = False
        for piece in statement.segments:
            if piece.is_type("parameter") and variable is None:
                variable = piece.raw.lower()
            elif piece.is_type("assignment_operator") or (piece.is_code and piece.raw in {"=", "+="}):
                has_assign = True
            elif piece.is_type("expression") and variable is not None and (
                has_assign or not statement.is_type("select_clause_element")
            ):
                result[variable].append(piece)
    return result


def _command_text(execute):
    """Returns the expression with the SQL text of an EXEC, or None for a normal procedure.

    EXEC (@sql) -> the bracket. sp_executesql -> only its first (or @stmt) argument;
    the other arguments are parameters, which are passed safely.
    """
    procedure = child(execute, "object_reference")
    if procedure is None:
        return child(execute, "bracketed")
    if object_name(procedure) in {("sp_executesql",), ("sys", "sp_executesql")}:
        for index, piece in enumerate(execute.segments):
            if piece.is_type("parameter") and piece.raw.lower() == "@stmt":
                return next((x for x in execute.segments[index + 1:] if x.is_type("expression")), None)
        return child(execute, "expression")
    return None


def _pieces_to_review(expression, assigned, before, visited):
    """Yields the pieces of the SQL text that are not known to be safe.

    Safe: string literals, '+', QUOTENAME(x), CHAR(10), CASE branch outputs, and
    variables whose earlier assignments are safe.
    """
    for piece in expression.segments:
        if not piece.is_code or piece.is_type("start_bracket", "end_bracket", "quoted_literal"):
            continue
        if piece.is_type("binary_operator") and piece.raw == "+":
            continue
        if piece.is_type("parameter"):
            name = piece.raw.lower()
            earlier = [
                value for value in assigned.get(name, ())
                if value.pos_marker.source_slice.start < before
            ]
            if earlier and name not in visited:
                for value in earlier:
                    yield from _pieces_to_review(value, assigned, value.pos_marker.source_slice.start, visited | {name})
                continue
        if piece.is_type("function"):
            # QUOTENAME(name) safely wraps an identifier in [ ]. Only the 1-arg form is accepted.
            name = child(piece, "function_name")
            arguments = child(child(piece, "function_contents"), "bracketed")
            if name and normalized(name) == ("quotename",) and arguments and not child(arguments, "comma"):
                continue
            if normalized(piece) == ("char", "(", "10", ")"):
                continue
        if piece.is_type("case_expression"):
            # Only the THEN / ELSE values enter the SQL text; the WHEN condition does not.
            for branch in nodes(piece, "when_clause", "else_clause"):
                values = [part for part in branch.segments if part.is_type("expression")]
                if values:
                    yield from _pieces_to_review(values[-1], assigned, before, visited)
            continue
        if piece.is_type("expression", "bracketed"):
            yield from _pieces_to_review(piece, assigned, before, visited)
            continue
        yield piece


def check_dynamic_sql(parts, report):
    """Reports as REVIEW every unknown / unquoted piece appended to the text of an EXEC."""
    reviews_before = report.reviews
    for part in parts:
        tree = part.parsed.tree
        assigned = _assignments(tree)
        reported = set()
        for execute in nodes(tree, "execute_script_statement"):
            command = _command_text(execute)
            if command is None:
                continue
            before = execute.pos_marker.source_slice.start
            for piece in _pieces_to_review(command, assigned, before, set()):
                offset = piece.pos_marker.source_slice.start
                if offset in reported:
                    continue
                reported.add(offset)
                line = piece.pos_marker.working_line_no
                variable = f" ({piece.raw})" if piece.is_type("parameter") else ""
                report.review(
                    f"SQL injection: {part.label}:{line} — check the source of the fragment "
                    f"appended to the EXEC text{variable}. Quote identifiers with QUOTENAME() or pass values as parameters."
                )
    if report.reviews == reviews_before:
        report.ok("All dynamic EXEC statements are built exclusively from safe literals / QUOTENAME() / safe variables.")
