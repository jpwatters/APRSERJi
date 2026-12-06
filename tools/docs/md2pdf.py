#!/usr/bin/env python3
"""
Turns a Markdown file from this repository into a print PDF: pandoc makes a web page (pictures embedded, links
into the repository pointed at github.com/jpwatters/APRSERJi so they work from the PDF), Google Chrome prints it
on Letter pages, and each page gets a footer with the title and "Page n of N".
Used by make-docs.sh. Needs pandoc, Google Chrome, and Python with reportlab and pypdf.
Usage: md2pdf.py SOURCE.md OUTPUT.pdf "Footer title"
"""
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile

from pypdf import PdfReader, PdfWriter
from reportlab.lib.pagesizes import letter
from reportlab.pdfgen import canvas

REPO_URL = "https://github.com/jpwatters/APRSERJi/blob/main/"
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CHROMES = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
           os.path.expanduser("~/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
           "/usr/bin/google-chrome", "/usr/bin/chromium"]


def chrome():
    for path in CHROMES:
        if os.path.exists(path):
            return path
    raise SystemExit("Google Chrome wasn't found; it prints the PDF.")


def absolute_links(text, folder):
    """Links and pictures relative to the Markdown file's folder → full GitHub addresses (pictures stay local)."""
    base = REPO_URL + (folder + "/" if folder else "")
    text = re.sub(r"\]\((?!https?:|#|mailto:)([^)]+)\)", lambda m: "](" + base + m.group(1) + ")", text)
    return re.sub(r'href="(?!https?:|#|mailto:)([^"]+)"', lambda m: 'href="' + base + m.group(1) + '"', text)


def footer(pdf_path, title):
    # The pages belong to the writer before anything is merged onto them (required since pypdf 7).
    writer = PdfWriter(clone_from=pdf_path)
    total = len(writer.pages)
    for number, page in enumerate(writer.pages, 1):
        width, height = float(page.mediabox.width), float(page.mediabox.height)
        buffer = io.BytesIO()
        c = canvas.Canvas(buffer, pagesize=(width, height))
        c.setFont("Helvetica", 7.5)
        c.setFillGray(0.45)
        c.drawString(0.7 * 72, 0.4 * 72, title)
        c.drawRightString(width - 0.7 * 72, 0.4 * 72, f"Page {number} of {total}")
        c.save()
        buffer.seek(0)
        page.merge_page(PdfReader(buffer).pages[0])
    writer.add_metadata({"/Title": title, "/Author": "KC9KKO"})
    with open(pdf_path, "wb") as out:
        writer.write(out)


def main():
    source, output, title = sys.argv[1], sys.argv[2], sys.argv[3]
    source = os.path.abspath(source)
    folder = os.path.relpath(os.path.dirname(source), ROOT)
    folder = "" if folder == "." else folder
    with tempfile.TemporaryDirectory() as work:
        markdown = os.path.join(work, "print.md")
        open(markdown, "w", encoding="utf-8").write(absolute_links(open(source, encoding="utf-8").read(), folder))
        page = os.path.join(work, "print.html")
        subprocess.run(["pandoc", markdown, "-f", "gfm", "-t", "html5", "-s", "--section-divs",
                        "--metadata", f"pagetitle={title}", "--metadata", "lang=en",
                        "--css", os.path.join(HERE, "style.css"), "--embed-resources",
                        "--resource-path", os.path.dirname(source), "-o", page], check=True)
        printed = os.path.join(work, "print.pdf")
        subprocess.run([chrome(), "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
                        "--no-first-run", "--no-default-browser-check", f"--user-data-dir={work}/chrome",
                        f"--print-to-pdf={printed}", "file://" + page],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=180)
        footer(printed, title)
        shutil.copyfile(printed, output)
    print(f"Wrote {output} ({len(PdfReader(output).pages)} pages)")


if __name__ == "__main__":
    main()
