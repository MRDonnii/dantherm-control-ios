#!/bin/bash
# Dantherm Control til iPhone/iPad: byg, test og (gen)installér appen fra en Mac.
#
# Med en gratis Apple-konto (personligt team) udløber appen efter 7 dage – kør scriptet igen,
# så får den 7 nye dage. Login, adresser og API-nøgle bevares, fordi dit lokale bundle-id
# gemmes fast i `.local.env` (ignoreret af git).
#
# Brug:  tools/reinstall.sh [--device <navn|udid>] [--no-install] [--unsigned] [--test]
#   --device     vælg telefon/iPad (ellers: DT_DEVICE, ellers første parrede iPhone/iPad der kan nås)
#   --no-install byg og signér, men installér ikke
#   --unsigned   byg kun uden signering (generic iOS) – tjekker at koden bygger
#   --test       kør enhedstests (DanthermControlTests) i iOS-simulator
# Miljø: DT_TEAM_ID, DT_BUNDLE_ID, DT_DEVICE (kan også ligge i .local.env i projektroden).
#
# Exit: 0 ok · 2 enhed kan ikke nås · 3 ingen Apple-konto i Xcode · 4 værktøjer mangler
#       5 bygning/test fejlede · 6 installation fejlede
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ "$(id -u)" = 0 ]; then
  U=$(stat -f %Su /dev/console 2>/dev/null || true)
  if [ -z "$U" ] || [ "$U" = root ]; then
    echo "FEJL: ingen bruger er logget ind på Mac'en (nøgleringen med certifikatet er låst)."
    exit 4
  fi
  exec launchctl asuser "$(id -u "$U")" sudo -u "$U" -H env -u SUDO_USER -u SUDO_UID -u SUDO_GID -u SUDO_COMMAND "$SELF" "$@"
fi

cd "$ROOT" || exit 4
[ -f .local.env ] && set -a && source .local.env && set +a

DEVICE="${DT_DEVICE:-}"
INSTALL=1
UNSIGNED=0
RUN_TESTS=0

while [ $# -gt 0 ]; do
  case "$1" in
    --device) DEVICE="${2:-}"; shift 2 ;;
    --no-install) INSTALL=0; shift ;;
    --unsigned) UNSIGNED=1; INSTALL=0; shift ;;
    --test) RUN_TESTS=1; INSTALL=0; shift ;;
    -h|--help) sed -n '2,18p' "$SELF"; exit 0 ;;
    *) echo "FEJL: ukendt valg $1"; exit 4 ;;
  esac
done

mkdir -p build/logs
TMP=$(mktemp -d)
LOCAL_PROJECT_YML="$ROOT/project.local.yml"
LOCAL_SPEC_DIR="$ROOT/build/local-spec"
trap 'rm -rf "$TMP" "$LOCAL_PROJECT_YML" "$LOCAL_SPEC_DIR"' EXIT
say() { echo "[$(date '+%H:%M:%S')] $*"; }

# ---------- værktøjer ----------
command -v xcodebuild >/dev/null && xcodebuild -version >/dev/null 2>&1 || {
  echo "FEJL: Xcode mangler eller er ikke gjort klar (kør evt. sudo xcodebuild -runFirstLaunch)."
  exit 4
}
if ! command -v xcodegen >/dev/null; then
  if command -v brew >/dev/null; then
    say "installerer XcodeGen via Homebrew"
    brew install -q xcodegen >/dev/null 2>&1 || true
  fi
  command -v xcodegen >/dev/null || { echo "FEJL: XcodeGen mangler (brew install xcodegen)."; exit 4; }
fi
say "$(xcodebuild -version | head -1), XcodeGen $(xcodegen --version 2>/dev/null | awk '{print $NF}')"

COMMON=(-project DanthermControl.xcodeproj -scheme DanthermControl -derivedDataPath build/DerivedData)

if [ "$RUN_TESTS" = 1 ]; then
  xcodegen generate --quiet --spec project.yml || { echo "FEJL: xcodegen generate fejlede"; exit 5; }
  SIM=$(xcrun simctl list devices available -j | /usr/bin/python3 -c 'import json,sys
d=json.load(sys.stdin).get("devices",{})
for rt, items in sorted(d.items(), reverse=True):
    if "iOS" not in rt: continue
    for it in items:
        if it.get("isAvailable") and "iPhone" in it.get("name",""):
            print(it["udid"]); raise SystemExit(0)
' 2>/dev/null || true)
  [ -n "$SIM" ] || { echo "FEJL: Ingen iPhone-simulator fundet i Xcode."; exit 4; }
  say "kører enhedstests på simulator ($SIM)"
  if xcodebuild "${COMMON[@]}" -destination "platform=iOS Simulator,id=$SIM" CODE_SIGNING_ALLOWED=NO test > build/logs/test.log 2>&1; then
    say "OK: alle enhedstests bestået"; exit 0
  fi
  grep -E 'error:|Test Case .* failed|TEST FAILED' build/logs/test.log | head -20
  echo "FEJL: tests fejlede (build/logs/test.log)"; exit 5
fi

if [ "$UNSIGNED" = 1 ]; then
  xcodegen generate --quiet --spec project.yml || { echo "FEJL: xcodegen generate fejlede"; exit 5; }
  say "bygger uden signering (generic iOS)"
  if xcodebuild "${COMMON[@]}" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build > build/logs/build-unsigned.log 2>&1; then
    say "OK: build/DerivedData/Build/Products/Release-iphoneos/DanthermControl.app (usigneret)"; exit 0
  fi
  grep -E 'error:|BUILD FAILED' build/logs/build-unsigned.log | head -20
  echo "FEJL: bygningen fejlede (build/logs/build-unsigned.log)"; exit 5
fi

# ---------- team-id ----------
TEAM="${DT_TEAM_ID:-}"
IDENT=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 '"Apple Development' || true)
if [ -z "$TEAM" ] && [ -n "$IDENT" ]; then
  HASH=$(echo "$IDENT" | awk '{print $2}')
  security find-certificate -a -c "Apple Development" -p > "$TMP/certs.pem" 2>/dev/null || true
  awk -v d="$TMP" '/BEGIN CERTIFICATE/{n++} n{print > (d "/c" n ".pem")}' "$TMP/certs.pem"
  for f in "$TMP"/c*.pem; do
    [ -f "$f" ] || continue
    fp=$(openssl x509 -in "$f" -noout -fingerprint -sha1 2>/dev/null | sed 's/.*=//; s/://g')
    if [ "$fp" = "$HASH" ]; then
      TEAM=$(openssl x509 -in "$f" -noout -subject 2>/dev/null | sed -En 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/p')
      break
    fi
  done
fi
if [ -z "$TEAM" ]; then
  TEAM=$(defaults export com.apple.dt.Xcode - 2>/dev/null | plutil -extract IDEProvisioningTeamByIdentifier json -o - - 2>/dev/null \
    | /usr/bin/python3 -c 'import json,sys
d=json.load(sys.stdin); ts=[t for v in d.values() for t in (v if isinstance(v,list) else [v])]
print(next((t.get("teamID","") for t in ts if t.get("teamID")),""))' 2>/dev/null || true)
fi
if [ -z "$TEAM" ]; then
  echo "FEJL: Ingen Apple-konto i Xcode. Åbn Xcode → Indstillinger → Accounts → + → Apple ID, log ind, og kør scriptet igen."
  exit 3
fi
say "team: $TEAM"

# ---------- unikt, stabilt lokalt bundle-id ----------
BUNDLE_ID="${DT_BUNDLE_ID:-}"
if [ -z "$BUNDLE_ID" ]; then
  SUFFIX=$(printf '%s' "$TEAM" | shasum -a 256 | cut -c1-6)
  BUNDLE_ID="dk.danthermcontrol.app.${SUFFIX}"
  if [ ! -f .local.env ] || ! grep -q '^DT_BUNDLE_ID=' .local.env; then
    printf 'DT_BUNDLE_ID=%s\n' "$BUNDLE_ID" >> .local.env
  fi
fi
say "bundle-id: $BUNDLE_ID"

# ---------- lokal spec med bogstavelig App Group til Xcode Automatic Signing ----------
mkdir -p "$LOCAL_SPEC_DIR"
/usr/bin/python3 - "$ROOT" "$BUNDLE_ID" "$LOCAL_SPEC_DIR" "$LOCAL_PROJECT_YML" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
bundle_id = sys.argv[2]
spec_dir = pathlib.Path(sys.argv[3])
project_yml = pathlib.Path(sys.argv[4])

app_ent = (root / "DanthermControl/DanthermControl.entitlements").read_text(encoding="utf-8")
app_ent = app_ent.replace("group.dk.danthermcontrol.app", f"group.{bundle_id}")
(spec_dir / "DanthermControl.entitlements").write_text(app_ent, encoding="utf-8")

wid_ent = (root / "Widgets/DanthermWidgets.entitlements").read_text(encoding="utf-8")
wid_ent = wid_ent.replace("group.dk.danthermcontrol.app", f"group.{bundle_id}")
(spec_dir / "DanthermWidgets.entitlements").write_text(wid_ent, encoding="utf-8")

proj = (root / "project.yml").read_text(encoding="utf-8")
proj = proj.replace('APP_BUNDLE_ID: "dk.danthermcontrol.app"', f'APP_BUNDLE_ID: "{bundle_id}"')
proj = proj.replace('PRODUCT_BUNDLE_IDENTIFIER: "$(APP_BUNDLE_ID).widgets"', f'PRODUCT_BUNDLE_IDENTIFIER: "{bundle_id}.widgets"')
proj = proj.replace('PRODUCT_BUNDLE_IDENTIFIER: "$(APP_BUNDLE_ID).tests"', f'PRODUCT_BUNDLE_IDENTIFIER: "{bundle_id}.tests"')
proj = proj.replace('PRODUCT_BUNDLE_IDENTIFIER: "$(APP_BUNDLE_ID)"', f'PRODUCT_BUNDLE_IDENTIFIER: "{bundle_id}"')
proj = proj.replace("CODE_SIGN_ENTITLEMENTS: DanthermControl/DanthermControl.entitlements", "CODE_SIGN_ENTITLEMENTS: build/local-spec/DanthermControl.entitlements")
proj = proj.replace("CODE_SIGN_ENTITLEMENTS: Widgets/DanthermWidgets.entitlements", "CODE_SIGN_ENTITLEMENTS: build/local-spec/DanthermWidgets.entitlements")
project_yml.write_text(proj, encoding="utf-8")
PY
xcodegen generate --quiet --spec "$LOCAL_PROJECT_YML" || { echo "FEJL: xcodegen generate fejlede"; exit 5; }

# ---------- ryd gamle cachede provisioning-profiler uden App Group ----------
/usr/bin/python3 - "$BUNDLE_ID" <<'PY'
import pathlib, plistlib, subprocess, sys
bundle_id = sys.argv[1]
want_group = f"group.{bundle_id}"
want_ids = (f".{bundle_id}", f".{bundle_id}.widgets")
home = pathlib.Path.home()
dirs = [
    home / "Library/Developer/Xcode/UserData/Provisioning Profiles",
    home / "Library/MobileDevice/Provisioning Profiles",
]
for d in dirs:
    if not d.is_dir():
        continue
    for prof in d.glob("*.mobileprovision"):
        try:
            r = subprocess.run(["security", "cms", "-D", "-i", str(prof)], capture_output=True, check=True)
            data = plistlib.loads(r.stdout)
            ents = data.get("Entitlements") or {}
            app_id = str(ents.get("application-identifier") or "")
            if not any(app_id.endswith(suffix) for suffix in want_ids):
                continue
            groups = ents.get("com.apple.security.application-groups") or []
            if want_group not in groups:
                print(f"Fjerner forældet profil uden App Group: {prof.name} ({app_id})")
                prof.unlink(missing_ok=True)
        except Exception:
            continue
PY

# ---------- iPhone / iPad ----------
xcrun devicectl list devices --json-output "$TMP/dev.json" >/dev/null 2>&1 || true
PICK=$(/usr/bin/python3 - "$TMP/dev.json" "$DEVICE" <<'PY'
import json, sys
try: devs = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: devs = []
want = sys.argv[2].lower()
rows = []
for d in devs:
    hp, dp, cp = d.get("hardwareProperties", {}), d.get("deviceProperties", {}), d.get("connectionProperties", {})
    if hp.get("platform") not in ("iOS", "iPadOS") or hp.get("reality") == "simulated": continue
    name, udid = dp.get("name", "?"), hp.get("udid") or d.get("identifier", "")
    if want and want not in (name.lower(), udid.lower(), d.get("identifier", "").lower()): continue
    ok = cp.get("pairingState") == "paired" and cp.get("tunnelState") != "unavailable"
    rows.append((not ok, hp.get("deviceType") != "iPhone", cp.get("transportType") != "wired", name, udid,
                 cp.get("pairingState", "?"), cp.get("tunnelState", "?"), dp.get("developerModeStatus", "?")))
rows.sort()
if rows:
    r = rows[0]
    print(("OK" if not r[0] else "NO") + "\t" + r[4] + "\t" + r[3] + "\t" + "parring=%s forbindelse=%s udviklertilstand=%s" % r[5:8])
PY
)
STATE=$(echo "$PICK" | cut -f1); UDID=$(echo "$PICK" | cut -f2); NAME=$(echo "$PICK" | cut -f3); INFO=$(echo "$PICK" | cut -f4)
if [ "$STATE" != OK ]; then
  if [ -z "$PICK" ]; then
    echo "FEJL: Ingen parret iPhone/iPad fundet${DEVICE:+ ($DEVICE)}. Forbind enheden med kabel én gang, lås den op og vælg 'Stol på'."
  else
    echo "FEJL: $NAME kan ikke nås lige nu ($INFO). Enheden skal være tændt, låst op og på samme Wi-Fi som Mac'en (eller i kabel)."
  fi
  exit 2
fi
say "enhed: $NAME ($INFO)"

# ---------- byg og signér ----------
build_signed() {
  xcodebuild "${COMMON[@]}" -configuration Release -destination "platform=iOS,id=$UDID" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    DEVELOPMENT_TEAM="$TEAM" APP_BUNDLE_ID="$BUNDLE_ID" CODE_SIGN_STYLE=Automatic build > build/logs/build.log 2>&1
}
say "bygger og signerer (Release)"
OK=1
build_signed || OK=0
# Nogle Apple-konti (især gratis) får ikke App Group med i profilen. Appen og widgets deler
# alligevel login og adresser gennem nøgleringen, så byg så uden App Group.
if [ "$OK" = 0 ] && grep -q 'com.apple.security.application-groups' build/logs/build.log; then
  say "profilen har ikke App Group – bygger igen uden (deling sker gennem nøgleringen)"
  for ent in "$LOCAL_SPEC_DIR"/*.entitlements; do
    /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.application-groups' "$ent" || true
  done
  OK=1
  build_signed || OK=0
fi
if [ "$OK" = 0 ]; then
  grep -E 'error:|BUILD FAILED' build/logs/build.log | sed -E 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+/<konto>/g' | head -20
  echo "FEJL: bygning/signering fejlede (build/logs/build.log)"; exit 5
fi
APP="build/DerivedData/Build/Products/Release-iphoneos/DanthermControl.app"
say "tjekker delte rettigheder i signaturen"
for target in "$APP" "$APP/PlugIns/DanthermWidgets.appex"; do
  if [ -e "$target" ]; then
    echo "--- $(basename "$target") ---"
    codesign -d --entitlements - --xml "$target" 2>/dev/null | plutil -p - 2>/dev/null | grep -A4 -E 'application-groups|keychain-access-groups|application-identifier' || echo "  (ingen delte rettigheder fundet i codesign)"
    if [ -f "$target/embedded.mobileprovision" ]; then
      echo "-- embedded.mobileprovision --"
      security cms -D -i "$target/embedded.mobileprovision" 2>/dev/null | plutil -extract Entitlements xml1 -o - - 2>/dev/null | plutil -p - 2>/dev/null | grep -A4 -E 'application-groups|keychain-access-groups|application-identifier' || echo "  (ingen delte rettigheder fundet i profil)"
    fi
  fi
done
rm -rf build/ipa && mkdir -p build/ipa/Payload && ditto "$APP" build/ipa/Payload/DanthermControl.app && (cd build/ipa && zip -qry ../DanthermControl.ipa Payload) && rm -rf build/ipa
EXP=$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || echo "?")
say "signeret: $APP (profil udløber $EXP) · build/DanthermControl.ipa"

[ "$INSTALL" = 1 ] || exit 0

# ---------- installér ----------
say "installerer på $NAME"
if ! xcrun devicectl device install app --device "$UDID" "$APP" > build/logs/install.log 2>&1; then
  grep -iE 'error|fejl|locked|trust|developer mode' build/logs/install.log | head -8
  echo "FEJL: installationen fejlede (build/logs/install.log). Er enheden låst op, og er Udviklertilstand slået til?"
  exit 6
fi
printf '%s\t%s\t%s\n' "$(date '+%Y-%m-%d %H:%M')" "$NAME" "$EXP" >> build/installs.tsv
say "OK: Dantherm Control installeret på $NAME – virker til $EXP"
