"""
Builds the Excel companion workbooks for the four manager products
(property_manager, membership_manager, restaurant_manager, social_manager).

One generator, because all four are the same shape: a dashboard, some grids
over the product's own tables, and — for property only — a money desk.

WHY THESE ARE GRIDS AND NOT TILLS

The ask was "an alternative data entry, and a backup in case anything
happens", not a second point of sale. So each sheet is a table you can load,
edit, paste a hundred rows into, and save. Column 1 is the row id and is
never typed into: a row with an id is an UPDATE, a row without one is an
INSERT. That is the whole bulk-entry feature.

Only property_manager writes money. Rent is where somebody genuinely sits
with a list marking off who paid, and the app's rule for it is a plain
two-leg journal entry with nothing computed. A gym renewal moves an expiry
date by `sellPlan`'s own stacking rule and a restaurant ticket is settled at
a live till in the next room behind `payOrder`'s overpayment and
part-settlement guards — reproducing either would put the same rule in two
places. Those stay in the app, as report cards do in the school companions.

The sheet layout constants here are mirrored by mod_App.bas, which is
byte-identical across the four. Change this file, not the .bas, and re-run.

    python3 excel_pos/tools/build_manager_workbooks.py
"""
import openpyxl
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side

FONT = "Calibri"
INK, ACCENT, GOOD = "1A1A2E", "3B82F6", "10B981"
WARN, BAD = "F59E0B", "DC2626"
MUTED, RULE = "6B7280", "D6D8DE"
INPUT_BG, CALC_BG = "FFF8DC", "F1F5F9"
thin = Side(style="thin", color=RULE)
box = Border(left=thin, right=thin, top=thin, bottom=thin)
MONEY, COUNT = "#,##0", "0"

# Rows the VBA writes into. mod_App.bas repeats these; they must agree.
SEL_ROW = 3        # selector cells
BTN_ROW = 5        # button strip
HEAD_ROW = 7       # grid header on a grid sheet; body starts at HEAD_ROW
BODY_ROW = 8
BODY_ROWS = 260
DESK_HEAD = 14     # the desk sheet's own grid header


def band(ws, rng, text, size=16, height=30, colour=INK):
    ws.merge_cells(rng)
    c = ws[rng.split(":")[0]]
    c.value, c.fill = text, PatternFill("solid", fgColor=colour)
    c.font = Font(name=FONT, size=size, bold=True, color="FFFFFF")
    c.alignment = Alignment(horizontal="center", vertical="center")
    ws.row_dimensions[c.row].height = height


def section(ws, cell, text, span=None):
    if span:
        ws.merge_cells(span)
    c = ws[cell]
    c.value, c.fill = text, PatternFill("solid", fgColor=ACCENT)
    c.font = Font(name=FONT, size=11, bold=True, color="FFFFFF")
    c.alignment = Alignment(horizontal="left", vertical="center", indent=1)
    ws.row_dimensions[c.row].height = 20


def label(ws, cell, text, bold=False, size=10.5, color="000000", italic=False):
    c = ws[cell]
    c.value = text
    c.font = Font(name=FONT, size=size, bold=bold, color=color, italic=italic)
    return c


def field(ws, cell, kind="input", fmt=None):
    c = ws[cell]
    c.font = Font(name=FONT, size=10.5)
    c.border = box
    if kind == "input":
        c.fill = PatternFill("solid", fgColor=INPUT_BG)
    elif kind == "calc":
        c.fill = PatternFill("solid", fgColor=CALC_BG)
    if fmt:
        c.number_format = fmt
    return c


def grid(ws, row, headers, rows=BODY_ROWS, editable=None, widths=None,
         money_cols=()):
    """Header band plus a bordered body. `editable` marks typeable columns."""
    for i, h in enumerate(headers):
        c = ws.cell(row=row, column=1 + i)
        c.value, c.fill = h, PatternFill("solid", fgColor=INK)
        c.font = Font(name=FONT, size=10, bold=True, color="FFFFFF")
        c.border = box
        c.alignment = Alignment(horizontal="center", vertical="center",
                                wrap_text=True)
    ws.row_dimensions[row].height = 26
    for r in range(row + 1, row + 1 + rows):
        for i in range(len(headers)):
            c = ws.cell(row=r, column=1 + i)
            c.border = box
            c.font = Font(name=FONT, size=10)
            if editable and i < len(editable) and editable[i]:
                c.fill = PatternFill("solid", fgColor=INPUT_BG)
            if (1 + i) in money_cols:
                c.number_format = MONEY
    if widths:
        for i, w in enumerate(widths):
            ws.column_dimensions[openpyxl.utils.get_column_letter(1 + i)].width = w


def selector(ws, col, name, note=""):
    """One labelled dropdown-ish cell on the selector row."""
    label(ws, f"{col}{SEL_ROW - 1}", name, bold=True, size=9, color=MUTED)
    c = field(ws, f"{col}{SEL_ROW}")
    if note:
        label(ws, f"{col}{SEL_ROW + 1}", note, size=8, color=MUTED, italic=True)
    return c


def text_column(ws, first_row, col, rows=BODY_ROWS):
    """Formats a column as Text.

    Left as General, Excel silently rewrites anything that looks like a date
    into its own Date type the moment it is typed — using the *workbook's*
    locale, not the one the value came from — and IsoDate() on the VBA side
    would then be reading a value Excel already got wrong rather than what was
    typed.
    """
    for r in range(first_row, first_row + rows):
        ws.cell(row=r, column=col).number_format = "@"


# ---------------------------------------------------------------- products
#
# `grids` is a list of (sheet, headers, editable-flags, widths, money-columns).
# The order must match mod_Config's GridSheet(1..4), and the column count must
# match GridColumns(i) — mod_App writes straight into those columns.

PRODUCTS = {
    "property_manager": {
        "title": "Property Management",
        "folder": "PropertyManager",
        "db": "property.db",
        "blurb": "Rent, units, tenants and the maintenance list.",
        "why": [
            "  A landlord with thirty units wants a list, not a dialog per",
            "  tenant. Loading the rent book, marking off who has paid and",
            "  pasting in a block of new units is what this is for.",
        ],
        "stats": ["Properties", "Units", "Active leases", "Owed"],
        "stats2": ["Open tickets", "Rent received"],
        "recent": ["Receipt", "When", "Tenant", "Amount", "Method", "Taken by"],
        "recent_money": (4,),
        "desk": {
            "sheet": "Rent",
            "selector": "Property",
            "ref": "Lease no",
            "headers": ["Lease no", "Property", "Unit", "Tenant", "Charged",
                        "Paid", "Balance"],
            "widths": [10, 22, 12, 24, 14, 14, 14, 4, 26, 4, 16],
            "money": (5, 6, 7),
            "note": ("Charged and Paid are lifetime figures. rent_payments "
                     "carries no period, so a payment cannot be attributed to "
                     "a month — filtering charges by month against unfiltered "
                     "payments would look authoritative and be wrong."),
        },
        "grids": [
            ("Units", ["ID", "Property", "Unit", "Rent"],
             [False, True, True, True], [7, 24, 14, 14], (4,), None),
            ("Tenants", ["ID", "Name", "Phone"],
             [False, True, True], [7, 28, 18], (), None),
            ("Leases", ["ID", "Property", "Unit", "Tenant", "Rent",
                        "Started on", "Ended on", "Active"],
             [False, True, True, True, True, True, True, True],
             [7, 22, 12, 24, 14, 14, 14, 9], (5,), (6, 7)),
            ("Maintenance", ["ID", "Property", "Unit", "Summary", "Priority",
                             "Status", "Cost", "Raised", "Closed"],
             [False, True, True, True, True, True, True, False, True],
             [7, 20, 11, 34, 11, 13, 12, 18, 18], (7,), None),
        ],
    },
    "membership_manager": {
        "title": "Membership Management",
        "folder": "MembershipManager",
        "db": "membership.db",
        "blurb": "The member roll, the plans, and who runs out next.",
        "why": [
            "  Importing a register somebody already keeps in a spreadsheet,",
            "  and repricing the plans, are the two things worth leaving the",
            "  app for. Selling a plan is not: sellPlan stacks the new",
            "  subscription onto any unexpired one so an early renewal is not",
            "  sold time it cannot use, and that rule decides when a",
            "  membership ends. It stays in one place.",
        ],
        "stats": ["Members", "Plans", "Current", "Taken (all time)"],
        "stats2": ["Expiring in 7 days", "Check-ins today"],
        "recent": ["Receipt", "When", "Member", "Amount", "Method", "Taken by"],
        "recent_money": (4,),
        "desk": None,
        "grids": [
            ("Members", ["ID", "Member no", "Name", "Phone", "Joined", "Active"],
             [False, True, True, True, True, True],
             [7, 16, 28, 18, 14, 9], (), (5,)),
            ("Plans", ["ID", "Name", "Price", "Days", "Active"],
             [False, True, True, True, True], [7, 26, 14, 10, 9], (3,), None),
            ("Subscriptions", ["ID", "Member no", "Name", "Plan", "Starts",
                               "Ends", "Price"],
             None, [7, 16, 26, 20, 13, 13, 14], (7,), None),
            ("Payments", ["ID", "Receipt", "When", "Member", "Amount",
                          "Method", "Taken by"],
             None, [7, 18, 18, 26, 14, 12, 14], (5,), None),
        ],
    },
    "restaurant_manager": {
        "title": "Restaurant Management",
        "folder": "RestaurantManager",
        "db": "restaurant.db",
        "blurb": "The menu in a grid, the tables, and the tickets to read.",
        "why": [
            "  Repricing forty dishes before a Monday, or turning a section",
            "  off because the supplier did not come, is painful item by item",
            "  and trivial in a grid. Settling a ticket is not here: that",
            "  happens at a live till in the next room, and two places that",
            "  can take the same table's money is how a table gets charged",
            "  twice.",
        ],
        "stats": ["On the menu", "Tables", "Open tickets", "Taken today"],
        "stats2": ["Tickets today", "Items still cooking"],
        "recent": ["Ticket", "When", "Table", "Amount", "Method", "Server"],
        "recent_money": (4,),
        "desk": None,
        "grids": [
            ("Menu", ["ID", "Dish", "Category", "Price", "Available"],
             [False, True, True, True, True], [7, 32, 18, 14, 11], (4,), None),
            ("Tables", ["ID", "Label", "Seats"],
             [False, True, True], [7, 16, 10], (), None),
            ("Tickets", ["ID", "Ticket", "Table", "Kind", "Status", "Opened",
                         "Server", "Total", "Paid"],
             None, [7, 16, 12, 12, 11, 18, 14, 14, 14], (8, 9), None),
            ("Lines", ["ID", "Ticket", "Item", "Unit price", "Qty", "Line",
                       "State", "Note"],
             None, [7, 16, 30, 13, 8, 14, 12, 28], (4, 6), None),
        ],
    },
    "social_manager": {
        "title": "Social Manager",
        "folder": "SocialManager",
        "db": "social.db",
        "blurb": "The schedule, one row per target, and the posts behind it.",
        "why": [
            "  Writing twenty captions and setting twenty times is a grid's",
            "  job. The schedule is one row per TARGET, not per post: the same",
            "  words go to Instagram at nine and to Facebook at noon, and one",
            "  can fail while the others do not. A row per post could not say",
            "  that.",
        ],
        "stats": ["Posts", "Channels", "Scheduled", "Failed"],
        "stats2": ["Sent", "Channels needing reconnect"],
        "recent": ["Post", "Platform", "Handle", "Due", "Status", "Tries"],
        "recent_money": (),
        "desk": None,
        "grids": [
            ("Schedule", ["ID", "Post", "Channel", "Caption", "Due", "Status",
                          "Last error"],
             [False, False, False, True, True, True, False],
             [7, 30, 22, 44, 18, 13, 34], (), (5,)),
            ("Posts", ["ID", "Title", "Body", "Status", "Created", "By"],
             [False, True, True, True, False, False],
             [7, 28, 52, 12, 18, 14], (), None),
            ("Channels", ["ID", "Platform", "Handle", "Display name",
                          "Token", "Expires", "Active"],
             None, [7, 14, 22, 26, 12, 18, 9], (), None),
            ("Media", ["ID", "Filename", "Path", "Video", "Bytes", "W", "H",
                       "Added"],
             None, [7, 26, 46, 9, 12, 8, 8, 18], (), None),
        ],
    },
}


def readme_lines(key, spec):
    money = spec["desk"] is not None
    lines = [
        "",
        f"Reads and writes the SAME {spec['db']} the {spec['title']} desktop",
        "app uses. Not an export, not a copy: the same file.",
        "",
        "WHAT IT IS FOR",
    ]
    lines += spec["why"]
    lines += [
        "",
        "HOW A SHEET WORKS",
        "  Press Reload to fill it. Edit any yellow cell. To add something,",
        "  type it onto the first empty row and LEAVE THE ID BLANK — a row",
        "  with an ID is an edit, a row without one is new. Press Save.",
        "",
        "  A half-typed row is skipped rather than written. A sheet with no",
        "  yellow cells is read-only: it is what the app recorded, and a",
        "  second place that could rewrite it would be a second version of",
        "  the truth.",
        "",
    ]
    if money:
        d = spec["desk"]
        lines += [
            f"THE {d['sheet'].upper()} DESK",
            f"  Type the {d['ref'].lower()}, the amount and the method, then",
            "  press Take payment. It writes the same three things the app",
            "  writes, in the same order: the payment row, the balanced",
            "  journal entry, and the audit line — and the entry is proved to",
            "  balance BEFORE anything is inserted, so an unbalanced set of",
            "  books cannot happen here.",
            "",
        ]
    else:
        lines += [
            "NO MONEY IS TAKEN HERE",
            "  Deliberately. That would mean the same rule living in two",
            "  places, and the day they drift is the day somebody is charged",
            "  twice or turned away holding a receipt. Payments stay in the",
            "  app.",
            "",
        ]
    if key == "social_manager":
        lines += [
            "CHANNELS IS READ-ONLY, AND MUST STAY THAT WAY",
            "  It holds the account linkage for each connected platform. The",
            "  token, the worker reference and the external id are not shown",
            "  at all — not because they would not fit, but because a",
            "  credential that is never put on a sheet cannot be copied off",
            "  one.",
            "",
        ]
    lines += [
        "SETUP — one time",
        "  1. Right-click this file > Properties > tick 'Unblock' > OK.",
        "  2. File > Options > Customize Ribbon > tick 'Developer'.",
        "  3. Alt+F11 > File > Import File… and select every .bas in modules/.",
        "  4. Double-click ThisWorkbook in the Project pane and paste:",
        "         Private Sub Workbook_Open()",
        "             mod_App.WorkbookOpen",
        "         End Sub",
        "  5. Double-click mod_Setup, click inside CreateAllButtons, press F5.",
        "  6. File > Save As > 'Excel Macro-Enabled Workbook (*.xlsm)'.",
        "  7. Reopen and click 'Enable Content'.",
        "",
        "SIGN IN",
        "  The same username and password as the app. Run the app once first",
        "  so the database and the company profile exist.",
        "",
        "HOW IT CONNECTS",
        "  winsqlite3.dll — the SQLite engine already inside Windows 10/11.",
        "  Nothing to install. The database lives at",
        f"     %PUBLIC%\\Theye\\{spec['folder']}\\data\\{spec['db']}",
        "  which is a fixed, visible path by design. If it is somewhere else,",
        "  type the full path on the Settings sheet.",
        "",
        "UNTESTED",
        "  There is no Excel in the environment this was written in, so none",
        "  of the VBA has executed. Expect a debugging round on first run —",
        "  report the macro name and the exact error text.",
    ]
    return lines


def build(key, spec):
    wb = openpyxl.Workbook()

    # ---------------------------------------------------------------- ReadMe
    ws = wb.active
    ws.title = "ReadMe"
    ws.sheet_view.showGridLines = False
    band(ws, "A1:H1", f"THEYE — {spec['title']} (Excel companion)")
    for i, line in enumerate(readme_lines(key, spec), start=3):
        bold = line.strip().isupper() and line.strip() != ""
        label(ws, f"A{i}", line, bold=bold,
              color="000000" if bold else "1F2937")
    ws.column_dimensions["A"].width = 92

    # ---------------------------------------------------------------- Login
    ws = wb.create_sheet("Login")
    ws.sheet_view.showGridLines = False
    band(ws, "B2:F2", "Sign in", size=18, height=34)
    label(ws, "B4", "Username", bold=True)
    field(ws, "C4"); ws.merge_cells("C4:E4")
    label(ws, "B5", "Password", bold=True)
    field(ws, "C5"); ws.merge_cells("C5:E5")
    ws["B9"].font = Font(name=FONT, size=10.5, bold=True, color=BAD)
    ws.merge_cells("B9:F9")
    label(ws, "B11", "Same credentials as the desktop app.", size=9,
          color=MUTED, italic=True)
    for col, w in zip("ABCDEF", [3, 14, 16, 12, 12, 14]):
        ws.column_dimensions[col].width = w

    # ------------------------------------------------------------- Dashboard
    ws = wb.create_sheet("Dashboard")
    ws.sheet_view.showGridLines = False
    band(ws, "A1:H1", "{Company Name}", size=18, height=36)
    label(ws, "A2", "", size=10, color=MUTED, italic=True)
    ws.merge_cells("A2:H2")
    label(ws, "A4", "Signed in as", bold=True, size=10)
    label(ws, "B4", "", size=10)
    section(ws, "A6", spec["blurb"], span="A6:H6")
    for i, lab in enumerate(spec["stats"]):
        label(ws, f"A{7 + i}", lab, size=10)
        c = field(ws, f"B{7 + i}", kind="calc", fmt=MONEY)
        c.font = Font(name=FONT, size=11, bold=True, color=GOOD)
    for i, lab in enumerate(spec["stats2"]):
        label(ws, f"D{7 + i}", lab, bold=True, size=10)
        field(ws, f"E{7 + i}", kind="calc", fmt=COUNT)
    section(ws, "A13", "Latest", span="A13:H13")
    grid(ws, 14, spec["recent"], rows=14,
         widths=[18, 18, 26, 14, 12, 14, 12, 12],
         money_cols=spec["recent_money"])

    # ------------------------------------------------------------- the desk
    if spec["desk"]:
        d = spec["desk"]
        ws = wb.create_sheet(d["sheet"])
        ws.sheet_view.showGridLines = False
        band(ws, "A1:J1", d["sheet"], size=16, height=28)
        selector(ws, "B", d["selector"], note="blank = all")
        section(ws, "H6", "Record a payment", span="H6:J6")
        for i, (lab, fmt) in enumerate([(d["ref"], None),
                                        ("Amount", MONEY),
                                        ("Method (cash/mobile/bank)", None)]):
            label(ws, f"H{7 + i}", lab, size=10, bold=True)
            field(ws, f"J{7 + i}", fmt=fmt)
        label(ws, "H11", "", size=10)
        ws.merge_cells("H11:J12")
        ws["H11"].alignment = Alignment(wrap_text=True, vertical="top")
        label(ws, "A3", d["note"], size=9, color=MUTED, italic=True)
        ws.merge_cells("D3:G4")
        ws["D3"].alignment = Alignment(wrap_text=True, vertical="top")
        ws["D3"].value = d["note"]
        ws["A3"].value = None
        grid(ws, DESK_HEAD, d["headers"], rows=BODY_ROWS,
             widths=d["widths"], money_cols=d["money"])
        ws.freeze_panes = ws.cell(row=DESK_HEAD + 1, column=1)

    # ------------------------------------------------------------ the grids
    for sheet, heads, editable, widths, money, text_cols in spec["grids"]:
        ws = wb.create_sheet(sheet)
        ws.sheet_view.showGridLines = False
        last = openpyxl.utils.get_column_letter(len(heads))
        band(ws, f"A1:{last}1", sheet, size=16, height=28)
        if editable is None:
            note = ("Read-only. This is what the app recorded; editing it "
                    "here would be a second version of the truth.")
        else:
            note = ("Edit a yellow cell and press Save. To add something, "
                    "type it onto the first empty row and leave the ID blank.")
        label(ws, "A3", note, size=9, color=MUTED, italic=True)
        ws.merge_cells(f"A3:{last}4")
        ws["A3"].alignment = Alignment(wrap_text=True, vertical="top")
        grid(ws, HEAD_ROW - 1, heads, rows=BODY_ROWS, editable=editable,
             widths=widths, money_cols=money)
        for col in (text_cols or ()):
            text_column(ws, HEAD_ROW, col)
        ws.freeze_panes = ws.cell(row=HEAD_ROW, column=1)

    # -------------------------------------------------------------- Settings
    ws = wb.create_sheet("Settings")
    ws.sheet_view.showGridLines = False
    band(ws, "A1:F1", "Settings", size=16, height=28)
    label(ws, "A3", "Database file", bold=True)
    label(ws, "A4", "Override path", size=9, color=MUTED)
    field(ws, "B4"); ws.merge_cells("B4:F4")
    label(ws, "A5", "Resolved to", size=9, color=MUTED)
    field(ws, "B5", kind="calc"); ws.merge_cells("B5:F5")
    label(ws, "A7", "Company profile", bold=True)
    label(ws, "A8", "Resolved to", size=9, color=MUTED)
    field(ws, "B8", kind="calc"); ws.merge_cells("B8:F8")
    label(ws, "A10",
          f"Left blank, the path is built from %PUBLIC%\\Theye\\"
          f"{spec['folder']}\\data\\{spec['db']} — where the app puts it. "
          f"Fill the override in only if you moved it.",
          size=9, color=MUTED, italic=True)
    ws.merge_cells("A10:F11")
    ws["A10"].alignment = Alignment(wrap_text=True, vertical="top")
    label(ws, "A15", "Support: support@7void.uk", size=9, color=MUTED)
    for col, w in zip("ABCDEF", [18, 22, 18, 18, 18, 18]):
        ws.column_dimensions[col].width = w

    name = "".join(w.capitalize() for w in key.split("_"))
    out = f"excel_pos/{key}/{name}_Template.xlsx"
    wb.save(out)
    print("wrote", out)


for key, spec in PRODUCTS.items():
    build(key, spec)
