#!/bin/sh
# quill's Wi-Fi hotspot: one saved NetworkManager profile, driven by nmcli.
#
#   hotspot.sh supported IFACE    exit 0 if the adapter can be an access point
#   hotspot.sh active NAME        prints yes, other (the adapter is on, or joining,
#                                 another network) or no
#   hotspot.sh start NAME IFACE   creates the profile on first use
#   hotspot.sh stop NAME          also succeeds when it isn't running
#   hotspot.sh password NAME      prints the password
#   hotspot.sh qr                 stdin text -> QR code as ASCII (needs qrencode)
#
# The password never goes on a command line: it reaches nmcli on stdin. The
# profile is private to the user, which NetworkManager allows without asking
# for authentication; `nmcli device wifi hotspot` would create a shared one.
#
# `start` exits 20 when the name belongs to another profile, 21 when the
# adapter doesn't become ready, 22 when the profile can't be set up, and
# otherwise with nmcli's own code.
set -u
export LC_ALL=C

profile_kind() {   # own | missing | taken
    kind=$(nmcli -g connection.type,802-11-wireless.mode connection show id "$1" 2>/dev/null)
    case $?:$kind in
        "0:802-11-wireless
ap") echo own ;;
        10:*) echo missing ;;
        *) echo taken ;;
    esac
}

read_password() { nmcli -s -e no -g 802-11-wireless-security.psk connection show id "$1"; }

# `connection edit` saves every line it reads, the password too, to a history
# file in the cache directory: give it none. It can also exit 0 after an error,
# so read the password back.
set_password() {
    # A fixed amount of randomness (about 110 usable characters), read to the
    # end: cutting tr short makes it complain where SIGPIPE is ignored.
    pw=$(head -c 512 /dev/urandom | tr -dc 'A-HJ-NP-Za-km-z2-9' | cut -c 1-12)
    printf 'set 802-11-wireless-security.psk %s\nsave persistent\nquit\n' "$pw" |
        XDG_CACHE_HOME=/dev/null nmcli connection edit id "$1" >/dev/null 2>&1
    [ "$(read_password "$1" 2>/dev/null)" = "$pw" ]
}

create() {
    nmcli connection add type wifi con-name "$1" ifname '*' ssid "$1" \
        autoconnect no connection.permissions "user:$(id -un)" \
        802-11-wireless.mode ap 802-11-wireless.band bg \
        802-11-wireless-security.key-mgmt wpa-psk \
        802-11-wireless-security.proto rsn \
        802-11-wireless-security.pairwise ccmp \
        802-11-wireless-security.group ccmp \
        ipv4.method shared ipv6.method disabled >/dev/null || return 1
    set_password "$1" && return 0
    nmcli connection delete id "$1" >/dev/null 2>&1
    return 1
}

# After the radio is switched on the adapter stays "unavailable" (20) for a
# moment; from 30 (disconnected) up it can be activated.
wait_ready() {
    tries=${HOTSPOT_READY_TRIES:-40}
    while [ "$tries" -gt 0 ]; do
        state=$(nmcli -g GENERAL.STATE device show "$1" 2>/dev/null)
        state=${state%% *}
        [ "${state:-0}" -ge 30 ] 2>/dev/null && return 0
        tries=$((tries - 1))
        sleep 0.25
    done
    return 1
}

start() {
    wait_ready "$2" || return 21
    case $(profile_kind "$1") in
        missing) create "$1" || return 22 ;;
        own) [ -n "$(read_password "$1" 2>/dev/null)" ] || set_password "$1" || return 22 ;;
        *) return 20 ;;
    esac
    # In the background so that cancelling (SIGTERM) also ends nmcli: left
    # alone, it could still bring the hotspot up after the stop that follows.
    nmcli --wait 20 connection up id "$1" ifname "$2" >/dev/null &
    up=$!
    trap 'kill "$up" 2>/dev/null; exit 143' TERM
    wait "$up"
}

stop() {
    nmcli --wait 20 connection down id "$1" >/dev/null 2>&1
    code=$?
    [ "$code" -eq 10 ] && return 0   # not running
    return "$code"
}

active() {
    [ "$(profile_kind "$1")" = own ] &&
        [ "$(nmcli -g GENERAL.STATE connection show id "$1" 2>/dev/null)" = activated ] &&
        echo yes && return
    # A network being joined is listed before the hotspot has finished leaving.
    nmcli -t -e no -f TYPE,STATE,NAME connection show --active 2>/dev/null | {
        while IFS=: read -r type state name; do
            case $type:$state in
                802-11-wireless:deactivat*) ;;
                802-11-wireless:*) [ "$name" = "$1" ] || { echo other; exit; } ;;
            esac
        done
        echo no
    }
}

case "${1:-}:$#" in
    supported:2) [ "$(nmcli -g WIFI-PROPERTIES.AP device show "$2" 2>/dev/null)" = yes ] ;;
    active:2) active "$2" ;;
    start:3) start "$2" "$3" ;;
    stop:2) stop "$2" ;;
    password:2) read_password "$2" ;;
    qr:1) command -v qrencode >/dev/null || exit 127; exec qrencode -t ASCII -m 0 -l M ;;
    *) echo "usage: hotspot.sh supported|active|start|stop|password|qr ..." >&2; exit 2 ;;
esac
