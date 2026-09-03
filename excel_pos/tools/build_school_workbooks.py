"""
Builds the Excel pilot workbooks for the three school products
(school_manager, secondary_manager, campus_manager).

One generator, because all three share a spine — staff / students / fees /
journal_* — and differ in exactly one place that matters: **how a mark is
shaped**. That difference is the whole reason these are three products, and
it is why the Marks sheet is specified per product below rather than shared:

  school_manager     one mark per pupil per subject per term
  secondary_manager  a mark per student per subject per PAPER per COMPONENT
  campus_manager     a mark per enrolment per COMPONENT, totalled by weight

The sheet layout constants here are mirrored by mod_Config.bas in each
product's modules/ folder. Change this file, not the .bas, and re-run.

    python3 excel_pos/tools/build_school_workbooks.py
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
MONEY, MARK = "#,##0", "0.##"

# Rows the VBA writes into. mod_Config.bas repeats these; they must agree.
SEL_ROW = 3        # selector cells
BTN_ROW = 5        # button strip
HEAD_ROW = 7       # grid header
BODY_ROW = 8       # first data row
BODY_ROWS = 260    # a class of 45 or a course of 250, with room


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


def grid(ws, row, headers, rows=BODY_ROWS, editable=None, widths=None):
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


# ---------------------------------------------------------------- products

PRODUCTS = {
    "school_manager": {
        "title": "School Management",
        "folder": "SchoolManager",
        "db": "school.db",
        "who": "pupil",
        "whos": "Pupils",
        "id_label": "Admission no",
        "marks_note": (
            "Pick a class and a term, press Load, type the marks, press Save. "
            "One mark per pupil per subject."),
        "marks_selectors": [("B", "Class"), ("D", "Term")],
        "extra_sheets": [],
    },
    "secondary_manager": {
        "title": "Secondary Management",
        "folder": "SecondaryManager",
        "db": "secondary.db",
        "who": "student",
        "whos": "Students",
        "id_label": "Admission no",
        "marks_note": (
            "Pick a class, term and assessment component, press Load. Columns "
            "are subjects — a subject examined in more than one paper gets a "
            "column per paper."),
        "marks_selectors": [("B", "Class"), ("D", "Term"), ("F", "Component")],
        "extra_sheets": ["Results"],
    },
    "campus_manager": {
        "title": "Campus Management",
        "folder": "CampusManager",
        "db": "campus.db",
        "who": "student",
        "whos": "Students",
        "id_label": "Registration no",
        "marks_note": (
            "Pick a semester and a course, press Load. Columns are the "
            "assessment components. The Total is computed by weight — it is "
            "not typed, and a blank component is missing, not zero."),
        "marks_selectors": [("B", "Semester"), ("D", "Course")],
        "extra_sheets": ["Progression"],
    },
}


def readme_lines(spec):
    return [
        "",
        f"Reads and writes the SAME {spec['db']} the {spec['title']} desktop",
        "app uses. Not an export, not a copy: the same file.",
        "",
        "WHY THIS EXISTS",
        "  A teacher with a class of 45 and eight subjects wants a grid, not a",
        "  dialog per pupil. Bulk mark entry is the one thing Excel is",
        "  genuinely better at than the app, so that is what this is for.",
        "",
        "WHAT IT DOES",
        "  Marks   : load a whole class into a grid, type, save. The app's own",
        "            rules still apply on the way in.",
        "  Fees    : balances per " + spec["who"] + ", and record a payment —",
        "            writing the same balanced journal entry the app writes,",
        "            refused outright if it would not balance.",
        f"  {spec['whos']:<8}: read, edit, and add new rows in bulk.",
        "  Read    : dashboard, and the reporting sheets.",
        "",
        "WHAT IT DELIBERATELY DOES NOT DO",
        "  Result slips, transcripts, timetables and report cards stay in the",
        "  app. They are documents with layout rules, and the logic that builds",
        "  them should live in one place.",
        "",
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
        "  The same username and password as the app. Run the app once first so",
        "  the database and the company profile exist.",
        "",
        "HOW IT CONNECTS",
        "  winsqlite3.dll — the SQLite engine already inside Windows 10/11.",
        "  Nothing to install. The database lives at",
        f"     %PUBLIC%\\Theye\\{spec['folder']}\\data\\{spec['db']}",
        "  which is a fixed, visible path by design. If it is somewhere else,",
        "  type the full path on the Settings sheet.",
    ]


for key, spec in PRODUCTS.items():
    wb = openpyxl.Workbook()

    # ---------------------------------------------------------------- ReadMe
    ws = wb.active
    ws.title = "ReadMe"
    ws.sheet_view.showGridLines = False
    band(ws, "A1:H1", f"THEYE — {spec['title']} (Excel companion)")
    for i, line in enumerate(readme_lines(spec), start=3):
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
    section(ws, "A6", "This term", span="A6:H6")
    for i, lab in enumerate([spec["whos"], "Fees charged", "Fees paid",
                             "Outstanding"]):
        label(ws, f"A{7 + i}", lab, size=10)
        c = field(ws, f"B{7 + i}", kind="calc", fmt=MONEY)
        c.font = Font(name=FONT, size=11, bold=True, color=GOOD)
    label(ws, "D7", "Marks recorded", bold=True, size=10)
    field(ws, "E7", kind="calc", fmt="0")
    label(ws, "D8", "Owing something", bold=True, size=10)
    field(ws, "E8", kind="calc", fmt="0")
    section(ws, "A13", "Recent receipts", span="A13:H13")
    grid(ws, 14, ["Receipt", "When", spec["whos"][:-1], "Amount", "Method",
                  "Taken by"], rows=14,
         widths=[18, 18, 26, 14, 12, 14, 12, 12])
    for r in range(15, 29):
        ws.cell(row=r, column=4).number_format = MONEY

    # ----------------------------------------------------------------- Marks
    ws = wb.create_sheet("Marks")
    ws.sheet_view.showGridLines = False
    band(ws, "A1:N1", "Marks", size=16, height=28)
    for col, name in spec["marks_selectors"]:
        selector(ws, col, name)
    label(ws, "H3", spec["marks_note"], size=9, color=MUTED, italic=True)
    ws.merge_cells("H3:N4")
    ws["H3"].alignment = Alignment(wrap_text=True, vertical="top")
    # Header and body are written by the VBA: the columns depend on what the
    # class is actually taking, which is a database question.
    grid(ws, HEAD_ROW, ["", "", ""] + [""] * 11, rows=BODY_ROWS,
         editable=[False, False, False] + [True] * 11,
         widths=[8, 26, 14] + [11] * 11)
    ws.freeze_panes = ws.cell(row=BODY_ROW, column=4)

    # ------------------------------------------------------------------ Fees
    ws = wb.create_sheet("Fees")
    ws.sheet_view.showGridLines = False
    band(ws, "A1:J1", "Fees", size=16, height=28)
    selector(ws, "B", "Term")
    selector(ws, "D", "Class" if key != "campus_manager" else "Semester")
    section(ws, "H6", "Record a payment", span="H6:J6")
    for i, (lab, fmt) in enumerate([(spec["id_label"], None),
                                    ("Amount", MONEY),
                                    ("Method (cash/mobile/bank)", None)]):
        label(ws, f"H{7 + i}", lab, size=10, bold=True)
        field(ws, f"J{7 + i}", fmt=fmt)
    label(ws, "H11", "", size=10)
    ws.merge_cells("H11:J12")
    ws["H11"].alignment = Alignment(wrap_text=True, vertical="top")
    grid(ws, HEAD_ROW + 7, [spec["id_label"], "Name",
                            "Class" if key != "campus_manager" else "Programme",
                            "Charged", "Paid", "Balance"],
         rows=BODY_ROWS, widths=[16, 26, 18, 14, 14, 14, 4, 26, 4, 16])
    for r in range(HEAD_ROW + 8, HEAD_ROW + 8 + BODY_ROWS):
        for c in (4, 5, 6):
            ws.cell(row=r, column=c).number_format = MONEY
    ws.freeze_panes = ws.cell(row=HEAD_ROW + 8, column=1)

    # -------------------------------------------------------------- Students
    ws = wb.create_sheet(spec["whos"])
    ws.sheet_view.showGridLines = False
    if key == "campus_manager":
        heads = ["ID", spec["id_label"], "Name", "Programme code", "Year",
                 "Intake", "Mode", "Phone"]
        editable = [False, True, True, True, True, True, True, True]
        widths = [7, 18, 26, 16, 8, 14, 12, 16]
        last_col = "H"
        dob_col = None
    else:
        # Learner ID through Country mirror what schema v4 added to the app's
        # own register. A school that has been entering these in the app must
        # find them here too, or the workbook is a second, thinner idea of who
        # a pupil is.
        heads = ["ID", spec["id_label"], "Name", "Class", "Learner ID",
                 "Date of birth", "Gender", "Country", "Guardian",
                 "Guardian phone"]
        editable = [False, True, True, True, True, True, True, True, True,
                    True]
        widths = [7, 18, 26, 14, 14, 14, 10, 12, 24, 18]
        last_col = "J"
        dob_col = 6
    band(ws, f"A1:{last_col}1", spec["whos"], size=16, height=28)
    label(ws, "A3", "Edit a row and press Save. To admit somebody, type them "
                    "onto the first empty row — leave the ID blank.",
          size=9, color=MUTED, italic=True)
    ws.merge_cells(f"A3:{last_col}4")
    ws["A3"].alignment = Alignment(wrap_text=True, vertical="top")
    grid(ws, HEAD_ROW - 1, heads, rows=BODY_ROWS, editable=editable,
         widths=widths)
    if dob_col:
        # Text, not a date format. Left as General, Excel silently rewrites
        # anything that looks like a date into its own Date type the moment
        # it is typed — using the *workbook's* locale, not the one on the
        # birth certificate — and IsoDate() on the VBA side would then be
        # reading a value Excel already got wrong rather than what was typed.
        for r in range(HEAD_ROW, HEAD_ROW + BODY_ROWS):
            ws.cell(row=r, column=dob_col).number_format = "@"
    ws.freeze_panes = ws.cell(row=HEAD_ROW, column=1)

    # --------------------------------------------------------- extra sheets
    for extra in spec["extra_sheets"]:
        ws = wb.create_sheet(extra)
        ws.sheet_view.showGridLines = False
        if extra == "Results":
            band(ws, "A1:J1", "Results — a whole class at a glance",
                 size=16, height=28)
            selector(ws, "B", "Class")
            selector(ws, "D", "Term")
            label(ws, "H3",
                  "Read-only. Result 1 means qualified for the certificate, "
                  "not a first grade. Result 2 names its reason.",
                  size=9, color=MUTED, italic=True)
            ws.merge_cells("H3:J4")
            ws["H3"].alignment = Alignment(wrap_text=True, vertical="top")
            grid(ws, HEAD_ROW, ["Admission no", "Name", "Subjects",
                                "Project work", "Average", "Result", "Why not"],
                 rows=BODY_ROWS, widths=[16, 26, 10, 13, 10, 12, 46])
        else:
            band(ws, "A1:J1", "Progression — where every student stands",
                 size=16, height=28)
            selector(ws, "B", "Semester")
            label(ws, "H3",
                  "Read-only. Computed by the app's own rules: three failures "
                  "of one course discontinues, and a CGPA below 2.0 is "
                  "probation.",
                  size=9, color=MUTED, italic=True)
            ws.merge_cells("H3:J4")
            ws["H3"].alignment = Alignment(wrap_text=True, vertical="top")
            grid(ws, HEAD_ROW, ["Registration no", "Name", "Programme", "CGPA",
                                "Load (CU)", "Retakes", "Standing", "Why"],
                 rows=BODY_ROWS, widths=[18, 26, 16, 9, 11, 10, 22, 46])
        ws.freeze_panes = ws.cell(row=BODY_ROW, column=1)

    # -------------------------------------------------------------- Settings
    ws = wb.create_sheet("Settings")
    ws.sheet_view.showGridLines = False
    band(ws, "A1:F1", "Settings", size=16, height=28)
    label(ws, "A3", "Database file", bold=True)
    label(ws, "A4", "Override path", size=9, color=MUTED)
    field(ws, "B4"); ws.merge_cells("B4:F4")
    label(ws, "A5", "Resolved to", size=9, color=MUTED)
    c = field(ws, "B5", kind="calc"); ws.merge_cells("B5:F5")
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
    for col, w in zip("ABCDEF", [18, 22, 18, 18, 18, 18]):
        ws.column_dimensions[col].width = w

    out = f"excel_pos/{key}/{''.join(w.capitalize() for w in key.split('_'))}_Template.xlsx"
    wb.save(out)
    print("wrote", out)
