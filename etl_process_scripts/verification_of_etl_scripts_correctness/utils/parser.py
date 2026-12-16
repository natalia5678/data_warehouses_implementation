"""The only place that talks to SQLFluff.

SQLFluff turns SQL text into a tree (e.g. insert_statement -> select_statement ->
column_reference) without running it. The other modules read that tree through
the small helpers below.
"""

from dataclasses import dataclass
from functools import cache

from sqlfluff.core import FluffConfig, Lexer, Linter


# T-SQL dialect. "raw" templater: the SQL is read as it is (no Jinja templates).
# Local .sqlfluff config files are ignored, so the result is the same on every computer.
CONFIG = FluffConfig(overrides={"dialect": "tsql", "templater": "raw"}, ignore_local_config=True)
PARSER = Linter(config=CONFIG)
LEXER = Lexer(config=CONFIG)


@cache
def parse(sql):
    """Returns the SQL tree (.tree) and the syntax errors (.violations). Executes nothing."""
    return PARSER.parse_string(sql)


@cache
def tokens(sql):
    """Splits SQL into tokens (words, symbols, strings), without comments and whitespace."""
    segments, _ = LEXER.lex(sql)
    return tuple(segment for segment in segments if segment.is_code)


def normalized(sql):
    """Returns the tokens of a text or tree node in a comparable form.

    Case and brackets are ignored, so [Date] and date give the same token.
    Used to compare a fragment of code with an expected fragment.
    """
    segments = tokens(sql) if isinstance(sql, str) else sql.raw_segments
    return tuple(identifier(segment.raw) for segment in segments if segment.is_code)


def nodes(tree, *kinds):
    """Yields all nodes of the given types anywhere below tree, e.g. every "insert_statement"."""
    if tree is not None:
        yield from tree.recursive_crawl(*kinds)


def child(node, kind):
    """Returns the first direct child of the given type, or None."""
    return node.get_child(kind) if node is not None else None


def identifier(text):
    """Normalizes a name written e.g. as [DATE] or "DATE" to date."""
    return text.strip('[]"').lower()


def object_name(node):
    """Returns the parts of a name, e.g. dbo.STAY_FACT -> ('dbo', 'stay_fact')."""
    return tuple(word for word in normalized(node) if word != ".")


def sql_string(text):
    """Returns the content of an SQL string: N'it''s' -> it's."""
    return text[text.index("'") + 1:-1].replace("''", "'")


@dataclass
class SqlPart:
    """One piece of SQL to check: a whole file or a query taken from inside it."""

    name: str  # File name, e.g. load_stay_fact.sql.
    sql: str  # SQL text.
    origin: str = ""  # Where in the file a fragment comes from, e.g. "46 OPENQUERY". Empty for the whole file.
    remote: bool = False  # True for an OPENQUERY query, which runs on the source server (MarbleGuestRequest).

    @property
    def parsed(self):
        return parse(self.sql)

    @property
    def label(self):
        """Name used in messages, e.g. load_stay_fact.sql:46 OPENQUERY."""
        return f"{self.name}:{self.origin}" if self.origin else self.name
