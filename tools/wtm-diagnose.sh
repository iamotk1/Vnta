#!/bin/bash
# wtm-diagnose.sh - War Thunder Mobile through the service.
# Run on the RELAY as root, then open the game and let it sit on the loading
# screen until it gives up:
#   sudo bash wtm-diagnose.sh <client-ip> [seconds] [extra-name-regex]
# It shows three things, because loading can stall on any of them:
#   1. every name the phone asked for, and whether it goes through the
#      service or direct; direct names that look like the game's are asked
#      over HTTPS from here (403 / 000 on one of those is a blocked name);
#   2. every port the phone used towards the service's address other than
#      443, 80 and 53 - a game that loads over some other port is silently
#      dropped if the service does not forward it;
#   3. what actually went through the service for this phone.
CLIENT="${1:?usage: wtm-diagnose.sh <client-ip> [seconds] [extra-name-regex]}"
SECS="${2:-300}"
EXTRA="${3:-}"
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
command -v tcpdump >/dev/null || apt-get install -y tcpdump >/dev/null 2>&1
PCAP=/root/wtm-diag.pcap
LOOKS='gaijin|warthunder|gjn|gjcdn|wtm|cdn|akamai|cloudfront|fastly|edgekey|edgesuite|appsflyer|adjust|unity|firebase|crashlytics'
[ -n "$EXTRA" ] && LOOKS="$LOOKS|$EXTRA"
echo "installed version : $(head -1 /var/lib/smart-dns/version 2>/dev/null || echo unknown)"
ROUTED_IP="$(dig +short +time=3 @127.0.0.1 gaijin.net A | head -1)"
echo "routed answer     : ${ROUTED_IP:-NONE}   (gaijin.net must answer the service's address)"
[ -n "$ROUTED_IP" ] || echo "  WARNING gaijin.net is not routed on this resolver"
echo
echo ">>> NOW open War Thunder Mobile and wait on the loading screen. Recording $SECS s ..."
rm -f "$PCAP"
# The service empties /run/smartdns-usage every few minutes, so what is wanted is
# copied out while it is being written, not read afterwards.
USAGE=/root/usage-diag.txt
: > "$USAGE"
tail -F /run/smartdns-usage 2>/dev/null | grep --line-buffered "^$CLIENT " >> "$USAGE" &
TAILPID=$!
timeout "$SECS" tcpdump -ni any -s0 "host $CLIENT" -w "$PCAP" >/dev/null 2>&1
sleep 12; pkill -P $$ -f "tail -F /run/smartdns-usage" 2>/dev/null; kill $TAILPID 2>/dev/null
echo
echo "1) names the phone asked for:"
tcpdump -nr "$PCAP" "udp port 53" 2>/dev/null | sed -nE 's/.* (A|AAAA)\? ([^ ]+) .*/\2/p' \
  | sed 's/\.$//' | sort -u | while read -r n; do
    a="$(dig +short +time=3 @127.0.0.1 "$n" A | tail -1)"
    if [ -n "$ROUTED_IP" ] && [ "$a" = "$ROUTED_IP" ]; then printf '  routed  %s\n' "$n"; continue; fi
    if echo "$n" | grep -qiE "$LOOKS"; then
        code="$(curl -s -o /dev/null -m 8 -w '%{http_code}' "https://$n/" 2>/dev/null)"
        printf '  DIRECT  %-60s HTTPS from here: %s\n' "$n" "$code"
    else printf '  direct  %s\n' "$n"; fi
  done
echo
echo "2) ports the phone used towards this machine, other than 443 / 80 / 53:"
tcpdump -nnr "$PCAP" "not port 443 and not port 80 and not port 53" 2>/dev/null \
  | awk -v c="$CLIENT" '{for(i=1;i<=NF;i++) if($i==">"){s=$(i-1);d=$(i+1);break}
        sub(/:$/,"",d); if (s !~ "^" c "\\.") next
        n=split(d,x,"."); cnt[x[n]]++}
      END{for(p in cnt) printf "  port %-6s %d packets from the phone\n", p, cnt[p]}' | sort -k2 -n
echo "  (nothing listed = the game uses only 443/80 here)"
echo
echo "3) this phone's connections through the service (recorded while it ran, last 60):"
tail -60 "$USAGE"
