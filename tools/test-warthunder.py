#!/usr/bin/env python3
"""War Thunder Mobile through the service.

It updates and passes the version check, then stops on the loading screen:
that is the game leaving 443 for the mgate-wtm gateways, on 8443, 20011 and
7853 - ports the relay does not carry, so the SYNs go into a void. Like
Enlisted's mgate-jupiter, those names stay direct while the rest of
warthunder.com and gaijin.net (profile, cloud, currency, configs: all 443)
stays routed.
"""
import json
import os
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
fails = []


def check(label, cond, detail=""):
    print(("  ok   " if cond else "  FAIL ") + label +
          ((" - " + str(detail)[:400]) if detail and not cond else ""))
    if not cond:
        fails.append(label)


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as fh:
        return fh.read()


GATES = ["mgate-wtm-01.warthunder.com", "mgate-wtm-02.warthunder.com",
         "mgate-wtm-03.warthunder.com", "mgate-wtm-fallback-01.warthunder.com"]
ROUTED_HTTPS = ["gaijin.net", "warthunder.com"]

domains = {l.strip() for l in read("domains/domains.txt").split("\n") if l.strip()}
bypass_conf = read("common/bypass.conf")
cat = json.loads(read("domains/services.json"))["services"]
byp = next(s for s in cat if s["key"] == "bypass")
grp = next((g for g in byp["groups"] if g["key"] == "wtm"), None)

print("the gateways stay direct")
for n in GATES:
    check(n + " is never hijacked on the main resolver",
          ("server=/%s/#" % n) in bypass_conf)
check("the catalogue has a bypass group for them", grp is not None)
check("and it names exactly the four gateways",
      grp is not None and sorted(grp["domains"]) == sorted(GATES),
      str(grp and grp["domains"]))
check("it is opt-in and says why", grp is not None and grp.get("opt_in") is True and bool(grp.get("note")))

print("the rest of the game stays routed")
for d in ROUTED_HTTPS:
    check(d + " is still routed", d in domains)
check("the gateways are not in the routed list themselves",
      not any(n in domains for n in GATES))
check("and the longer name is what wins over the routed parent",
      all(n.endswith(".warthunder.com") for n in GATES) and "warthunder.com" in domains)

print()
if fails:
    print("%d FAILED: %s" % (len(fails), "; ".join(fails)))
    sys.exit(1)
print("all checks passed")
