#!/bin/zsh
# Bring KJ4DXK's changes from github.com/kj4dxk/APRSERJi into this fork (jpwatters/APRSERJi), keep KC9KKO's
# app identity, update the shared APRS core and check that everything still builds. Nothing is pushed:
# run ./push.sh afterwards.
#
# KC9KKO's identity, put back after every merge:
#   - bundle ID com.kc9kko.APRSERJi (Watch: com.kc9kko.APRSERJi.watchkitapp) instead of upstream's
#     org.aprserji.app, so settings, the Keychain passcode, installed apps and the Watch pairing carry on;
#   - signing team 7Q943H255L, which release.sh, install-iphone.command and the tour need;
#   - GitHub Actions builds and tests only: upstream's tag-triggered release job is turned off here, because
#     ./release.sh posts the signed, notarized disk image itself;
#   - the app's releases link and update check use jpwatters/APRSERJi's releases (the signed, notarized
#     builds), not kj4dxk/APRSERJi's;
#   - README.md: the clone address (jpwatters/APRSERJi), how to pick up KJ4DXK's changes, KC9KKO's signing
#     notes and the releases link (kc9kko/APRSERJi-MacOS).
#
# Usage: ./sync-upstream.sh              merge upstream/main, keep the identity, build and test
#        ./sync-upstream.sh --identity   only put the identity back (after finishing a hand merge)
set -euo pipefail
cd ~/src/APRSERJi
UPSTREAM_URL=https://github.com/kj4dxk/APRSERJi.git
TEAM=7Q943H255L
BUNDLE=com.kc9kko.APRSERJi
LOG=.cbuild/sync-upstream.log
mkdir -p .cbuild

keep_identity() {
  python3 - "$TEAM" "$BUNDLE" <<'PY'
import re, sys
team, bundle = sys.argv[1], sys.argv[2]
p = "project.yml"; s = open(p).read(); before = s
s = s.replace("org.aprserji.app", bundle)
if not re.search(r"^\s*DEVELOPMENT_TEAM:", s, re.M):
    s = re.sub(r'^(\s*)(CURRENT_PROJECT_VERSION: "[^"]*"\n)',
               rf"\1\2\1# Stable signing with KC9KKO's team keeps Keychain access approved between builds.\n\1DEVELOPMENT_TEAM: {team}\n",
               s, count=1, flags=re.M)
# Contacts (Send email or iMessage picks the recipient from Contacts): usage text and the Mac entitlement.
contacts = "APRSERJi lets you pick a phone number or email address from Contacts to send a message or email to."
if "NSContactsUsageDescription" not in s:
    s = re.sub(r"^(\s*)(UIFileSharingEnabled: true\n)",
               rf"\1\2\1NSContactsUsageDescription: &contactsUsage {contacts}\n", s, count=1, flags=re.M)
    s = re.sub(r"^(\s*)(NSBluetoothAlwaysUsageDescription: [^\n]*\n)",
               r"\1\2\1NSContactsUsageDescription: *contactsUsage\n", s, count=1, flags=re.M)
# Run in background / Keep running when locked need the location background mode on iPhone and iPad.
if "UIBackgroundModes" not in s:
    s = re.sub(r"^(\s*)(UIFileSharingEnabled: true\n)", r"\1\2\1UIBackgroundModes: [location]\n", s, count=1, flags=re.M)
if "personal-information.addressbook" not in s:
    s = re.sub(r"^(\s*)(com\.apple\.security\.personal-information\.location: true\n)",
               r"\1\2\1com.apple.security.personal-information.addressbook: true\n", s, count=1, flags=re.M)
if s != before: open(p, "w").write(s); print("  project.yml: bundle ID, signing team, Contacts and background location")
p = ".github/workflows/apple.yml"
try:
    s = open(p).read(); before = s
    s = re.sub(r"^(  release:\n    )if: github\.ref_type == 'tag'.*$",
               r"\1if: false  # jpwatters/APRSERJi: releases come from ./release.sh (signed and notarized)",
               s, flags=re.M)
    if s != before: open(p, "w").write(s); print("  apple.yml: tag-triggered release job off")
except FileNotFoundError:
    pass
# README.md: this fork's clone address, sync, signing and releases.
import re as _re
try:
    p = "README.md"; s = open(p).read(); before = s
    s = s.replace("git clone --recurse-submodules https://github.com/kj4dxk/APRSERJi.git",
                  "git clone --recurse-submodules https://github.com/jpwatters/APRSERJi.git")
    sync = " To pick up KJ4DXK's changes from kj4dxk/APRSERJi, run `./sync-upstream.sh`, then `./push.sh`."
    s = _re.sub(r"^(Run `xcodegen generate` again after adding files[^\n]*?pinned submodule\.)(?![^\n]*sync-upstream)",
                lambda m: m.group(1) + sync, s, count=1, flags=_re.M)
    signing = ("**Signing.** `project.yml` signs with team `7Q943H255L` and bundle ID `com.kc9kko.APRSERJi` "
               "(Watch: `com.kc9kko.APRSERJi.watchkitapp`), and gives the Mac app a `keychain-access-groups` entitlement "
               "(an older passcode saved in the Keychain moves to settings.toml). To build under your own Apple "
               "developer account, change "
               "`DEVELOPMENT_TEAM`, the app and Watch `PRODUCT_BUNDLE_IDENTIFIER` values, `WKCompanionAppBundleIdentifier` "
               "and the entitlement's bundle ID in `project.yml`, then run `xcodegen generate`.")
    s = _re.sub(r"^\*\*Signing\.\*\*.*$", lambda m: signing, s, count=1, flags=_re.M)
    releases = ("Signed and notarized Mac releases (a disk image with the app, the tour and these documents) are on "
                "[kc9kko/APRSERJi-MacOS](https://github.com/kc9kko/APRSERJi-MacOS/releases). There is no App Store "
                "or TestFlight build: iPhone, iPad and Apple Watch installs are built and signed in Xcode.")
    s = _re.sub(r"^(The \[GitHub releases page\]\(https://github\.com/kj4dxk/APRSERJi/releases\)[^\n]*"
                r"|APRSERJi is available as source code only; there is no App Store or TestFlight build\.)$",
                lambda m: releases, s, count=1, flags=_re.M)
    if s != before: open(p, "w").write(s); print("  README.md: clone address, sync, signing and releases")
except FileNotFoundError:
    pass
# Releases link and update check: this fork's releases.
for p in ("App/APRSERJiApp.swift", "App/ReleaseView.swift", "App/QRZ.swift", "WidgetShared/WidgetStore.swift"):
    try:
        s = open(p).read(); before = s
        for old, new in (("https://github.com/kj4dxk/APRSERJi/releases", "https://github.com/jpwatters/APRSERJi/releases"),
                         ("/kj4dxk/APRSERJi/releases/tag/", "/jpwatters/APRSERJi/releases/tag/"),
                         ("api.github.com/repos/kj4dxk/APRSERJi/releases", "api.github.com/repos/jpwatters/APRSERJi/releases"),
                         # The widgets' app group follows this fork's bundle ID.
                         ('"group.org.aprserji.app"', '"group.com.kc9kko.APRSERJi"'),
                         # The QRZ.com password stays under this fork's Keychain service.
                         ('"org.aprserji.app.qrz"', '"com.kc9kko.APRSERJi.qrz"'),
                         # About and Check for updates: the Apple fork link opens the signed Mac releases.
                         ('fork", URL(string: "https://github.com/jpwatters/APRSERJi")!)',
                          'fork", URL(string: "https://github.com/kc9kko/APRSERJi-MacOS/releases")!)')):
            s = s.replace(old, new)
        if s != before: open(p, "w").write(s); print(f"  {p}: releases from jpwatters/APRSERJi")
    except FileNotFoundError:
        pass
PY
  local files=(project.yml .github/workflows/apple.yml App/APRSERJiApp.swift App/ReleaseView.swift App/QRZ.swift WidgetShared/WidgetStore.swift README.md)
  if [ -n "$(git status --porcelain -- $files)" ]; then
    git add -- ${^files}(N)   # only the ones that exist
    git commit -q -m "Keep KC9KKO's bundle ID, signing team, releases and README notes; GitHub Actions builds only"
    echo "Committed the identity changes."
  else
    echo "Identity already in place."
  fi
}

if [[ "${1:-}" == --identity ]]; then keep_identity; exit 0; fi

[ "$(git branch --show-current)" = main ] || { echo "Switch to main first (git checkout main)."; exit 1; }
if [ -n "$(git status --porcelain)" ]; then
  echo "Commit your own changes first (./push.sh \"What changed\") so the merge starts clean:"
  git status --short
  exit 1
fi
git remote get-url upstream >/dev/null 2>&1 || git remote add upstream "$UPSTREAM_URL"

echo "== Fetching KJ4DXK's repository =="
git fetch upstream
NEW=$(git rev-list --count HEAD..upstream/main)
if (( NEW == 0 )); then
  echo "Already up to date with kj4dxk/APRSERJi."
  keep_identity
  exit 0
fi
echo "$NEW new commit(s) from KJ4DXK:"
git log --oneline --no-merges HEAD..upstream/main | sed 's/^/  /'

echo "== Merging =="
if ! git merge --no-edit -m "Merge KJ4DXK's changes from kj4dxk/APRSERJi" upstream/main; then
  # project.yml and the workflow only conflict over the identity lines: take KJ4DXK's version and put the
  # identity back below. Anything else needs a person.
  conflicted=$(git diff --name-only --diff-filter=U)
  others=$(print -r -- "$conflicted" | grep -vxE 'project\.yml|\.github/workflows/apple\.yml' || true)
  if [ -n "$others" ]; then
    echo
    echo "These files need a hand merge (the merge is left in progress):"
    print -r -- "$others" | sed 's/^/  /'
    echo "Fix them, then:  git add -A && git commit --no-edit && ./sync-upstream.sh --identity"
    echo "Or give up on this merge:  git merge --abort"
    exit 1
  fi
  for f in ${(f)conflicted}; do git checkout --theirs -- "$f"; git add -- "$f"; done
  git commit -q --no-edit
fi

echo "== Keeping KC9KKO's identity =="
keep_identity

echo "== Shared APRS core =="
git submodule update --init --recursive
git -C shared/aprs-core log --oneline -1

echo "== Building and testing (log: $LOG) =="
{
  ./gradlew --console=plain macosArm64Test assembleAprsCoreReleaseXCFramework
  xcodegen generate
  xcodebuild -project APRSERJi.xcodeproj -scheme APRSERJi-macOS -destination 'platform=macOS' \
    -derivedDataPath build/SyncDD build
  xcodebuild -project APRSERJi.xcodeproj -scheme APRSERJi-iOS -destination 'generic/platform=iOS' \
    -derivedDataPath build/SyncDD CODE_SIGNING_ALLOWED=NO build
} > "$LOG" 2>&1 || {
  grep -E "error:|^e: |FAILED|BUILD FAILED" "$LOG" | sed 's|'"$PWD"'/||' | sort -u | head -40
  echo "The build or tests failed (details in $LOG). The merge is committed here only; nothing was pushed."
  exit 1
}
grep -E "BUILD (SUCCESSFUL|SUCCEEDED)" "$LOG" | sed 's/^/  /'

VERSION=$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
echo
echo "Done: merged, identity kept, built and tested. Version in project.yml: $VERSION"
echo "Next:  ./push.sh \"Merge KJ4DXK's changes\"   (then ./push+release.sh for a new release)"
