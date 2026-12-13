#!/bin/sh
# Tests scripts/hotspot.sh against fake nmcli and qrencode commands: no
# NetworkManager, no radio. The fakes keep their state in files under $T.
here=$(cd "$(dirname "$0")/../.." && pwd)
script=$here/scripts/hotspot.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export T
export HOTSPOT_READY_TRIES=2
export HOME="$T/user"; unset XDG_CACHE_HOME
mkdir -p "$T/bin" "$T/empty" "$T/user/.cache"
fails=0
trap '' PIPE   # as under git hooks and some process launchers

cat > "$T/bin/nmcli" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$T/argv"
show() { [ -f "$T/profile" ] || { echo "Error: no such connection profile." >&2; exit 10; }; cat "$1" 2>/dev/null; exit 0; }
case "$*" in
    *"WIFI-PROPERTIES.AP device show wlan0"*) cat "$T/ap" ;;
    *"GENERAL.STATE device show wlan0"*) cat "$T/devstate" ;;
    *"connection add "*) printf '802-11-wireless\nap\n' > "$T/profile" ;;
    *"connection edit id quill-hotspot"*)
        cat > "$T/stdin"
        # Like the real one: every line typed is kept in a history file.
        [ -d "${XDG_CACHE_HOME:-$HOME/.cache}" ] && cat "$T/stdin" >> "${XDG_CACHE_HOME:-$HOME/.cache}/nmcli-history"
        [ -f "$T/edit-broken" ] || sed -n 's/^set 802-11-wireless-security.psk //p' "$T/stdin" > "$T/psk" ;;
    *"-f TYPE,STATE,NAME connection show --active"*) cat "$T/actives" 2>/dev/null ;;
    *"connection.type,802-11-wireless.mode connection show id quill-hotspot"*) show "$T/profile" ;;
    *"802-11-wireless-security.psk connection show id quill-hotspot"*) show "$T/psk" ;;
    *"GENERAL.STATE connection show id quill-hotspot"*) show "$T/constate" ;;
    *"connection up id quill-hotspot"*)
        [ -f "$T/up-slow" ] && { touch "$T/up-began"; sleep 1; }
        touch "$T/up-finished"
        exit "$(cat "$T/up-exit")" ;;
    *"connection down id quill-hotspot"*) exit "$(cat "$T/down-exit")" ;;
    *"connection delete id quill-hotspot"*) rm -f "$T/profile" "$T/psk" ;;
    *) echo "fake nmcli: unexpected: $*" >&2; exit 99 ;;
esac
FAKE
cat > "$T/bin/qrencode" <<'FAKE'
#!/bin/sh
printf 'args[%s] stdin[%s]' "$*" "$(cat)"
FAKE
chmod +x "$T/bin/nmcli" "$T/bin/qrencode"

reset() {
    rm -f "$T/profile" "$T/psk" "$T/stdin" "$T/constate" "$T/edit-broken" "$T"/up-* "$T/actives"
    : > "$T/argv"
    echo yes > "$T/ap"
    echo "30 (disconnected)" > "$T/devstate"
    echo 0 > "$T/up-exit"
    echo 0 > "$T/down-exit"
}
run() { out=$(PATH="$T/bin:$PATH" sh "$script" "$@" 2>"$T/err"); code=$?; }
profile() { printf '%s\n' "$@" > "$T/profile"; }
is() { [ "$2" = "$3" ] || { echo "FAIL: $1: expected '$3', got '$2'"; fails=$((fails + 1)); }; }
has() { grep -qF -- "$2" "$T/argv" || { echo "FAIL: $1: nmcli never got '$2'"; fails=$((fails + 1)); }; }
hasnt() { ! grep -qF -- "$2" "$T/argv" || { echo "FAIL: $1: nmcli got '$2'"; fails=$((fails + 1)); }; }

t="first start creates the profile"; reset
run start quill-hotspot wlan0
is "$t" "$code" 0
for arg in "connection add type wifi" "con-name quill-hotspot" "ssid quill-hotspot" \
    "connection.permissions user:$(id -un)" "autoconnect no" \
    "802-11-wireless.mode ap" "802-11-wireless.band bg" \
    "802-11-wireless-security.key-mgmt wpa-psk" "802-11-wireless-security.proto rsn" \
    "ipv4.method shared" "ipv6.method disabled" \
    "connection up id quill-hotspot ifname wlan0"; do
    has "$t" "$arg"
done

t="password is random, readable and never on a command line"
pw=$(cat "$T/psk" 2>/dev/null)
is "$t (format)" "$(printf '%s\n' "$pw" | grep -cE '^[A-HJ-NP-Za-km-z2-9]{12}$')" 1
if [ -n "$pw" ]; then hasnt "$t" "$pw"; fi
is "$t (output)" "$out$(cat "$T/err")" ""
is "$t (nmcli history)" "$(cat "$HOME/.cache/nmcli-history" 2>/dev/null)" ""
run password quill-hotspot
is "$t (password)" "$out" "$pw"
reset; run start quill-hotspot wlan0
is "$t (differs)" "$([ "$(cat "$T/psk" 2>/dev/null)" != "$pw" ] && echo yes)" yes

t="later starts reuse the profile"; reset
profile 802-11-wireless ap; echo oldpassword > "$T/psk"
run start quill-hotspot wlan0
is "$t" "$code" 0
hasnt "$t" "connection add"; hasnt "$t" "connection edit"
has "$t" "connection up id quill-hotspot"
is "$t (password)" "$(cat "$T/psk")" oldpassword

t="a profile left without a password gets one"; reset
profile 802-11-wireless ap
run start quill-hotspot wlan0
is "$t" "$code" 0
hasnt "$t" "connection add"
is "$t (password)" "$(grep -cE '^.{12}$' "$T/psk" 2>/dev/null)" 1

for kind in "802-11-wireless infrastructure" "802-3-ethernet" "802-11-wireless ap 802-11-wireless ap"; do
    t="name taken ($kind)"; reset
    # shellcheck disable=SC2086 # one profile line per word
    profile $kind
    run start quill-hotspot wlan0
    is "$t" "$code" 20
    for verb in add edit up delete; do hasnt "$t" "connection $verb"; done
done

t="password that isn't stored"; reset
touch "$T/edit-broken"
run start quill-hotspot wlan0
is "$t" "$code" 22
has "$t" "connection delete id quill-hotspot"
hasnt "$t" "connection up"

t="adapter never ready"; reset
echo "20 (unavailable)" > "$T/devstate"
run start quill-hotspot wlan0
is "$t" "$code" 21
hasnt "$t" "connection up"

t="activation failure is reported"; reset
echo 4 > "$T/up-exit"
run start quill-hotspot wlan0
is "$t" "$code" 4

t="cancelling a start takes nmcli down with it"; reset
profile 802-11-wireless ap; echo oldpassword > "$T/psk"; touch "$T/up-slow"
PATH="$T/bin:$PATH" sh "$script" start quill-hotspot wlan0 & pid=$!
tries=40
while [ ! -f "$T/up-began" ] && [ "$tries" -gt 0 ]; do sleep 0.05; tries=$((tries - 1)); done
kill "$pid"; wait "$pid"; code=$?
is "$t (exit)" "$code" 143
sleep 1.2
is "$t" "$([ -f "$T/up-finished" ] && echo finished)" ""

t="stop"; reset
profile 802-11-wireless ap
run stop quill-hotspot; is "$t" "$code" 0
has "$t" "connection down id quill-hotspot"
echo 10 > "$T/down-exit"; run stop quill-hotspot; is "$t (not running)" "$code" 0
echo 1 > "$T/down-exit"; run stop quill-hotspot; is "$t (failure)" "$code" 1

t="active"; reset
run active quill-hotspot; is "$t (missing)" "$out/$code" "no/0"
profile 802-11-wireless ap
run active quill-hotspot; is "$t (down)" "$out/$code" "no/0"
echo activating > "$T/constate"
run active quill-hotspot; is "$t (activating)" "$out/$code" "no/0"
echo activated > "$T/constate"
run active quill-hotspot; is "$t (up)" "$out/$code" "yes/0"
profile 802-11-wireless infrastructure
run active quill-hotspot; is "$t (not a hotspot)" "$out/$code" "no/0"
profile 802-11-wireless ap; echo deactivating > "$T/constate"
printf '%s\n' "802-3-ethernet:activated:Wired" "802-11-wireless:deactivating:quill-hotspot" > "$T/actives"
run active quill-hotspot; is "$t (going down)" "$out/$code" "no/0"
for state in unknown activating activated; do
    printf '%s\n' "802-11-wireless:$state:Home: 5G" "802-11-wireless:deactivating:quill-hotspot" > "$T/actives"
    run active quill-hotspot; is "$t (another network $state)" "$out/$code" "other/0"
done
echo "802-11-wireless:deactivating:Home" > "$T/actives"
run active quill-hotspot; is "$t (another network leaving)" "$out/$code" "no/0"

t="supported"; reset
run supported wlan0; is "$t (yes)" "$code" 0
echo no > "$T/ap"; run supported wlan0; is "$t (no)" "$code" 1

t="qr"
out=$(printf 'WIFI:x' | PATH="$T/bin:$PATH" sh "$script" qr)
is "$t" "$out" "args[-t ASCII -m 0 -l M] stdin[WIFI:x]"
sh=$(command -v sh)
out=$(printf 'WIFI:x' | PATH="$T/empty" "$sh" "$script" qr 2>/dev/null); code=$?
is "$t (no qrencode)" "$out/$code" "/127"

t="unknown command"
run bogus; is "$t" "$code" 2

if [ "$fails" -eq 0 ]; then echo "hotspot.sh: all passed"; else echo "hotspot.sh: $fails failed"; exit 1; fi
