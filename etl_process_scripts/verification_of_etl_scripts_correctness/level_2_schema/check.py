"""Level 2: do the tables and columns used by the ETL exist?

Every table and the recognized column references are looked up in the catalog
built from the DDL files and ETL working-table definitions (catalog.py).
Checks alias-qualified columns (b.BranchID), UPDATE ... SET columns, INSERT
column lists and value counts/types, and index / constraint columns.
"""

from .catalog import build, key
from ..utils.parser import child, identifier, nodes, normalized, object_name
from ..utils.tables import aliases, in_scope, target


def family(datatype):
    """Reduces a type to a rough group (text / number / date-time), e.g. INT and TINYINT are numbers."""
    base = datatype.split("(")[0].strip()
    if "char" in base or base == "sysname":
        return "text"
    if base in {"int", "integer", "bigint", "smallint", "tinyint", "decimal", "numeric", "money", "bit"}:
        return "number"
    if base.startswith(("date", "time")):
        return "date/time"
    return None


def _uses_partition_scheme(node):
    """True when an index or constraint statement places the object on PS_MONTHLY_DATE."""
    return (
        child(node, "on_partition_or_filegroup_statement") is not None
        or "ps_monthly_date" in normalized(node)
    )


def check(parts, schema_parts, report, partitioned):
    """Checks the ETL parts and the FlatTable/FlatTable2 views (last schema part) against the catalog."""
    catalog = build(schema_parts, parts)
    errors_before = report.errors
    for part in [*parts, schema_parts[-1]]:
        # OPENQUERY text runs on the source server, everything else in the warehouse.
        database = "marbleguestrequest" if part.remote else "marbleguestrequestdw"
        tree = part.parsed.tree
        # Names that look like tables but are not in the catalog, so step 1 skips them:
        # CTE names (local queries in WITH) and the alias after UPDATE (UPDATE d ... FROM dbo.GUEST AS d).
        ctes = {
            identifier(next(s.raw for s in cte.segments if s.is_code))
            for cte in nodes(tree, "common_table_expression")
        }
        updates = list(nodes(tree, "update_statement"))
        update_aliases = {
            id(child(update, "table_reference"))
            for update in updates
            if child(update, "table_reference")
            and object_name(child(update, "table_reference")) != target(update)
        }

        def fail(node, description):
            report.fail(f"{part.label}:{node.pos_marker.working_line_no} — {description}")

        # 1. Every table must exist in the catalog (sys.* views belong to SQL Server).
        for table in nodes(tree, "table_reference"):
            if child(table, "datatype_method"):
                continue  # XML.nodes() reads an XML column, not a table.
            name = object_name(table)
            full_name = key(name, database)
            if (
                id(table) in update_aliases
                or (len(name) == 1 and name[0] in ctes)
                or full_name[1] == "sys"
            ):
                continue
            if full_name not in catalog:
                fail(table, f"unknown table {table.raw}.")

        def column_type(table, column):
            """Reports a column missing from the table and returns its type ('' if unknown)."""
            columns = catalog.get(key(table, database))
            name = object_name(column)[-1]
            if columns is not None and name not in columns:
                fail(column, f"unknown column {'.'.join(table)}.{name}.")
            return columns.get(name, "") if columns is not None else ""

        # 2. Columns written with an alias, e.g. s.StayID with FROM dbo.STAY AS s.
        for query in nodes(tree, "select_statement", "update_statement"):
            bindings = aliases(query)
            for column in in_scope(query, "column_reference"):
                name = object_name(column)
                if len(name) == 2 and name[0] in bindings:
                    column_type(bindings[name[0]], column)

        # 3. The columns set by UPDATE ... SET.
        for update in updates:
            for assignment in nodes(child(update, "set_clause_list"), "set_clause"):
                column = child(assignment, "column_reference")
                if column is not None:
                    column_type(target(update), column)

        # 4. INSERT INTO table (columns) SELECT values:
        # the columns must exist and the number of columns and values must match.
        for insert in nodes(tree, "insert_statement"):
            columns = list(nodes(child(insert, "bracketed"), "column_reference"))
            types = [column_type(target(insert), column) for column in columns]
            query = child(insert, "select_statement")
            clause = child(query, "select_clause")
            if not columns or clause is None or any(nodes(clause, "wildcard_expression")):
                continue
            values = [element for element in clause.segments if element.is_type("select_clause_element")]
            if len(columns) != len(values):
                fail(insert, f"INSERT ({len(columns)}) and SELECT ({len(values)}) have a different number of columns.")
                continue
            bindings = aliases(query)
            for expected, value in zip(types, values):
                column = child(value, "column_reference")
                if column is None:
                    continue
                name = object_name(column)
                if len(name) == 2 and name[0] in bindings:
                    source_type = family(column_type(bindings[name[0]], column))
                    if source_type and family(expected) and source_type != family(expected):
                        report.review(f"{part.label} — type conversion in INSERT for {column.raw}.")

        # 5. The columns of indexes and keys. Partition-aligned statements on PS_MONTHLY_DATE
        # are checked only for the partitioned schema, where CheckoutDate / RequestDate exist.
        for index in nodes(tree, "create_index_statement", "create_columnstore_index_statement"):
            if not partitioned and _uses_partition_scheme(index):
                continue
            for column in nodes(index, "column_reference"):
                column_type(target(index), column)
        for alter in nodes(tree, "alter_table_statement"):
            if not partitioned and _uses_partition_scheme(alter):
                continue
            constraint = child(alter, "table_constraint")
            for column in nodes(child(constraint, "bracketed"), "column_reference"):
                column_type(target(alter), column)
            reference = child(constraint, "references_constraint_grammar")
            if reference is not None:
                for column in nodes(child(reference, "bracketed"), "column_reference"):
                    column_type(target(reference), column)

    if report.errors == errors_before:
        layout = "partitioned" if partitioned else "non-partitioned"
        report.ok(f"The recognized tables, columns and mappings match the {layout} schema.")
