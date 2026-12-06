#!/usr/bin/env python3
"""
Builds APRSERJi.pdf: cover, contents, summary of changes from the original application, project log, files and
commits, building and releasing, sources, driver listings and application listings (complete files, numbered).
Usage: make_aprserji_pdf.py SOURCE_TREE OUTPUT.pdf ICON.png [META_DIR]
SOURCE_TREE holds the checkout's files; META_DIR (default SOURCE_TREE/.cbuild) holds namestatus.txt, numstat.txt
and commits.txt (hash, date, author, subject, tab-separated). ../../make-docs.sh makes them and sets the version.
Needs reportlab and the DejaVu fonts (./make-docs.sh --setup installs both on a Mac).
"""
import os
import sys

from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import inch
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (BaseDocTemplate, CondPageBreak, Flowable, Frame, Image, KeepTogether, PageBreak,
                                PageTemplate, Paragraph, Preformatted, Spacer, Table, TableStyle)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import content as C  # noqa: E402
from old_sources import OLD_SOURCES  # noqa: E402

ROOT, OUT, ICON = sys.argv[1], sys.argv[2], sys.argv[3]
META = sys.argv[4] if len(sys.argv) > 4 else os.path.join(ROOT, ".cbuild")


def font_folder():
    """The folder holding DejaVuSans.ttf: Homebrew's font-dejavu puts it in ~/Library/Fonts."""
    places = [os.environ.get("DEJAVU_DIR", ""), os.path.expanduser("~/Library/Fonts"), "/Library/Fonts",
              "/opt/homebrew/share/fonts", "/usr/local/share/fonts", "/usr/share/fonts/truetype/dejavu"]
    for place in places:
        if place and os.path.isfile(os.path.join(place, "DejaVuSans.ttf")):
            return place + "/"
    for place in places[1:]:
        for folder, _, names in os.walk(place) if os.path.isdir(place) else []:
            if "DejaVuSans.ttf" in names:
                return folder + "/"
    raise SystemExit("The DejaVu fonts aren't installed; run ./make-docs.sh --setup")


FONTS = font_folder()
pdfmetrics.registerFont(TTFont("Body", FONTS + "DejaVuSans.ttf"))
pdfmetrics.registerFont(TTFont("Body-Bold", FONTS + "DejaVuSans-Bold.ttf"))
pdfmetrics.registerFont(TTFont("Body-Italic", FONTS + "DejaVuSans-Oblique.ttf"))
pdfmetrics.registerFont(TTFont("Mono", FONTS + "DejaVuSansMono.ttf"))
pdfmetrics.registerFontFamily("Body", normal="Body", bold="Body-Bold", italic="Body-Italic", boldItalic="Body-Bold")

PAGE_W, PAGE_H = letter
MARGIN = 0.7 * inch
TEXT_W = PAGE_W - 2 * MARGIN
INK, GRAY, RULE, ACCENT = colors.HexColor("#1d1d1f"), colors.HexColor("#5f6368"), colors.HexColor("#d0d4da"), colors.HexColor("#1f4e8c")

S = {
    "title": ParagraphStyle("title", fontName="Body-Bold", fontSize=34, leading=40, alignment=TA_CENTER, textColor=INK),
    "subtitle": ParagraphStyle("subtitle", fontName="Body", fontSize=13, leading=18, alignment=TA_CENTER, textColor=GRAY),
    "caption": ParagraphStyle("caption", fontName="Body-Italic", fontSize=9, leading=12, alignment=TA_CENTER, textColor=GRAY),
    "h1": ParagraphStyle("h1", fontName="Body-Bold", fontSize=18, leading=23, spaceBefore=4, spaceAfter=10, textColor=ACCENT),
    "h2": ParagraphStyle("h2", fontName="Body-Bold", fontSize=12, leading=16, spaceBefore=10, spaceAfter=4, textColor=INK),
    "body": ParagraphStyle("body", fontName="Body", fontSize=9.5, leading=13.5, spaceAfter=6, textColor=INK),
    "bullet": ParagraphStyle("bullet", fontName="Body", fontSize=9.5, leading=13, leftIndent=14, bulletIndent=3,
                             spaceAfter=3, textColor=INK),
    "small": ParagraphStyle("small", fontName="Body", fontSize=8.5, leading=11.5, textColor=INK),
    "smallgray": ParagraphStyle("smallgray", fontName="Body", fontSize=8.5, leading=11.5, textColor=GRAY),
    "src_title": ParagraphStyle("src_title", fontName="Body-Bold", fontSize=9.5, leading=13, textColor=INK),
    "src_url": ParagraphStyle("src_url", fontName="Mono", fontSize=8, leading=11, textColor=ACCENT),
    "src_desc": ParagraphStyle("src_desc", fontName="Body", fontSize=9, leading=12.5, spaceAfter=9, textColor=INK),
    "file_head": ParagraphStyle("file_head", fontName="Body-Bold", fontSize=10, leading=13, spaceBefore=12, textColor=INK),
    "file_note": ParagraphStyle("file_note", fontName="Body", fontSize=8.5, leading=11.5, spaceAfter=4, textColor=GRAY),
    "code": ParagraphStyle("code", fontName="Mono", fontSize=8.5, leading=11.5, leftIndent=14, spaceBefore=2,
                           spaceAfter=8, textColor=INK, backColor=colors.HexColor("#f4f5f7"), borderPadding=5),
}


def esc(text):
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def table(rows, widths, header=True, size=8.5):
    data = [[Paragraph(esc(str(cell)), ParagraphStyle("t", fontName="Body-Bold" if header and r == 0 else "Body",
                                                       fontSize=size, leading=size + 3, textColor=INK))
             for cell in row] for r, row in enumerate(rows)]
    t = Table(data, colWidths=widths, repeatRows=1 if header else 0)
    style = [("VALIGN", (0, 0), (-1, -1), "TOP"), ("LINEBELOW", (0, 0), (-1, -1), 0.4, RULE),
             ("TOPPADDING", (0, 0), (-1, -1), 3), ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]
    if header:
        style += [("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#eef1f5"))]
    t.setStyle(TableStyle(style))
    return t


class CodeLines(Flowable):
    """Numbered source lines drawn in a monospaced font, split across pages as needed."""
    SIZE, LEADING, GUTTER = 6.8, 8.3, 30

    def __init__(self, lines):
        super().__init__()
        self.lines = lines  # [(number or "", text)]

    def wrap(self, aw, ah):
        self.width = aw
        return aw, len(self.lines) * self.LEADING + 2

    def split(self, aw, ah):
        fit = int((ah - 2) // self.LEADING)
        if fit <= 3 or fit >= len(self.lines):
            return [] if fit <= 3 else [self]
        return [CodeLines(self.lines[:fit]), CodeLines(self.lines[fit:])]

    def draw(self):
        c = self.canv
        y = len(self.lines) * self.LEADING - self.SIZE
        for number, text in self.lines:
            c.setFont("Mono", self.SIZE)
            if number != "":
                c.setFillColor(GRAY)
                c.drawRightString(self.GUTTER - 8, y, str(number))
            c.setFillColor(INK)
            c.drawString(self.GUTTER, y, text)
            y -= self.LEADING


def code_lines(text):
    width = int((TEXT_W - CodeLines.GUTTER) / (pdfmetrics.stringWidth("M", "Mono", CodeLines.SIZE)))
    out = []
    for number, line in enumerate(text.expandtabs(4).split("\n"), 1):
        if not line:
            out.append((number, ""))
            continue
        first = True
        while line:
            room = width if first else width - 2
            out.append((number if first else "", (line[:room] if first else "↪ " + line[:room])))
            line = line[room:]
            first = False
    if out and out[-1][1] == "" and text.endswith("\n"):
        out.pop()
    return out


def read(path):
    return open(os.path.join(ROOT, path), encoding="utf-8").read()


def status_of(path, status_map):
    return {"A": "New", "M": "Changed"}.get(status_map.get(path, ""), "Unchanged")


def on_page(canvas, doc):
    canvas.saveState()
    if doc.page > 1:
        canvas.setFont("Body", 7.5)
        canvas.setFillColor(GRAY)
        canvas.drawString(MARGIN, 0.45 * inch, f"APRSERJi — jpwatters/APRSERJi, version {C.VERSION}")
        canvas.drawRightString(PAGE_W - MARGIN, 0.45 * inch, f"Page {doc.page}")
        canvas.setStrokeColor(RULE)
        canvas.setLineWidth(0.4)
        canvas.line(MARGIN, 0.58 * inch, PAGE_W - MARGIN, 0.58 * inch)
    canvas.restoreState()


def build():
    status_map = {}
    for line in open(os.path.join(META, "namestatus.txt")):
        parts = line.split()
        if len(parts) >= 2:
            status_map[parts[1]] = parts[0]
    numstat = {}
    for line in open(os.path.join(META, "numstat.txt")):
        parts = line.split("\t")
        if len(parts) == 3:
            numstat[parts[2].strip()] = (parts[0], parts[1])
    commits = [line.rstrip("\n").split("\t") for line in open(os.path.join(META, "commits.txt")) if line.strip()]

    story = []
    # Cover
    story += [Spacer(1, 0.5 * inch), Paragraph("APRSERJi", S["title"]), Spacer(1, 8),
              Paragraph("Native APRS station map, two-way messaging and beaconing for Mac, iPhone, iPad and Apple Watch",
                        S["subtitle"]), Spacer(1, 22)]
    icon = Image(ICON, width=2.3 * inch, height=2.3 * inch)
    story += [icon, Spacer(1, 6), Paragraph("The app icon, from KC9KKO's first APRSERJi beacon as seen on aprs.fi",
                                            S["caption"]), Spacer(1, 22)]
    story.append(table([list(r) for r in C.COVER_ROWS], [1.6 * inch, TEXT_W - 1.6 * inch], header=False, size=9))
    story.append(PageBreak())

    # Contents
    story.append(Paragraph("Contents", S["h1"]))
    for line in C.CONTENTS:
        story.append(Paragraph(esc(line), S["bullet"], bulletText="•"))
    story += [Spacer(1, 8), Paragraph(esc(C.CONTENTS_NOTE), S["body"]), PageBreak()]

    # 1. Summary of changes
    story.append(Paragraph("1. Summary of changes from the original application", S["h1"]))
    story.append(Paragraph(esc(C.SUMMARY_INTRO), S["body"]))
    for heading, bullets in C.SUMMARY:
        items = [Paragraph(esc(heading), S["h2"])] + [Paragraph(esc(b), S["bullet"], bulletText="•") for b in bullets]
        story.append(KeepTogether(items[:2]))
        story += items[2:]
    story.append(PageBreak())

    # 2. Project log
    story.append(Paragraph("2. Project log — the work, request by request", S["h1"]))
    story.append(Paragraph("What was asked for and what came of it, in order, from the first feature work to "
                           f"release {C.VERSION}.", S["body"]))
    for number, (title, text) in enumerate(C.LOG, 1):
        story.append(KeepTogether([Paragraph(f"{number}. {esc(title)}", S["h2"]), Paragraph(esc(text), S["body"])]))
    story.append(PageBreak())

    # 3. Files and commits
    story.append(Paragraph("3. Files and commits", S["h1"]))
    story.append(Paragraph(f"Every file that differs from upstream commit {C.BASE}, excluding images and the tour's "
                           "screenshots. Files marked (KJ4DXK) came from his 0.5.14–0.5.16 work.", S["body"]))
    rows = [("File", "Status", "Lines", "Purpose")]
    added = removed = 0
    for path in sorted(numstat):
        if "Assets.xcassets" in path or path.startswith("docs/"):
            continue
        a, d = numstat[path]
        if a == "-":
            continue
        added += int(a)
        removed += int(d)
        lines = f"+{a}" + (f" / −{d}" if d != "0" else "")
        rows.append((path.replace("src/appleMain/kotlin/org/aprserji/", "src/appleMain/…/").replace(
            "src/appleTest/kotlin/org/aprserji/", "src/appleTest/…/"), status_of(path, status_map), lines,
            C.FILE_NOTES.get(path, "")))
    story.append(table(rows, [2.35 * inch, 0.7 * inch, 0.85 * inch, TEXT_W - 3.9 * inch]))
    story.append(Spacer(1, 6))
    story.append(Paragraph(f"Totals: {len(rows) - 1} files, about {added:,} lines added and {removed:,} removed, "
                           "plus the app icons, the README screenshots, the tour, Readme.PDF, architecture.pdf and this "
                           "document.", S["smallgray"]))
    story.append(CondPageBreak(2 * inch))
    story.append(Paragraph("Commits", S["h2"]))
    def by(author):
        return "KJ4DXK" if author.lower().startswith("kj4dxk") else "KC9KKO"
    rows = [("Commit", "Date", "By", "Description")]
    for c in commits:
        rows.append((c[0], c[1], by(c[2]), c[3]) if len(c) >= 4 else (c[0], c[1], "KC9KKO", c[-1]))
    story.append(table(rows, [0.75 * inch, 0.85 * inch, 0.65 * inch, TEXT_W - 2.25 * inch], size=8))
    story.append(PageBreak())

    # 4. Building, running, releasing and testing
    story.append(Paragraph("4. Building, running, releasing and testing", S["h1"]))
    story.append(Paragraph("Prerequisites", S["h2"]))
    story.append(table(C.PREREQS, [1.3 * inch, 1.6 * inch, TEXT_W - 2.9 * inch]))
    story.append(Paragraph("Get the code", S["h2"]))
    story.append(Preformatted(C.GET_CODE, S["code"]))
    story.append(Paragraph("Build, test and run", S["h2"]))
    story.append(Preformatted(C.BUILD, S["code"]))
    story.append(Paragraph(esc(C.BUILD_NOTE), S["body"]))
    story.append(Paragraph("Scripts", S["h2"]))
    story.append(table(C.SCRIPTS, [1.8 * inch, TEXT_W - 1.8 * inch]))
    story.append(KeepTogether([Paragraph("Verify the features", S["h2"])] +
                              [Paragraph(esc(v), S["bullet"], bulletText="•") for v in C.VERIFY[:2]]))
    story += [Paragraph(esc(v), S["bullet"], bulletText="•") for v in C.VERIFY[2:]]
    story.append(KeepTogether([Paragraph("Limitations", S["h2"])] +
                              [Paragraph(esc(v), S["bullet"], bulletText="•") for v in C.LIMITS]))
    story.append(PageBreak())

    # 5. Sources: as many per page as fit, none split across pages.
    story.append(Paragraph("5. Sources", S["h1"]))
    for number, (title, url, desc) in enumerate(OLD_SOURCES + C.NEW_SOURCES, 1):
        story.append(KeepTogether([Paragraph(f"{number}. {esc(title)}", S["src_title"]),
                                   Paragraph(esc(url), S["src_url"]), Paragraph(esc(desc), S["src_desc"])]))
    story.append(PageBreak())

    # 6 and 7. Listings
    def listings(heading, intro, files):
        story.append(Paragraph(heading, S["h1"]))
        story.append(Paragraph(esc(intro), S["body"]))
        for path in files:
            text = read(path)
            count = text.count("\n") + (0 if text.endswith("\n") else 1)
            note = C.LISTING_NOTES.get(path) or C.FILE_NOTES.get(path, "")
            story.append(CondPageBreak(1.6 * inch))
            story.append(Paragraph(f"{esc(path)} [{status_of(path, status_map)}, {count} lines]", S["file_head"]))
            if note:
                story.append(Paragraph(esc(note), S["file_note"]))
            story.append(CodeLines(code_lines(text)))
        story.append(PageBreak())

    listings("6. Driver listings",
             "The drivers connect the app to the aprs-core engine, to radios and other programs, and to the "
             "operating system's and network services: APRS-IS and RF, radio ports and the virtual radio, packet "
             "bookkeeping, SQLite chat storage, Keychain, notifications, GPS, NWS alerts, map tiles, boundaries and "
             "roads, callsign lookup and the link between the iPhone and the Apple Watch.", C.DRIVER_FILES)
    listings("7. Application listings",
             "The SwiftUI screens of the Mac, iPhone and iPad app, the Apple Watch app, the build configuration, and "
             "the build, release and tour scripts.", C.APP_FILES)
    if isinstance(story[-1], PageBreak):
        story.pop()

    doc = BaseDocTemplate(OUT, pagesize=letter, leftMargin=MARGIN, rightMargin=MARGIN, topMargin=MARGIN,
                          bottomMargin=0.85 * inch, title="APRSERJi", author="KC9KKO",
                          subject="APRSERJi: changes from the original application, sources and listings")
    frame = Frame(MARGIN, 0.85 * inch, TEXT_W, PAGE_H - MARGIN - 0.85 * inch, id="main", leftPadding=0,
                  rightPadding=0, topPadding=0, bottomPadding=0)
    doc.addPageTemplates([PageTemplate(id="page", frames=[frame], onPage=on_page)])
    doc.build(story)


if __name__ == "__main__":
    build()
    print("Wrote", OUT)
