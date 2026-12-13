#!/bin/bash
# cod-diagnose.sh - run on the RELAY as root, while the game is being tried.
#   sudo bash cod-diagnose.sh <client-ip> [seconds]
# Records which names the client asks for, says which of them go through the
# service and which go direct, and for the direct ones asks over HTTPS from
# this (Iranian) machine - a 403 or a dead connection on a Call of Duty name
# is only a block if the same name answers differently through the service
# (a bare 403 can be an ordinary answer). 000 on both = not an https name.
# What ends in "DOWNLOAD FAILED / HILLCAT".
CLIENT="${1:?usage: cod-diagnose.sh <client-ip> [seconds]}"
SECS="${2:-90}"
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
command -v tcpdump >/dev/null || apt-get install -y tcpdump >/dev/null 2>&1
PCAP=/root/cod-diag.pcap
echo "installed version : $(head -1 /var/lib/smart-dns/version 2>/dev/null || echo unknown)"
ROUTED_IP="$(dig +short +time=3 @127.0.0.1 rex-gvs.prod.demonware.net A | head -1)"
echo "routed answer     : $ROUTED_IP   (a routed name must answer this)"
for n in objectstore-publishers-rex.prod.demonware.net \
         objectstore-publishers-content-in-cloud-media-prod-rex.egcp.demonware.net; do
    a="$(dig +short +time=3 @127.0.0.1 "$n" A | head -1)"
    if [ "$a" = "$ROUTED_IP" ]; then echo "  OK    $n is routed"
    else echo "  WRONG $n answers $a - the new installer is not on this relay yet"; fi
done
echo
echo ">>> NOW open the game and let it fail. Recording $SECS s ..."
rm -f "$PCAP"
# The service empties /run/smartdns-usage every few minutes, so what is wanted is
# copied out while it is being written, not read afterwards.
USAGE=/root/usage-diag.txt
: > "$USAGE"
tail -F /run/smartdns-usage 2>/dev/null | grep --line-buffered "^$CLIENT " >> "$USAGE" &
TAILPID=$!
timeout "$SECS" tcpdump -ni any -s0 "udp port 53 and src host $CLIENT" -w "$PCAP" >/dev/null 2>&1
sleep 12; pkill -P $$ -f "tail -F /run/smartdns-usage" 2>/dev/null; kill $TAILPID 2>/dev/null
echo
echo "names the client asked for, and where each one goes:"
tcpdump -nr "$PCAP" 2>/dev/null | sed -nE 's/.* (A|AAAA)\? ([^ ]+) .*/\2/p' \
  | sed 's/\.$//' | sort -u | while read -r n; do
    a="$(dig +short +time=3 @127.0.0.1 "$n" A | tail -1)"
    if [ "$a" = "$ROUTED_IP" ]; then printf '  routed  %s\n' "$n"; continue; fi
    case "$n" in
      *activision*|*callofduty*|*demonware*|*blizzard*|*battle.net*|*cod*|*akamai*|*cdn*|*gaming-sdk*|*infinityward*|*treyarch*|*sledgehammer*)
        code="$(curl -s -o /dev/null -m 8 -w '%{http_code}' "https://$n/" 2>/dev/null)"
        via="$(curl -s -o /dev/null -m 8 --resolve "$n:443:$ROUTED_IP" -w '%{http_code}' "https://$n/" 2>/dev/null)"
        printf '  DIRECT  %-62s direct: %s   through the service: %s\n' "$n" "$code" "$via" ;;
      *) printf '  direct  %s\n' "$n" ;;
    esac
  done
echo
echo "this client's connections through the service (recorded while it ran, last 40):"
tail -40 "$USAGE"
