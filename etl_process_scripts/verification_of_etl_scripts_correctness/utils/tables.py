"""Helpers that find which tables a query uses and which table it writes to."""

from .parser import child, identifier, nodes, object_name


def in_scope(node, kind):
    """Yields nodes of the given type in this query, skipping nested SELECT/INSERT/UPDATE.

    This keeps the aliases and columns of a subquery apart from the outer query.
    """
    for item in node.segments:
        if item.is_type("select_statement", "update_statement", "insert_statement"):
            continue
        if item.is_type(kind):
            yield item
        yield from in_scope(item, kind)


def aliases(query):
    """Maps the aliases of the query's FROM clause to table names.

    FROM dbo.STAY_FACT AS sf -> {"sf": ("dbo", "stay_fact")}. A table without an alias is
    mapped by its own name.
    """
    from_clause = child(query, "from_clause")
    if from_clause is None:
        return {}
    result = {}
    for element in in_scope(from_clause, "from_expression_element"):
        table = child(child(element, "table_expression"), "table_reference")
        # Skip things in FROM that are not tables, e.g. XML.nodes(...).
        if table is None or child(table, "datatype_method"):
            continue
        name = object_name(table)
        alias = child(element, "alias_expression")
        alias_name = next(nodes(alias, "naked_identifier", "quoted_identifier"), None)
        result[identifier(alias_name.raw) if alias_name else name[-1]] = name
    return result


def target(statement):
    """Returns the table an INSERT/UPDATE writes to, e.g. ('dbo', 'guest').

    For UPDATE d ... FROM dbo.GUEST AS d the alias d is resolved to dbo.GUEST.
    """
    table = child(statement, "table_reference")
    if table is None:
        return ()
    name = object_name(table)
    if statement.is_type("update_statement") and len(name) == 1:
        return aliases(statement).get(name[0], name)
    return name
