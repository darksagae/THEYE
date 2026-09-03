"""
Prepares every SQL statement in the school and manager companions' VBA
against the real database the desktop app creates.

The static checker proves the placeholder counts line up. This proves the
*columns exist* — that `fee_items.term_id` is really called that, that
`students.registration_no` is not `reg_no`, that a join names a table that is
there. Those are the errors that otherwise wait until somebody clicks a
button in Excel with a room full of parents outside.

SQLite's EXPLAIN compiles a statement without running it, so this is
read-only against a live database: nothing is inserted, updated or deleted.

    python3 excel_pos/tools/check_sql_against_db.py

Needs a seeded database per product — run each app's tool/seed_demo.dart
first, or just run the app once.
"""
import glob
import os
import re
import sqlite3
import sys

ROOT = os.path.join(os.path.dirname(__file__), "..")
HOME = os.path.expanduser("~")

PRODUCTS = {
    "school_manager": "SchoolManager/data/school.db",
    "secondary_manager": "SecondaryManager/data/secondary.db",
    "campus_manager": "CampusManager/data/campus.db",
    "property_manager": "PropertyManager/data/property.db",
    "membership_manager": "MembershipManager/data/membership.db",
    "restaurant_manager": "RestaurantManager/data/restaurant.db",
    "social_manager": "SocialManager/data/social.db",
}


def join_continuations(src):
    return re.sub(r"\s+_\r?\n\s*", " ", src)


def constant_functions(product):
    """Zero-argument Public Functions returning one string literal.

    mod_App builds a couple of statements as
    `"... WHERE " & mod_Config.IdColumn() & " = ?"`, and dropping the spliced
    part would leave a statement that cannot compile for a reason that is not
    a bug. Resolving them keeps those statements covered.
    """
    out = {}
    for path in glob.glob(os.path.join(ROOT, product, "modules", "*.bas")):
        module = os.path.splitext(os.path.basename(path))[0]
        flat = join_continuations(open(path).read())
        for m in re.finditer(
                r"Public Function (\w+)\(\)\s+As String\s*\n\s*\1\s*=\s*"
                r'"([^"]*)"\s*\n\s*End Function', flat):
            out[f"{module}.{m.group(1)}"] = m.group(2)
    return out


def resolve(expr, constants):
    """Splices resolvable function calls into the literal stream."""
    for name, value in constants.items():
        expr = expr.replace(f"{name}()", f'"{value}"')
    return expr


def statements(src, constants=None):
    """Every SQL string the module builds, however it is spelled.

    Two shapes: a literal passed straight to SQL_Query/SQL_Exec, and a
    `Public Function XSql()` that concatenates fragments and returns them.
    """
    flat = join_continuations(src)
    out = []

    constants = constants or {}
    for m in re.finditer(r"Public Function (\w+Sql)\(.*?\).*?\n(.*?)End Function",
                         flat, re.S):
        body = m.group(2)
        assign = re.search(r"=\s*(.*)$", body.strip(), re.S)
        if not assign:
            continue
        sql = "".join(re.findall(r'"([^"]*)"', resolve(assign.group(1), constants)))
        if sql.strip():
            out.append((m.group(1), sql))

    for m in re.finditer(r"(SQL_Query|SQL_Exec)\s*\((.*?)\)\s*(?:Then|$|\r?\n)",
                         flat, re.M | re.S):
        body = m.group(2)
        arr = re.search(r"Array\((.*)\)\s*$", body)
        head = body[: arr.start()] if arr else body
        sql = "".join(re.findall(r'"([^"]*)"', resolve(head, constants)))
        if sql.strip().lower().startswith(
                ("select", "insert", "update", "delete", "with")):
            out.append((m.group(1), sql))

    return out


def main():
    problems = []
    for product, rel in PRODUCTS.items():
        db = os.path.join(HOME, "Theye", rel)
        if not os.path.exists(db):
            problems.append(f"{product}: no database at {db} — seed it first")
            continue

        conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
        constants = constant_functions(product)
        checked = 0
        for path in sorted(glob.glob(os.path.join(ROOT, product, "modules", "*.bas"))):
            module = os.path.splitext(os.path.basename(path))[0]
            for where, sql in statements(open(path).read(), constants):
                sql = " ".join(sql.split())
                try:
                    conn.execute("EXPLAIN " + sql, [None] * sql.count("?"))
                    checked += 1
                except sqlite3.Error as e:
                    problems.append(
                        f"{product}/{module} {where}: {e}\n      {sql[:150]}")
        conn.close()
        print(f"checked {product}: {checked} statements compile")

    if problems:
        print()
        for p in problems:
            print("  ✗", p)
        print(f"\n{len(problems)} problem(s)")
        return 1
    print("\nevery statement compiles against the real schema")
    return 0


if __name__ == "__main__":
    sys.exit(main())
