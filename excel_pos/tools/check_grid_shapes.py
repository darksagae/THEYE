"""
Checks that every grid agrees about how wide it is.

There are three separate statements of a grid's width and nothing else makes
them agree:

  1. the SELECT in mod_Config, which decides how many columns come back
  2. the declared count (GridColumns(i), RollColumnCount()) that mod_App loops to
  3. the header row the generator drew in the .xlsx

mod_App writes `rows(r, c)` for c = 1 to the declared count. Declare one more
than the SELECT returns and it walks off the end of the array at run time;
declare one fewer and a column silently never fills. Draw a different number of
headers and the data lands under the wrong titles, which is the worst of the
three because it looks like it worked.

`check_modules.py` cannot see this — it counts placeholders, not result
columns — and `check_sql_against_db.py` proves the statement compiles, not that
anything downstream expects its shape. So this runs the SELECT with `LIMIT 0`
against the real database and reads the width off the cursor.

    python3 excel_pos/tools/check_grid_shapes.py

Needs a seeded database per product, same as check_sql_against_db.py.
"""
import glob
import os
import re
import sqlite3
import sys

import openpyxl

ROOT = os.path.join(os.path.dirname(__file__), "..")
HOME = os.path.expanduser("~")

# The manager family: a table-driven set of grids, plus an optional desk.
MANAGERS = {
    "property_manager": "PropertyManager/data/property.db",
    "membership_manager": "MembershipManager/data/membership.db",
    "restaurant_manager": "RestaurantManager/data/restaurant.db",
    "social_manager": "SocialManager/data/social.db",
}

# The school family: one roll sheet, plus a fee grid mod_App hardcodes at 6.
SCHOOLS = {
    "school_manager": ("SchoolManager/data/school.db", "Pupils"),
    "secondary_manager": ("SecondaryManager/data/secondary.db", "Students"),
    "campus_manager": ("CampusManager/data/campus.db", "Students"),
}

# Where each family's generator draws its header row.
MANAGER_GRID_HEAD = 6
MANAGER_DESK_HEAD = 14
SCHOOL_ROLL_HEAD = 6


def flat(src):
    return re.sub(r"\s+_\r?\n\s*", " ", src)


def bodies(src):
    return dict(re.findall(
        r"Public Function (\w+)\(.*?\).*?\n(.*?)End Function", flat(src), re.S))


def sql_of(body):
    assign = re.search(r"=\s*(.*)$", body.strip(), re.S)
    if not assign:
        return ""
    return " ".join(
        "".join(re.findall(r'"([^"]*)"', assign.group(1))).split())


def width_of(conn, sql):
    """Result width, without running the query for real."""
    cur = conn.execute(sql, [None] * sql.count("?"))
    n = len(cur.description)
    cur.close()
    return n


def headers_at(ws, row):
    n = 0
    for c in range(1, 40):
        if ws.cell(row=row, column=c).value in (None, ""):
            break
        n += 1
    return n


def open_product(product, rel):
    db = os.path.join(HOME, "Theye", rel)
    if not os.path.exists(db):
        return None, None, f"{product}: no database at {db} — seed it first"
    books = glob.glob(os.path.join(ROOT, product, "*.xlsx"))
    if not books:
        return None, None, f"{product}: no .xlsx workbook found"
    return (sqlite3.connect(f"file:{db}?mode=ro", uri=True),
            openpyxl.load_workbook(books[0]), None)


def check_manager(product, rel, problems):
    conn, book, err = open_product(product, rel)
    if err:
        problems.append(err)
        return 0

    src = open(os.path.join(ROOT, product, "modules", "mod_Config.bas")).read()
    fns, f = bodies(src), flat(src)

    declared = {int(a): int(b)
                for a, b in re.findall(r"Case (\d+): GridColumns = (\d+)", f)}
    sheets = {int(a): b
              for a, b in re.findall(r'Case (\d+): GridSheet = "([^"]+)"', f)}
    selects = {int(a): b
               for a, b in re.findall(r"Case (\d+): GridSelect = (\w+)\(\)", f)}
    checked = 0

    for i in sorted(sheets):
        name = sheets[i]
        if i not in selects or selects[i] not in fns:
            problems.append(f"{product}: grid {i} ({name}) has no GridSelect")
            continue
        if name not in book.sheetnames:
            problems.append(f"{product}: grid {i} names sheet \"{name}\", "
                            f"workbook has {book.sheetnames}")
            continue
        n_sql = width_of(conn, sql_of(fns[selects[i]]))
        n_hdr = headers_at(book[name], MANAGER_GRID_HEAD)
        if not (n_sql == declared.get(i) == n_hdr):
            problems.append(
                f"{product}/{name}: SELECT returns {n_sql}, GridColumns says "
                f"{declared.get(i)}, the sheet has {n_hdr} headers")
        checked += 1

        # GridRequired must point at columns that exist, and never at column 1
        # — a blank id is what makes a row new, so requiring it would make
        # every insert impossible.
        req = re.search(r"Case %d: GridRequired = Array\(([^)]*)\)" % i, f)
        if req and req.group(1).strip():
            for col in [int(x) for x in re.findall(r"\d+", req.group(1))]:
                if col == 1:
                    problems.append(f"{product}/{name}: GridRequired includes "
                                    f"column 1, the id — no row could ever be new")
                elif col > n_sql:
                    problems.append(f"{product}/{name}: GridRequired names "
                                    f"column {col}, the grid has {n_sql}")

    if "HasDesk = True" in f:
        sheet = re.search(r'DeskSheet = "([^"]+)"', f).group(1)
        n_sql = width_of(conn, sql_of(fns["DeskRowsSql"]))
        n_dec = int(re.search(r"DeskColumnCount = (\d+)", f).group(1))
        n_hdr = headers_at(book[sheet], MANAGER_DESK_HEAD)
        if not (n_sql == n_dec == n_hdr):
            problems.append(
                f"{product}/{sheet}: desk SELECT returns {n_sql}, "
                f"DeskColumnCount says {n_dec}, the sheet has {n_hdr} headers")
        # mod_App reads rows(1, 1) as the id and rows(1, 2) as a name to put
        # on the receipt line.
        n_look = width_of(conn, sql_of(fns["DeskLookupSql"]))
        if n_look != 2:
            problems.append(f"{product}: DeskLookupSql returns {n_look} "
                            f"columns; mod_App reads an id and a name")
        checked += 1

    # mod_App reads six scalars off the dashboard and RecentColumnCount rows.
    n_dash = width_of(conn, sql_of(fns["DashboardSql"]))
    if n_dash != 6:
        problems.append(f"{product}: DashboardSql returns {n_dash} scalars, "
                        f"mod_App reads 6")
    n_recent = width_of(conn, sql_of(fns["RecentSql"]))
    n_declared = int(re.search(r"RecentColumnCount = (\d+)", f).group(1))
    if n_recent != n_declared:
        problems.append(f"{product}: RecentSql returns {n_recent}, "
                        f"RecentColumnCount says {n_declared}")
    checked += 2

    conn.close()
    return checked


def check_school(product, rel, roll_sheet, problems):
    conn, book, err = open_product(product, rel)
    if err:
        problems.append(err)
        return 0

    src = open(os.path.join(ROOT, product, "modules", "mod_Config.bas")).read()
    fns, f = bodies(src), flat(src)
    checked = 0

    n_sql = width_of(conn, sql_of(fns["RollSelectSql"]))
    n_dec = int(re.search(r"RollColumnCount = (\d+)", f).group(1))
    n_hdr = headers_at(book[roll_sheet], SCHOOL_ROLL_HEAD)
    if not (n_sql == n_dec == n_hdr):
        problems.append(
            f"{product}/{roll_sheet}: SELECT returns {n_sql}, RollColumnCount "
            f"says {n_dec}, the sheet has {n_hdr} headers")
    checked += 1

    # mod_App's RefreshFees writes five columns and computes the sixth.
    n_fees = width_of(conn, sql_of(fns["FeeRowsSql"]))
    if n_fees != 5:
        problems.append(f"{product}: FeeRowsSql returns {n_fees} columns; "
                        f"mod_App reads five and computes the balance")
    # And five scalars plus a count off the dashboard.
    n_dash = width_of(conn, sql_of(fns["DashboardSql"]))
    if n_dash != 5:
        problems.append(f"{product}: DashboardSql returns {n_dash} scalars, "
                        f"mod_App reads 5")
    checked += 2

    conn.close()
    return checked


def main():
    problems = []
    total = 0
    for product, rel in MANAGERS.items():
        n = check_manager(product, rel, problems)
        total += n
        print(f"checked {product}: {n} grid shapes")
    for product, (rel, roll) in SCHOOLS.items():
        n = check_school(product, rel, roll, problems)
        total += n
        print(f"checked {product}: {n} grid shapes")

    if problems:
        print()
        for p in problems:
            print("  ✗", p)
        print(f"\n{len(problems)} problem(s)")
        return 1
    print(f"\nall {total} grids agree about their width")
    return 0


if __name__ == "__main__":
    sys.exit(main())
