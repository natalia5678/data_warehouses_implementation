"""Builds the schema catalog: which tables exist and which columns (with types) they have.

The catalog is read from the CREATE TABLE statements in the DDL files, the
CREATE VIEW definitions of FlatTable / FlatTable2, and the working tables
(CREATE TABLE, SELECT ... INTO, and table variables DECLARE @x TABLE) in ETL scripts,
so no database is needed. check.py compares the ETL queries with it.
"""

from ..utils.parser import child, identifier, nodes, object_name


def key(name, database):
    """Returns the full name (database, schema, table); missing parts get defaults.

    DATE -> (database, "dbo", "date"), dbo.DATE -> (database, "dbo", "date").
    """
    if len(name) == 1:
        return database, "dbo", name[0]
    if len(name) == 2:
        return database, *name
    return name[-3:]


def output_name(select_element):
    """Returns the name of a projected column: its alias or trailing column name."""
    alias = child(select_element, "alias_expression")
    label = next(nodes(alias, "naked_identifier", "quoted_identifier"), None)
    if label:
        return identifier(label.raw)
    column = child(select_element, "column_reference")
    if column:
        return object_name(column)[-1]
    expr = child(select_element, "expression")
    if expr:
        col = child(expr, "column_reference")
        if col:
            return object_name(col)[-1]
    return None


def inferred_type(select_element):
    """Extracts a rough datatype string from CAST(... AS type) or TRY_CONVERT(type, ...), else ''."""
    for dt in nodes(select_element, "data_type"):
        return dt.raw.lower()
    return ""


def _columns_from_definitions(node):
    """Extracts {column_name: datatype} from column_definition nodes under node."""
    columns = {}
    for column in nodes(node, "column_definition"):
        datatype = child(column, "data_type")
        if datatype:
            label = next(piece for piece in column.segments if piece.is_code)
            columns[identifier(label.raw)] = datatype.raw.lower()
    return columns


def build(schema_parts, etl_parts):
    """Returns {(database, schema, table): {column: type}}.

    schema_parts are the DDL files from utils/paths.py (MarbleGuestRequest source,
    warehouse tables, FLAT_TABLE/FLAT_TABLE2, and the FlatTable/FlatTable2 views last).
    etl_parts are added because the ETL scripts create working tables (CREATE TABLE,
    SELECT ... INTO, and DECLARE @var TABLE).
    """
    catalog = {}
    for part in [*schema_parts, *etl_parts]:
        database = "marbleguestrequest" if part.name == "MarbleGuestRequest_schema.sql" else "marbleguestrequestdw"
        tree = part.parsed.tree

        # 1. CREATE TABLE statements (DDL + ETL temp tables like #Holiday, #LineChange, #Edge, temp_Csv*Raw).
        for table in nodes(tree, "create_table_statement"):
            ref = child(table, "table_reference")
            if ref is None:
                continue
            name = object_name(ref)
            catalog[key(name, database)] = _columns_from_definitions(table)

        # 2. Table variables: DECLARE @Index TABLE (...).
        for decl in nodes(tree, "declare_segment"):
            param = child(decl, "parameter")
            if param is not None and any(nodes(decl, "column_definition")):
                cols = _columns_from_definitions(decl)
                if cols:
                    catalog[(database, "dbo", identifier(param.raw))] = cols

        # 3. SELECT ... INTO working tables (e.g. dbo.temp_CsvBranch, #NewStay, #Version).
        for select in nodes(tree, "select_statement"):
            into = child(select, "into_table_clause")
            if into is None:
                continue
            ref = child(into, "object_reference") or child(into, "table_reference")
            if ref is None:
                continue
            name = object_name(ref)
            select_clause = child(select, "select_clause")
            if select_clause is None:
                continue
            cols = {}
            for element in select_clause.segments:
                if element.is_type("select_clause_element"):
                    col_name = output_name(element)
                    if col_name is not None:
                        cols[col_name] = inferred_type(element)
            if cols:
                catalog[key(name, database)] = cols

    # 4. Views (dbo.FlatTable and dbo.FlatTable2) from the last schema part.
    views_tree = schema_parts[-1].parsed.tree
    for view in nodes(views_tree, "create_view_statement"):
        ref = child(view, "object_reference") or child(view, "table_reference")
        view_select = next(nodes(view, "select_statement"), None)
        if ref is None or view_select is None:
            continue
        select_clause = child(view_select, "select_clause")
        if select_clause is None:
            continue
        cols = {}
        for element in select_clause.segments:
            if element.is_type("select_clause_element"):
                col_name = output_name(element)
                if col_name is not None:
                    cols[col_name] = inferred_type(element)
        catalog[key(object_name(ref), "marbleguestrequestdw")] = cols

    return catalog
