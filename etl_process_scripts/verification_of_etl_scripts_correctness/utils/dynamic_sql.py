"""Takes the SQL out of EXEC and OPENQUERY strings, so it can be checked like normal SQL.

For the parser, EXEC(N'SELECT ...') and OPENQUERY(MARBLESRC, 'SELECT ...') contain
only a string. Here the SQL inside such strings becomes a separate SqlPart.
"""

from .parser import SqlPart, sql_string, tokens


# Scripts that construct a static dynamic-SQL @sql string controlled by a layout flag.
STATIC_DYNAMIC_FLAGS = {
    "load_stay_fact.sql": "@hascheckoutdate",
    "load_guest_request_fact.sql": "@hasrequestdate",
}


def _literal(token):
    """True for a string token: '...' or N'...'."""
    return token.raw.upper().startswith(("'", "N'"))


def _expand(pieces, variables, partitioned, flag_name=None):
    """Builds the SQL text from tokens such as N'...' + @var + N'...'.

    variables holds the already known text of the variables. Returns None when the
    expression contains anything else, because then its value is known only at run time.
    """
    result = []
    index = 0
    while index < len(pieces):
        piece = pieces[index]
        if _literal(piece):
            result.append(sql_string(piece.raw))
        elif piece.raw.lower() in variables:
            result.append(variables[piece.raw.lower()])
        elif piece.raw.upper() == "CASE" and flag_name is not None:
            # Supported CASE in load_stay_fact.sql and load_guest_request_fact.sql:
            # CASE WHEN @HasCheckoutDate = 1 THEN N'...' ELSE N'...' END
            # CASE WHEN @HasRequestDate  = 1 THEN N'...' ELSE N'...' END
            branch = pieces[index:index + 10]
            words = [token.raw.lower() for token in branch]
            if (words[:6] != ["case", "when", flag_name, "=", "1", "then"]
                    or len(branch) != 10 or words[7] != "else" or words[9] != "end"
                    or not _literal(branch[6]) or not _literal(branch[8])):
                return None
            result.append(sql_string(branch[6 if partitioned else 8].raw))
            index += 9
        else:
            return None
        # After every piece there must be either the end or a "+" and the next piece.
        index += 1
        if index == len(pieces):
            break
        if pieces[index].raw != "+" or index + 1 == len(pieces):
            return None
        index += 1
    return "".join(result) if pieces else None


def executed_sql(part, partitioned, report, review_dynamic):
    """Yields the SQL run by EXEC in this file, each as a separate SqlPart.

    Supported forms: EXEC(N'...'), EXEC(@sql) and [sys.]sp_executesql @sql.
    When the text cannot be built without running the script, it is reported as REVIEW.
    """
    pieces = tokens(part.sql)
    words = [token.raw.lower() for token in pieces]
    flag_name = STATIC_DYNAMIC_FLAGS.get(part.name)
    variables = {}
    for index, word in enumerate(words):
        # Remember the value of: SET/DECLARE @sql = <expression>; in static dynamic-SQL scripts.
        if flag_name is not None and word in ("declare", "set"):
            variable = words[index + 1:index + 2]
            if variable == ["@sql"]:
                end = words.index(";", index) if ";" in words[index:] else len(words)
                if "=" in words[index:end] and "," not in words[index:index + 3]:
                    start = words.index("=", index, end) + 1
                    value = _expand(pieces[start:end], variables, partitioned, flag_name)
                    variables.pop("@sql", None)
                    if value is not None:
                        variables["@sql"] = value

        if word not in ("exec", "execute") or index + 1 == len(words):
            continue
        following = words[index + 1:index + 4]
        if following[0] == "(":
            # EXEC(N'...') or EXEC(@sql): exactly one token between the brackets.
            end = index + 3
            expression = pieces[index + 2:end] if words[end:end + 1] == [")"] else ()
        elif following[:3] == ["sys", ".", "sp_executesql"]:
            expression = pieces[index + 4:index + 5]
        elif following[0] == "sp_executesql":
            expression = pieces[index + 2:index + 3]
        else:
            continue  # A normal procedure call, e.g. EXEC sp_addlinkedserver.
        line = pieces[index].pos_marker.working_line_no
        label = f"{line} EXEC"
        sql = _expand(expression, variables, partitioned, flag_name)
        if sql is not None:
            yield SqlPart(part.name, sql, label)
        elif review_dynamic:
            report.review(f"{part.name}:{label} — the SQL text depends on run time or has an unsupported format.")


def openqueries(part):
    """Yields (start, end, server, query text) for every OPENQUERY(server, '...') in the part."""
    pieces = tokens(part.sql)
    for index, piece in enumerate(pieces):
        if piece.raw.lower() != "openquery":
            continue
        # Expected tokens: ( server , 'query' )
        arguments = pieces[index + 1:index + 6]
        if len(arguments) == 5:
            left, server, comma, query, right = arguments
            if (left.raw, comma.raw, right.raw) == ("(", ",", ")") and _literal(query):
                start = piece.pos_marker.source_slice.start
                end = right.pos_marker.source_slice.stop
                yield start, end, server.raw.strip('[]"'), sql_string(query.raw)


def embedded_sql(scripts, partitioned, report, review_dynamic=True):
    """Returns the scripts plus the SQL taken out of their EXEC and OPENQUERY strings.

    E.g. load_stay_fact.sql gives three kinds of parts: the file itself, the SQL
    run by its EXEC, and the SELECT inside OPENQUERY (marked remote=True).
    """
    parts = []
    for script in scripts:
        parts.extend([script, *executed_sql(script, partitioned, report, review_dynamic)])
    # OPENQUERY may also be inside an EXEC text, so all parts found so far are searched.
    for part in parts.copy():
        for start, _, _, sql in openqueries(part):
            line = part.sql.count("\n", 0, start) + 1
            origin = f"{part.origin}:" if part.origin else ""
            parts.append(SqlPart(part.name, sql, f"{origin}{line} OPENQUERY", remote=True))
    return parts
