"""Level 4: does the ETL code protect the data quality of the warehouse?

Two things are checked in the SQL tree (nothing is executed):
1. No duplicates: every INSERT into a fact or dimension table skips rows that
   already exist, using the WHERE NOT EXISTS filter expected in rules.py.
2. SCD2 history is kept: an UPDATE of GUEST changes only IsCurrent, an UPDATE
   of EMPLOYEE changes only ValidTo and IsCurrent, and no DELETE/TRUNCATE/DROP
   removes rows of these tables.
"""

from .rules import INSERT_GUARDS, SCD2_ALLOWED_UPDATE_COLUMNS, STAGING_GUARD_TABLES
from ..utils.parser import child, nodes, normalized, object_name
from ..utils.tables import aliases, target


def _insert_filter(all_file_parts, part, insert, table):
    """Returns the WHERE clause that filters duplicate rows for this INSERT."""
    select = child(insert, "select_statement")
    staging = STAGING_GUARD_TABLES.get(table)
    if staging is None:
        return child(select, "where_clause")

    # STAY_FACT and GUEST_REQUEST filter duplicates while populating #NewStay / #NewRequest,
    # then insert all rows from that staging table inside dynamic SQL.
    if (staging,) in aliases(select).values():
        for file_part in all_file_parts:
            if file_part.remote or file_part.origin:
                continue
            for sel in nodes(file_part.parsed.tree, "select_statement"):
                into = child(sel, "into_table_clause")
                if into is None:
                    continue
                ref = child(into, "object_reference") or child(into, "table_reference")
                if ref is not None and object_name(ref)[-1:] == (staging,):
                    return child(sel, "where_clause")
    return None


def _check_insert_guards(parts, report):
    """For every table in INSERT_GUARDS, compares the WHERE of its INSERT with the expected filter."""
    for table, (filename, guard) in INSERT_GUARDS.items():
        expected = normalized(guard)
        file_parts = [part for part in parts if part.name == filename]
        inserts = [
            (part, insert)
            for part in file_parts if not part.remote
            for insert in nodes(part.parsed.tree, "insert_statement")
            if target(insert)[-1:] == (table,)
        ]
        if not inserts:
            report.fail(f"{filename}: no INSERT into {table.upper()}.")
            continue
        for part, insert in inserts:
            where = _insert_filter(file_parts, part, insert, table)
            if where is not None and normalized(where) == expected:
                report.ok(f"{table.upper()}: the code skips inserting an existing record.")
            else:
                line = insert.pos_marker.working_line_no
                report.fail(f"{part.label}:{line} — INSERT into {table.upper()} without the expected NOT EXISTS filter.")


def _is_scd2(name):
    """True for one of the SCD2 tables of the warehouse, e.g. ('dbo', 'guest')."""
    return (
        bool(name)
        and name[-1] in SCD2_ALLOWED_UPDATE_COLUMNS
        and name[:-1] in ((), ("dbo",), ("marbleguestrequestdw", "dbo"))
    )


def _check_history(parts, report):
    """Checks that the SCD2 history of GUEST and EMPLOYEE is never overwritten or deleted."""
    seen_updates = set()
    for part in parts:
        if part.remote:
            continue
        tree = part.parsed.tree

        for update in nodes(tree, "update_statement"):
            name = target(update)
            if not _is_scd2(name):
                continue
            table = name[-1]
            seen_updates.add(table)
            columns = {
                object_name(column)[-1]
                for clause in nodes(child(update, "set_clause_list"), "set_clause")
                if (column := child(clause, "column_reference")) is not None
            }
            allowed = SCD2_ALLOWED_UPDATE_COLUMNS[table]
            if columns and columns <= allowed:
                cols_text = ", ".join(sorted(columns))
                report.ok(f"{table.upper()}: UPDATE changes only allowed SCD2 column(s) ({cols_text}).")
            else:
                line = update.pos_marker.working_line_no
                expected_text = ", ".join(sorted(allowed))
                report.fail(
                    f"{part.label}:{line} — UPDATE of {table.upper()} should change only ({expected_text}), "
                    f"found ({', '.join(sorted(columns))})."
                )

        # Removing rows of an SCD2 table destroys history.
        for statement in nodes(tree, "delete_statement", "truncate_table", "drop_table_statement"):
            if statement.is_type("drop_table_statement"):
                names = [object_name(ref) for ref in nodes(statement, "table_reference")]
            else:
                name = target(statement)
                if len(name) == 1:
                    name = aliases(statement).get(name[0], name)
                names = [name]
            for name in names:
                if _is_scd2(name):
                    line = statement.pos_marker.working_line_no
                    operation = normalized(statement)[0].upper()
                    report.fail(f"{part.label}:{line} — {operation} removes the history of {name[-1].upper()}.")

    for table in sorted(set(SCD2_ALLOWED_UPDATE_COLUMNS) - seen_updates):
        report.fail(f"{table.upper()}: no recognized UPDATE closing old SCD2 versions.")


def check(parts, report):
    _check_insert_guards(parts, report)
    _check_history(parts, report)
