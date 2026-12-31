#!/bin/bash
# Checks that Cadence can update itself, and that it refuses what it should.
#
#   scripts/check_update.sh installer
#   scripts/check_update.sh app SCREENSHOTS
#
# Both build variants of Cadence, signed with two throwaway certificates.
# "installer" runs UpdateInstallerTests with them, which takes seconds. "app" starts
# the real app, lets it find a newer version on a stand-in for GitHub and waits until
# it has replaced and restarted itself. That takes minutes, because Cadence waits
# until nobody has been using it for a while.
#
# For build servers only: "app" makes this Mac trust a certificate and sends the
# addresses of GitHub and of the website to this Mac. It never touches /Applications.
set -euo pipefail
fail() { echo "error: $*" >&2; exit 1; }
[[ "${CI:-}" == true ]] || fail "this changes network settings, so it only runs on a build server"
data="$HOME/Library/Application Support/Cadence"
[[ ! -e "$data" ]] || fail "Cadence has been used on this Mac"
part="${1:-}"
[[ "$part" == installer || ("$part" == app && -d "${2:-}") ]] || fail "say installer, or app and a folder"
screenshots="${2:-}"
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
keychain="$work/test.keychain-db"
server=""
clean_up() {
    if [[ $? -ne 0 ]]; then
        echo "What Cadence noted about updates:"
        log show --last 15m --style compact --predicate 'subsystem == "io.github.koryei.cadence"' | tail -60 || true
    fi
    pkill -x Cadence || true
    [[ -z "$server" ]] || sudo kill "$server" 2>/dev/null || true
    if [[ -e "$work/hosts" ]]; then sudo cp "$work/hosts" /etc/hosts; fi
    security delete-keychain "$keychain" 2>/dev/null || true
    rm -rf "$work" "$data"
}
trap clean_up EXIT

# --- Throwaway certificates -----------------------------------------------------
# Both have the same name, as a forged one would. Neither is the real one.

security create-keychain -p test "$keychain"
security unlock-keychain -p test "$keychain"
make_signer() {
    CADENCE_SIGNING="$work/$1" scripts/make_certificate.sh >/dev/null
    security import "$work/$1/cadence-signing.p12" -k "$keychain" \
        -P "$(cat "$work/$1/password")" -T /usr/bin/codesign >/dev/null
    /usr/bin/openssl x509 -in "$work/$1/certificate.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g'
}
ours="$(make_signer ours)"
theirs="$(make_signer theirs)"
[[ "$ours" != "$theirs" ]] || fail "the two certificates are the same"
security set-key-partition-list -S apple-tool:,apple: -s -k test "$keychain" >/dev/null
# codesign only finds certificates in keychains on this list. Deleting the keychain at
# the end also takes it off the list.
known=()
while IFS= read -r line; do known+=("$(xargs <<<"$line")"); done < <(security list-keychains -d user)
security list-keychains -d user -s "$keychain" "${known[@]}"
security find-identity "$keychain"

# --- Variants of the app --------------------------------------------------------

apps="$work/apps"
mkdir "$apps"
# Stands in for the speech engine, which these checks do not need.
echo 'int main(void) { return 0; }' | clang -arch arm64 -x c - -o "$work/engine"
scripts/build_app.sh --engine "$work/engine" --version 1.0.0 --output "$work/built" \
    --sign "$ours" --keychain "$keychain"
mv "$work/built/Cadence.app" "$apps/installed.app"

variant() { # NAME VERSION SIGNER [LOWEST MACOS]
    local app="$apps/$1.app" info="$apps/$1.app/Contents/Info.plist"
    ditto "$apps/installed.app" "$app"
    plutil -replace CFBundleShortVersionString -string "$2" "$info"
    plutil -replace CFBundleVersion -string "$2" "$info"
    [[ -z "${4:-}" ]] || plutil -replace LSMinimumSystemVersion -string "$4" "$info"
    local signing=(--force --sign "$3" --options runtime --keychain "$keychain")
    codesign "${signing[@]}" "$app/Contents/Helpers/whisper_blood"
    codesign "${signing[@]}" --entitlements packaging/Cadence.entitlements "$app"
}
variant newer 2.0.0 "$ours"
variant older 0.9.0 "$ours"
variant future 2.0.0 "$ours" 99.0
variant stranger 2.0.0 "$theirs"
variant adhoc 2.0.0 -

if [[ "$part" == installer ]]; then
    CADENCE_UPDATE_FIXTURES="$apps" swift test --filter UpdateInstallerTests 2>&1 | tee "$work/tests.log"
    # The tests skip themselves without the apps, which must not pass for a success.
    grep -q 'aNewerVersionTakesThePlaceOfTheOldOne.* passed' "$work/tests.log" || fail "the tests did not run"
    exit
fi

# --- A stand-in for GitHub ------------------------------------------------------

release="koryei/Cadence/releases/download/v2.0.0"
manifest="koryei/Cadence/refs/heads/main/updates"
mkdir -p "$work/site/$release" "$work/site/$manifest" "$work/image"
ditto "$apps/newer.app" "$work/image/Cadence.app"
hdiutil create -quiet -volname Cadence -srcfolder "$work/image" -format ULFO \
    "$work/site/$release/Cadence-2.0.0.dmg"
checksum="$(shasum -a 256 "$work/site/$release/Cadence-2.0.0.dmg" | cut -d' ' -f1)"
printf '{ "version": "2.0.0", "url": "https://github.com/%s/Cadence-2.0.0.dmg", "sha256": "%s" }\n' \
    "$release" "$checksum" > "$work/site/$manifest/latest.json"

cat > "$work/site.cnf" <<'TEXT'
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = Cadence update test
[usage]
subjectAltName = DNS:raw.githubusercontent.com, DNS:github.com, DNS:release-assets.githubusercontent.com, DNS:cadence.aarav.wtf
extendedKeyUsage = serverAuth
basicConstraints = critical, CA:true
TEXT
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 2 -config "$work/site.cnf" \
    -keyout "$work/site.key" -out "$work/site.pem" 2>/dev/null
# Stays trusted, because macOS asks for a password on screen to undo this. The build
# server is thrown away afterwards, and clean_up deletes the only copy of the key.
sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$work/site.pem"

# Sends downloads on to another host, as GitHub does, and notes every request with its
# headers, which include the host that was asked.
cat > "$work/server.py" <<'TEXT'
import functools, http.server, socket, ssl, sys
work = sys.argv[1]

class Site(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
        with open(work + "/requests.log", "a") as log:
            log.write(f"GET {self.path} {dict(self.headers.items())}\n")
        if self.headers["Host"] == "github.com":
            self.send_response(302)
            self.send_header("Location", "https://release-assets.githubusercontent.com" + self.path)
            self.send_header("Set-Cookie", "visitor=1")
            self.end_headers()
        else:
            super().do_GET()

class Server(http.server.ThreadingHTTPServer):
    address_family = socket.AF_INET6

server = Server(("::", 443), functools.partial(Site, directory=work + "/site"))
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(work + "/site.pem", work + "/site.key")
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
TEXT
touch "$work/requests.log"
sudo python3 -I "$work/server.py" "$work" 2> "$work/server.log" &
server=$!
cp /etc/hosts "$work/hosts"
# The website is here too, so that a request to it would be noticed.
names="raw.githubusercontent.com github.com release-assets.githubusercontent.com cadence.aarav.wtf"
printf '\n127.0.0.1 %s\n::1 %s\n' "$names" "$names" | sudo tee -a /etc/hosts >/dev/null
sudo dscacheutil -flushcache
for _ in $(seq 20); do
    curl -fsS "https://raw.githubusercontent.com/$manifest/latest.json" >/dev/null 2>&1 && break
    sleep 0.5
done
curl -fsS "https://raw.githubusercontent.com/$manifest/latest.json" || { cat "$work/server.log"; fail "the stand-in site does not answer"; }
: > "$work/requests.log"

# --- The real app updates itself ------------------------------------------------

folder="$work/Some Apps"
app="$folder/Cadence.app"
mkdir "$folder"
ditto "$apps/installed.app" "$app"
version() { plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"; }
close_window() {
    osascript -e 'tell application "System Events" to tell process "Cadence" to click button 1 of window 1' >/dev/null
}

open -n "$app"
sleep 5
old="$(pgrep -x Cadence)" || fail "Cadence is not running"
echo "Waiting for version $(version) to update itself"
# With a window open it must wait, so leave it open for longer than the first look.
sleep 75
grep -q "Cadence-2.0.0.dmg" "$work/requests.log" || { cat "$work/requests.log"; fail "it did not look for a new version"; }
[[ "$(version)" == 1.0.0 ]] || fail "it replaced itself with a window open"
kill -0 "$old" || fail "it closed with a window open"
close_window || fail "this Mac does not let scripts close windows"

# It looks again after five minutes. Longer than that means that it is stuck.
for _ in $(seq 400); do
    if [[ "$(version)" == 2.0.0 ]] && ! kill -0 "$old" 2>/dev/null; then break; fi
    sleep 1
done
[[ "$(version)" == 2.0.0 ]] || fail "it did not install the new version"
sleep 5
new="$(pgrep -x Cadence)" || fail "the new version is not running"
[[ "$(wc -l <<<"$new")" -eq 1 && "$new" != "$old" ]] || fail "the wrong copies are running: $new"
screencapture -x "$screenshots/after-update.png" || true
# Cadence is in the Dock only while one of its windows is open.
[[ "$(lsappinfo info -only ApplicationType "$new")" != *Foreground* ]] || fail "the new version opened a window"
codesign --verify --strict --deep "$app"
[[ "$(ls -A "$folder")" == Cadence.app ]] || fail "files were left behind: $(ls -A "$folder")"
echo "Everything that was sent:"
cat "$work/requests.log"
grep -q "release-assets.githubusercontent.com" "$work/requests.log" || fail "the download was not redirected"
! grep -q "cadence.aarav.wtf" "$work/requests.log" || fail "it asked the website, which updates must not need"
! grep -qi "cookie" "$work/requests.log" || fail "it sent a cookie"
! grep -qv "'User-Agent': 'downloader'" "$work/requests.log" || fail "a request names the app"
footprint "$new" | grep -i 'phys_footprint:'

# --- Switched off means no network at all ----------------------------------------

quit() {
    osascript -e 'tell application id "io.github.koryei.cadence" to quit' || true
    for _ in $(seq 20); do pgrep -x Cadence >/dev/null || return 0; sleep 0.5; done
    fail "Cadence did not quit"
}
quit
echo '{ "updatesAutomatically": false }' > "$data/settings.json"
: > "$work/requests.log"
open -n "$app"
# First a program that does use the network, to know that this way of looking works.
nc -l 127.0.0.1 48123 & listener=$!
sleep 1
[[ -n "$(lsof -nP -a -i -p "$listener")" ]] || fail "connections cannot be seen on this Mac"
kill "$listener"
# Longer than the first look would take. Asks macOS every second for connections to any
# address, because the stand-in would only notice those to the names above.
sleep 2
new="$(pgrep -x Cadence)" || fail "Cadence is not running"
for _ in $(seq 75); do
    connections="$(lsof -nP -a -i -p "$new" || true)"
    [[ -z "$connections" ]] || fail "it used the network although updates are off: $connections"
    sleep 1
done
kill -0 "$new" || fail "Cadence is not running"
[[ ! -s "$work/requests.log" ]] || { cat "$work/requests.log"; fail "it used the network although updates are off"; }
quit
echo "Cadence updates itself"
