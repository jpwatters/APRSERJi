#!/bin/zsh
# Make the documents that go on the disk image and kc9kko/APRSERJi-MacOS:
#   Readme.PDF              from README.md               (when README.md is newer, or with --all)
#   docs/architecture.pdf   from docs/architecture.md    (when the Markdown is newer, or with --all)
#   docs/APRSERJi.pdf       the project document: cover, changes, project log, files and commits, building,
#                           sources and complete listings, for the version in project.yml (always)
# A copy of APRSERJi.pdf also goes to ~/Claude/APRSERJi when that folder exists. The screenshot tour is not
# touched; ./tour.sh makes it. release.sh, releasekko.sh and refresh-dmg.sh run this before building a disk image.
#
# The summary of changes and the project log in APRSERJi.pdf are written by hand (tools/document/content.py);
# the version, date, commits, file table and listings are filled in here.
#
# Usage: ./make-docs.sh            make what's out of date, and APRSERJi.pdf
#        ./make-docs.sh --all      make all three
#        ./make-docs.sh --setup    install what this needs on a Mac (pandoc, reportlab, pypdf, DejaVu fonts)
#        ./make-docs.sh --check    only say whether the tools are there
#
# Python runs from its own environment in ~/.aprserji-docs (made by --setup), so it works whatever python3 or
# virtual environment the shell has.
set -euo pipefail
cd ~/src/APRSERJi
MODE=${1:-}
VENV=~/.aprserji-docs/venv
PY=$VENV/bin/python3

# The folder holding DejaVuSans.ttf, wherever Homebrew or a font manager put it.
dejavu_dir() {
  local f
  for f in ~/Library/Fonts/DejaVuSans.ttf /Library/Fonts/DejaVuSans.ttf; do [ -f "$f" ] && { dirname "$f"; return; }; done
  f=$(mdfind -name DejaVuSans.ttf 2>/dev/null | grep -E '/DejaVuSans\.ttf$' | head -1 || true)
  [ -z "$f" ] && command -v brew >/dev/null && \
    f=$(find "$(brew --prefix)/Caskroom/font-dejavu" -name DejaVuSans.ttf 2>/dev/null | head -1 || true)
  if [ -n "$f" ]; then dirname "$f"; fi
}

check() {
  local missing=()
  command -v pandoc >/dev/null || missing+=("pandoc")
  [ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ] || \
    [ -x "$HOME/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ] || missing+=("Google Chrome")
  [ -x $PY ] && $PY -c 'import reportlab' 2>/dev/null || missing+=("reportlab (Python)")
  [ -x $PY ] && $PY -c 'import pypdf' 2>/dev/null || missing+=("pypdf (Python)")
  [ -n "$(dejavu_dir)" ] || missing+=("DejaVu fonts")
  if (( ${#missing} )); then
    echo "Missing for make-docs.sh: ${(j:, :)missing}"
    echo "Run ./make-docs.sh --setup to install them."
    return 1
  fi
  echo "make-docs.sh has what it needs: pandoc $(pandoc --version | head -1 | awk '{print $2}'), Chrome, " \
       "reportlab $($PY -c 'import reportlab; print(reportlab.Version)'), pypdf $($PY -c 'import pypdf; print(pypdf.__version__)'), DejaVu fonts in $(dejavu_dir)"
}

if [[ "$MODE" == --setup ]]; then
  command -v brew >/dev/null || { echo "Install Homebrew first: https://brew.sh"; exit 1; }
  command -v pandoc >/dev/null || brew install pandoc
  if [ -z "$(dejavu_dir)" ]; then
    brew install --cask font-dejavu || true
    # Homebrew can think the fonts are installed after they were removed; put them back.
    [ -n "$(dejavu_dir)" ] || brew reinstall --cask font-dejavu
  fi
  if ! { [ -x $PY ] && $PY -c 'import reportlab, pypdf' 2>/dev/null; }; then
    # Its own environment, made from a python3 outside any virtual environment the shell may have active.
    BASEPY=$(command -v /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3 2>/dev/null | head -1)
    [ -n "$BASEPY" ] || BASEPY=python3
    rm -rf "${VENV:?}"
    mkdir -p "$(dirname $VENV)"
    env -u VIRTUAL_ENV -u PYTHONHOME "$BASEPY" -m venv "$VENV"
    $PY -m pip install --quiet --upgrade pip
    $PY -m pip install --quiet reportlab pypdf
  fi
  check
  exit $?
fi
if [[ "$MODE" == --check ]]; then check; exit $?; fi
check >/dev/null || { check; exit 1; }

# Readme.PDF and docs/architecture.pdf, when their Markdown changed.
make_md() {   # source.md output.pdf "footer title"
  if [[ "$MODE" == --all || ! -f "$2" || "$1" -nt "$2" ]]; then
    $PY tools/docs/md2pdf.py "$1" "$2" "$3"
  else
    echo "$2 is up to date."
  fi
}
make_md README.md Readme.PDF "APRSERJi README"
make_md docs/architecture.md docs/architecture.pdf "APRSERJi: cross-platform audit and Apple architecture"

# docs/APRSERJi.pdf for the version in project.yml.
VERSION=$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
BUILD=$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
BASE=69c3586
META=$(mktemp -d)
trap 'rm -rf "$META"' EXIT
git diff --name-status $BASE HEAD > "$META/namestatus.txt"
git diff --numstat $BASE HEAD > "$META/numstat.txt"
git log --reverse --format='%h%x09%ad%x09%an%x09%s' --date=short $BASE..HEAD > "$META/commits.txt"
TOTAL=$(wc -l < "$META/commits.txt" | tr -d ' ')
KJ=$(awk -F'\t' 'tolower($3) ~ /^kj4dxk/' "$META/commits.txt" | wc -l | tr -d ' ')
FIRST=$(head -1 "$META/commits.txt" | cut -f1)
export APRSERJI_DOC_VERSION="$VERSION (build $BUILD)"
export APRSERJI_DOC_DATE=$($PY -c 'import datetime; d = datetime.date.today(); print(f"{d:%B} {d.day}, {d.year}")')
export APRSERJI_DOC_HEAD=$(git rev-parse --short HEAD)
export APRSERJI_DOC_COMMITS="$TOTAL $(( TOTAL - KJ )) $KJ $FIRST"
export APRSERJI_DOC_CORE=$(git -C shared/aprs-core rev-parse --short HEAD 2>/dev/null || echo unknown)
export DEJAVU_DIR=$(dejavu_dir)
$PY tools/document/make_aprserji_pdf.py . docs/APRSERJi.pdf App/Assets.xcassets/AppIcon.appiconset/ios-1024.png "$META"
[ -d ~/Claude/APRSERJi ] && cp docs/APRSERJi.pdf ~/Claude/APRSERJi/APRSERJi.pdf && echo "Copied to ~/Claude/APRSERJi/APRSERJi.pdf"
WRITTEN=$($PY -c 'import sys; sys.path.insert(0, "tools/document"); import content; print(content.NARRATIVE_VERSION)')
if [[ "$WRITTEN" != "$VERSION" ]]; then
  echo "Note: APRSERJi.pdf's summary of changes and project log were last written for $WRITTEN; this is $VERSION."
  echo "      Its version, commits, file table and listings are current. Ask Claude to add this release's work."
fi
rm -rf tools/docs/__pycache__ tools/document/__pycache__
