"""Level 3 (part 1): does the ETL write and delete only what it is allowed to?

Every script may write only to its own target table(s) and to working tables
(#* / temp_* / @tablevar); dangerous statements are allowed only in listed cases.
The SQL injection part is in injection.py.
"""

from ..utils.dynamic_sql import openqueries
from ..utils.parser import child, nodes, normalized, object_name
from ..utils.tables import target


# Script -> the only permanent table(s) it may write to. Working tables are always allowed.
TARGETS = {
    "create_load_time_dimension.sql": {"time"},
    "create_load_date_dimension.sql": {"date"},
    "create_load_junk_dimension.sql": {"junk"},
    "load_hotel_branch_dimension.sql": {"hotel_branch"},
    "load_room_dimension.sql": {"room"},
    "load_stay_profile_dimension.sql": {"stay_profile"},
    "load_guest_dimension.sql": {"guest"},
    "load_employee_dimension.sql": {"employee"},
    "load_employee_hierarchy_bridge.sql": {"bridge_employee_hierarchy"},
    "load_stay_fact.sql": {"stay_fact"},
    "load_guest_request_fact.sql": {"guest_request"},
    "load_flat_table.sql": {"flat_table", "flat_table2"},
}

# Scripts allowed to run ALTER TABLE ... ADD CONSTRAINT (primary and foreign keys).
KEY_FILES = {
    "create_clustered_indexes_dimensions.sql",
    "create_clustered_columnstore_index_facts.sql",
    "create_foreign_keys_dimensions.sql",
    "create_foreign_keys_facts.sql",
}

# Scripts allowed to run ALTER INDEX (REBUILD / REORGANIZE).
INDEX_FILES = {
    "create_nonclustered_indexes_dimensions.sql",
    "create_nonclustered_indexes_facts.sql",
    "create_clustered_columnstore_index_facts.sql",
    "load_flat_table.sql",
}

# Scripts allowed to disable/enable constraints & indexes around loads.
CONSTRAINT_TOGGLE_FILES = {
    "disable_constraints_dimensions.sql",
    "disable_constraints_facts.sql",
    "enable_constraints_dimensions.sql",
    "enable_constraints_facts.sql",
}

# Allowed TRUNCATE targets: (script_filename, table_name).
ALLOWED_TRUNCATES = {
    ("load_flat_table.sql", "flat_table"),
    ("load_flat_table.sql", "flat_table2"),
    ("load_employee_hierarchy_bridge.sql", "bridge_employee_hierarchy"),
}


def local(name):
    """True for an object of the warehouse's dbo schema (no other server or database)."""
    return bool(name) and name[:-1] in ((), ("dbo",), ("marbleguestrequestdw", "dbo"))


def temporary(name):
    """True for a working object of the ETL: #name, temp_name, or table variable @name."""
    return local(name) and name[-1].startswith(("#", "temp_", "@"))


def check(parts, report):
    """Checks every statement: its type, the script it is in and its target object.

    E.g. an INSERT into dbo.STAY_FACT is allowed only in load_stay_fact.sql.
    """
    errors_before = report.errors
    for part in parts:
        tree = part.parsed.tree
        filename = part.name

        def fail(statement, message):
            line = statement.pos_marker.working_line_no
            report.fail(f"{part.label}:{line} — {message}")

        # 1. Access to other servers: OPENQUERY only to MARBLESRC, and four-part
        # names (server.database.schema.table) only for MARBLESRC.MarbleGuestRequest.
        for _, _, server, _ in openqueries(part):
            if server.lower() != "marblesrc":
                report.fail(f"{part.label} — OPENQUERY uses a server other than MARBLESRC ({server}).")

        for table in nodes(tree, "table_reference"):
            if child(table, "datatype_method"):
                continue
            name = object_name(table)
            if len(name) > 3 and (part.remote or name[:2] != ("marblesrc", "marbleguestrequest")):
                fail(table, f"forbidden table name with an external server: {table.raw}.")

        # 2. Top-level statements.
        for wrapper in nodes(tree, "statement"):
            statement = next((item for item in wrapper.segments if item.is_code), None)
            if statement is None:
                continue
            words = normalized(statement)
            if not words:
                continue
            # OPENQUERY text runs on the source server: it may only read.
            if part.remote and words[0] not in {"select", "with"}:
                fail(statement, "OPENQUERY may contain only a SELECT query.")
            if words[0] in {"grant", "revoke", "deny"}:
                fail(statement, f"forbidden statement {words[0].upper()}.")
            if words[0] == "use":
                expected = "master" if filename == "create_link_to_data_source.sql" else "marbleguestrequestdw"
                if words[1:] != (expected,):
                    fail(statement, f"forbidden database after USE (expected {expected}).")
            # DROP only for working objects (#* or temp_*).
            if words[0] == "drop":
                objects = list(nodes(statement, "table_reference", "function_name"))
                if words[1] not in {"table", "function"} or not objects or any(
                    not temporary(object_name(obj)) for obj in objects
                ):
                    fail(statement, "forbidden DROP. Only a working object (#* / temp_*) may be dropped.")
            # TRUNCATE only for FLAT_TABLE / FLAT_TABLE2 (rebuild) and BRIDGE_EMPLOYEE_HIERARCHY (rebuild).
            if words[0] == "truncate":
                tbl = target(statement)
                if not (local(tbl) and (filename, tbl[-1]) in ALLOWED_TRUNCATES):
                    fail(statement, "TRUNCATE is allowed only for FLAT_TABLE / FLAT_TABLE2 and BRIDGE_EMPLOYEE_HIERARCHY rebuilds.")
            # ALTER only for keys, indexes, and constraint toggles in the listed scripts.
            if words[0] == "alter":
                valid = local(target(statement)) and (
                    (words[1] == "table" and filename in KEY_FILES and "add" in words and "constraint" in words)
                    or (words[1] == "index" and filename in INDEX_FILES)
                    or (words[1] in {"table", "index"} and filename in CONSTRAINT_TOGGLE_FILES)
                )
                if not valid:
                    fail(statement, "forbidden ALTER operation.")
            # CREATE only for working tables/functions and for indexes in the warehouse.
            if words[0] == "create":
                function = child(statement, "object_reference")
                if words[1] == "function":
                    valid = function is not None and temporary(object_name(function))
                elif words[1] == "table":
                    valid = temporary(target(statement))
                else:
                    valid = "index" in words[:4] and local(target(statement))
                if not valid:
                    fail(statement, "forbidden CREATE operation.")

        # 3. Writes, searched in the whole tree (also inside WITH and TRY/CATCH blocks).
        for statement in nodes(tree, "delete_statement", "merge_statement"):
            fail(statement, f"forbidden statement {normalized(statement)[0].upper()}.")

        for statement in nodes(tree, "insert_statement", "update_statement", "bulk_insert_statement"):
            name = target(statement)
            allowed_targets = TARGETS.get(filename, set())
            if part.remote or not local(name) or not (temporary(name) or name[-1] in allowed_targets):
                fail(statement, f"forbidden write target ({'.'.join(name)}).")
            if statement.is_type("bulk_insert_statement") and (
                filename != "create_load_temporary_tables_from_data_sources.sql" or not temporary(name)
            ):
                fail(statement, "BULK INSERT is allowed only in the file import step.")

        for select in nodes(tree, "select_statement"):
            into = child(select, "into_table_clause")
            if into is not None:
                table = child(into, "object_reference") or child(into, "table_reference")
                if part.remote or table is None or not temporary(object_name(table)):
                    fail(select, "forbidden SELECT INTO target (only working tables allowed).")

        # 4. Procedures called by EXEC: sp_executesql, EXEC(@sql), plus linked-server procs for MARBLESRC.
        for execute in nodes(tree, "execute_script_statement"):
            proc = child(execute, "object_reference")
            if proc is None:
                if part.origin:
                    report.review(f"{part.label} — nested EXEC to review.")
                continue
            name = ".".join(object_name(proc))
            linked = {"sp_dropserver", "sp_addlinkedserver", "sp_addlinkedsrvlogin"}
            if name not in {"sp_executesql", "sys.sp_executesql"} and not (
                filename == "create_link_to_data_source.sql"
                and name in linked
                and "n'marblesrc'" in normalized(execute)
            ):
                fail(execute, f"forbidden procedure {name}.")

    if report.errors == errors_before:
        report.ok("The recognized SQL operations follow the write and access rules.")
