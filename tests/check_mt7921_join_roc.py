"""Check the actual upstream C branches without hardware or privileged actions."""
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys

before = Path(sys.argv[1])
after = Path(sys.argv[2])
out = Path(sys.argv[3])
main_path = Path("drivers/net/wireless/mediatek/mt76/mt7921/main.c")
header_path = Path("drivers/net/wireless/mediatek/mt76/mt792x.h")
old = (before / main_path).read_text()
new = (after / main_path).read_text()
header = (after / header_path).read_text()


def block(text, start):
    opening = text.index("{", start)
    depth = 1
    pos = opening + 1
    while depth:
        depth += (text[pos] == "{") - (text[pos] == "}")
        pos += 1
    return text[start:pos]


def function(text, name):
    match = re.search(r"\b" + name + r"\([^;]*?\)\s*\{", text)
    assert match, name
    return block(text, match.start())


complete = function(new, "mt7921_mgd_complete_tx")
old_complete = function(old, "mt7921_mgd_complete_tx")
event = function(new, "mt7921_mac_sta_event")
remove = function(new, "mt7921_mac_sta_remove")
assert "bool roc_join_held;" in header
assert "roc_join_held" not in (before / header_path).read_text()
assert "mvif->roc_join_held = false;" in remove
assert remove.index("mt7921_roc_abort_sync(dev)") < remove.index("mvif->roc_join_held = false;")
assert "return -ENOENT;" in event[:event.index("if (mvif->roc_join_held")]
guard = block(event, event.index("if (mvif->roc_join_held"))
# The fallback timer, ROC cancellation/creation and ordinary PM policy are untouched.
for name in ("mt7921_roc_work", "mt7921_abort_roc", "mt7921_set_roc", "mt7921_sta_state"):
    assert function(old, name) == function(new, name), name

prelude = r"""
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#define NL80211_IFTYPE_STATION 2
#define NL80211_IFTYPE_AP 3
#define IEEE80211_STYPE_ASSOC_REQ 0
#define IEEE80211_STYPE_REASSOC_REQ 2
#define IEEE80211_STYPE_AUTH 11
#define IEEE80211_STYPE_ACTION 13
#define MT76_STA_EVENT_ASSOC 1
#define MT76_STA_EVENT_AUTHORIZE 2
#define MT76_STA_EVENT_DISASSOC 3
struct mt792x_phy { int unused; };
struct mt792x_vif { struct mt792x_phy *phy; bool roc_join_held; };
struct ieee80211_hw { int unused; };
struct ieee80211_vif { int type; struct mt792x_vif drv_priv[1]; };
struct ieee80211_prep_tx_info { bool success; int subtype; };
struct ieee80211_sta { bool tdls; };
static unsigned aborts;
static int mt7921_abort_roc(struct mt792x_phy *phy, struct mt792x_vif *vif)
{ (void)phy; (void)vif; ++aborts; return 0; }
"""
tests = r"""
int main(void)
{
    struct ieee80211_hw hw = {0};
    int types[] = {NL80211_IFTYPE_STATION, NL80211_IFTYPE_AP};
    int subtypes[] = {IEEE80211_STYPE_ASSOC_REQ, IEEE80211_STYPE_REASSOC_REQ,
                      IEEE80211_STYPE_AUTH, IEEE80211_STYPE_ACTION};
    unsigned cases = 0;
    for (unsigned t=0; t<2; ++t)
      for (unsigned success=0; success<2; ++success)
        for (unsigned s=0; s<4; ++s) {
          struct ieee80211_vif vif = {.type=types[t]};
          struct ieee80211_prep_tx_info info = {.success=success, .subtype=subtypes[s]};
          bool hold = types[t]==NL80211_IFTYPE_STATION && success && s<2;
          aborts = 0;
          mt7921_mgd_complete_tx(&hw, &vif, &info);
          assert(vif.drv_priv[0].roc_join_held == hold);
          assert(aborts == (hold ? 0U : 1U));
          ++cases;
        }
    for (unsigned held=0; held<2; ++held)
      for (unsigned tdls=0; tdls<2; ++tdls)
        for (unsigned ev=0; ev<4; ++ev) {
          struct mt792x_vif mvif = {.roc_join_held=held};
          struct ieee80211_sta sta = {.tdls=tdls};
          bool release = held && !tdls && (ev==MT76_STA_EVENT_AUTHORIZE || ev==MT76_STA_EVENT_DISASSOC);
          aborts = 0;
          event_guard(&mvif, &sta, ev);
          assert(aborts == (release ? 1U : 0U));
          assert(mvif.roc_join_held == (held && !release));
          event_guard(&mvif, &sta, ev);
          assert(aborts == (release ? 1U : 0U));
          ++cases;
        }
    struct ieee80211_vif vif = {.type=NL80211_IFTYPE_STATION};
    struct ieee80211_prep_tx_info info = {.success=true, .subtype=IEEE80211_STYPE_ASSOC_REQ};
    struct ieee80211_sta sta = {0};
    aborts = 0;
    mt7921_mgd_complete_tx(&hw, &vif, &info);
    assert(aborts==0 && vif.drv_priv[0].roc_join_held);
    event_guard(&vif.drv_priv[0], &sta, MT76_STA_EVENT_AUTHORIZE);
    assert(aborts==1 && !vif.drv_priv[0].roc_join_held);
    ++cases;
    printf("%u upstream-C branch/sequence cases passed\n", cases);
    return 0;
}
"""
out.mkdir(parents=True, exist_ok=True)
for variant, body in (("patched", complete), ("unpatched-negative-control", old_complete)):
    source = prelude + "\nstatic void " + body + "\n"
    source += "static void event_guard(struct mt792x_vif *mvif, struct ieee80211_sta *sta, int ev) {\n" + guard + "\n}\n" + tests
    c = Path(variant + ".c")
    c.write_text(source)
    subprocess.run([os.environ.get("CC", "cc"), "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror", "-Wno-unused-parameter", str(c), "-o", variant], check=True)
    result = subprocess.run([str(Path(variant).resolve())], capture_output=True)
    (out / (variant + ".stdout")).write_bytes(result.stdout)
    (out / (variant + ".stderr")).write_bytes(result.stderr)
    (out / c.name).write_text(source)
    if variant == "patched":
        assert result.returncode == 0 and result.stdout.startswith(b"33 upstream-C"), variant
    else:
        assert result.returncode == -signal.SIGABRT, variant
        assert b"roc_join_held == hold" in result.stderr, result.stderr
report = {
    "upstream_commit": "6f591a4bb5d9a6a4a28f3f2fd77f394ddbcc4e05",
    "patched_c_cases": 33,
    "unpatched_negative_control_failed_as_expected": True,
    "roc_timer_and_pm_functions_unchanged": True,
    "hardware_tested": False,
    "source_hashes": {str(p): {"before": hashlib.sha256((before/p).read_bytes()).hexdigest(), "after": hashlib.sha256((after/p).read_bytes()).hexdigest()} for p in (main_path, header_path)},
}
(out / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(report, indent=2))
