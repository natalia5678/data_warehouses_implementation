"""Level 5: does the ETL code implement the business rules?

The rules are listed in rules.json. Each rule names a script, the kind of SQL
fragment (an SQLFluff node type, e.g. "expression" or "case_expression") and the
expected SQL. The rule passes when the script contains that fragment.

Keys of a rule in rules.json:
    id, description, file (script), node (node type), fragment (expected SQL),
    min_matches (optional, minimum number of matches, default 1),
    insert_table, insert_column (only for the INSERT rules, see below).
"""

import json
from pathlib import Path

from ..utils.parser import child, nodes, normalized, object_name
from ..utils.tables import target


def _insert_expression(insert, query, column):
    """Returns the value that an INSERT ... SELECT puts into the given column."""
    columns = [object_name(col)[-1] for col in nodes(child(insert, "bracketed"), "column_reference")]
    select_list = child(query, "select_clause")
    expressions = [
        element for element in select_list.segments if element.is_type("select_clause_element")
    ] if select_list else []
    if len(columns) != len(expressions) or len(set(columns)) != len(columns):
        return None
    fields = dict(zip(columns, map(normalized, expressions)))
    return fields.get(column)


def _insert_candidates(parts, rule):
    """Yields one value to compare for every INSERT into the rule's table.

    insert_source: the FROM clause of the INSERT (where the rows come from).
    insert_expression: the value put into the rule's column.
    """
    table = object_name(rule["insert_table"])
    for part in parts:
        if part.remote:
            continue
        for insert in nodes(part.parsed.tree, "insert_statement"):
            if target(insert) != table:
                continue
            query = child(insert, "select_statement")
            if rule["node"] == "insert_source":
                source = child(query, "from_clause")
                yield normalized(source) if source is not None else None
            else:
                column, = object_name(rule["insert_column"])
                yield _insert_expression(insert, query, column)


def check(parts, report):
    """Checks every rule of rules.json against the parsed ETL scripts."""
    rules_path = Path(__file__).with_name("rules.json")
    rules = json.loads(rules_path.read_text(encoding="utf-8"))
    for rule in rules:
        selected = [part for part in parts if part.name == rule["file"]]
        kind = rule["node"]
        fragment = rule["fragment"]
        expected = normalized(fragment)
        minimum = rule.get("min_matches", 1)
        if kind in ("insert_expression", "insert_source"):
            candidates = list(_insert_candidates(selected, rule))
            minimum = max(minimum, len(candidates))
        else:
            candidates = [normalized(node) for part in selected for node in nodes(part.parsed.tree, kind)]

        matches = sum(candidate == expected for candidate in candidates)
        label = f'{rule["id"]} — {rule["description"]}'
        if matches >= minimum:
            report.ok(label)
        else:
            report.fail(f"{label}. Matches: {matches}/{minimum}. Expected fragment: {fragment}")
