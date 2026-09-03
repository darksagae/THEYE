"""
Static checks over the Excel companions' VBA and workbooks.

There is no Excel in the environment this was written in, so none of the VBA
has executed. These are the checks that *can* be made without it, and they
catch the errors that are otherwise found only by a user clicking a button:

  1. Every button's macro resolves to a real Public Sub in the named module.
  2. Every sheet a module names exists in that product's workbook.
  3. Every SQL statement's ? count matches the parameter array it is given.
  4. Every cross-module call resolves to a Public in the module it names.

Run over everything:  python3 excel_pos/tools/check_modules.py
"""
import glob
import os
import re
import sys
import zipfile

ROOT = os.path.join(os.path.dirname(__file__), "..")


def modules_of(product):
    out = {}
    for path in sorted(glob.glob(os.path.join(ROOT, product, "modules", "*.bas"))):
        out[os.path.splitext(os.path.basename(path))[0]] = open(path).read()
    return out


def publics(src):
    """Public Sub/Function/Const names, plus module-level Public variables."""
    names = set()
    for m in re.finditer(
        r"^\s*Public\s+(?:Sub|Function)\s+([A-Za-z_]\w*)", src, re.M):
        names.add(m.group(1))
    for m in re.finditer(r"^\s*Public\s+Const\s+([A-Za-z_]\w*)", src, re.M):
        names.add(m.group(1))
    # `Public Const A As String = "x"` already covered; bare Public vars too.
    for m in re.finditer(r"^\s*Public\s+([A-Za-z_]\w*)\s+As\s", src, re.M):
        names.add(m.group(1))
    return names


def sheet_names(product):
    book = glob.glob(os.path.join(ROOT, product, "*.xlsx"))
    if not book:
        return None
    with zipfile.ZipFile(book[0]) as z:
        wb = z.read("xl/workbook.xml").decode("utf-8")
    return set(re.findall(r'<sheet name="([^"]+)"', wb))


def join_continuations(src):
    """VBA line continuations, so one statement is one line to scan."""
    return re.sub(r"\s+_\r?\n\s*", " ", src)


def check_macros(product, mods, problems):
    setup = mods.get("mod_Setup", "")
    flat = join_continuations(setup)
    for arrays in re.finditer(
            r"AddRow\s+\"([^\"]+)\",\s*\"[^\"]+\",\s*(.+?)\)\s*$",
            flat, re.M):
        sheet, rest = arrays.group(1), arrays.group(2)
        macros = re.findall(r"\"(mod_\w+\.\w+)\"", rest)
        for macro in macros:
            mod, sub = macro.split(".")
            if mod not in mods:
                problems.append(f"{product}: button calls {macro}, no {mod}.bas")
            elif sub not in publics(mods[mod]):
                problems.append(
                    f"{product}: button calls {macro}, which is not Public there")


def check_sheets(product, mods, problems):
    sheets = sheet_names(product)
    if sheets is None:
        problems.append(f"{product}: no .xlsx workbook found")
        return
    named = set()
    for name, src in mods.items():
        flat = join_continuations(src)
        for m in re.finditer(r'Worksheets\(\s*"([^"]+)"\s*\)', flat):
            named.add(m.group(1))
        for m in re.finditer(r'AddRow\s+"([^"]+)"', flat):
            named.add(m.group(1))
        # Sheet-name constants, e.g. SH_DASH As String = "Dashboard"
        for m in re.finditer(
                r'Const\s+SH_\w+\s+As\s+String\s*=\s*"([^"]+)"', flat):
            named.add(m.group(1))
        # RollSheet()/ExtraSheets() return literals
        for m in re.finditer(r'(?:RollSheet|ExtraSheets)\s*=\s*(.+)', flat):
            named.update(re.findall(r'"([^"]+)"', m.group(1)))
    for sheet in sorted(named):
        if sheet not in sheets:
            problems.append(
                f"{product}: code names sheet \"{sheet}\", workbook has "
                f"{sorted(sheets)}")


def check_sql(product, mods, problems):
    """? count vs Array(...) length, for every SQL_Query / SQL_Exec call."""
    for name, src in mods.items():
        flat = join_continuations(src)
        for call in re.finditer(
                r"(SQL_Query|SQL_Exec)\s*\((.*?)\)\s*(?:Then|$|\r?\n)",
                flat, re.M | re.S):
            body = call.group(2)
            arr = re.search(r"Array\((.*)\)\s*$", body)
            if not arr:
                continue
            sql_part = body[: arr.start()]
            literals = re.findall(r'"([^"]*)"', sql_part)
            if not literals:
                # The SQL came in as a variable — LookupId and friends. The
                # pairing is checked at the call site instead.
                continue
            marks = sum(chunk.count("?") for chunk in literals)
            args = split_args(arr.group(1))
            if marks != len(args):
                problems.append(
                    f"{product}/{name}: {marks} placeholders but "
                    f"{len(args)} parameters — {shorten(body)}")


def check_lookups(product, mods, problems):
    """Every SQL literal handed to LookupId must carry exactly one ?."""
    for name, src in mods.items():
        flat = join_continuations(src)
        for m in re.finditer(r"LookupId\(\s*(\"[^\"]*\")", flat):
            n = m.group(1).count("?")
            if n != 1:
                problems.append(
                    f"{product}/{name}: LookupId given SQL with {n} "
                    f"placeholders, it binds exactly one — {shorten(m.group(1))}")


def check_sql_param_pairs(product, mods, problems):
    """`XSql()` returns SQL; `XParams()` returns its bindings. They must agree.

    This is the pairing that cannot be seen at the call site, because the two
    halves live in different functions in mod_Config — and getting it wrong
    binds the right values to the wrong columns rather than failing loudly.
    """
    for name, src in mods.items():
        flat = join_continuations(src)
        bodies = dict(re.findall(
            r"Public Function (\w+)\(.*?\).*?\n(.*?)End Function",
            flat, re.S))
        for fn, body in bodies.items():
            if not fn.endswith("Sql"):
                continue
            partner = fn[:-3] + "Params"
            if partner not in bodies:
                continue
            marks = sum(chunk.count("?")
                        for chunk in re.findall(r'"([^"]*)"', body))
            arr = re.search(r"Array\((.*)\)", bodies[partner], re.S)
            if not arr:
                continue
            args = len(split_args(arr.group(1)))
            if marks != args:
                problems.append(
                    f"{product}/{name}: {fn} has {marks} placeholders but "
                    f"{partner} supplies {args}")


def split_args(s):
    """Top-level commas only: Array(a, f(b, c), d) is three arguments."""
    out, depth, cur, in_str = [], 0, "", False
    for ch in s:
        if ch == '"':
            in_str = not in_str
        if not in_str:
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            elif ch == "," and depth == 0:
                out.append(cur.strip())
                cur = ""
                continue
        cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out


def check_calls(product, mods, problems):
    for name, src in mods.items():
        flat = join_continuations(src)
        for m in re.finditer(r"\b(mod_\w+)\.(\w+)", flat):
            mod, member = m.group(1), m.group(2)
            if mod == name:
                continue
            if mod not in mods:
                problems.append(f"{product}/{name}: calls {mod}.{member}, "
                                f"no {mod}.bas")
                continue
            if member not in publics(mods[mod]):
                problems.append(
                    f"{product}/{name}: {mod}.{member} is not Public in "
                    f"{mod}.bas")


def shorten(s):
    s = " ".join(s.split())
    return s[:96] + ("…" if len(s) > 96 else "")


def main():
    products = sys.argv[1:] or [
        os.path.basename(os.path.dirname(p))
        for p in sorted(glob.glob(os.path.join(ROOT, "*", "modules")))
    ]
    problems = []
    for product in products:
        mods = modules_of(product)
        if not mods:
            problems.append(f"{product}: no modules")
            continue
        check_macros(product, mods, problems)
        check_sheets(product, mods, problems)
        check_sql(product, mods, problems)
        check_lookups(product, mods, problems)
        check_sql_param_pairs(product, mods, problems)
        check_calls(product, mods, problems)
        print(f"checked {product}: {len(mods)} modules")

    if problems:
        print()
        for p in problems:
            print("  ✗", p)
        print(f"\n{len(problems)} problem(s)")
        return 1
    print("\nno problems found")
    return 0


if __name__ == "__main__":
    sys.exit(main())
