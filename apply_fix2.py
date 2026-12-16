#!/usr/bin/env python3
"""Fix v2 for libashte hook (replaces apply_fix.py - includes everything).
Usage:  python3 apply_fix2.py ipa-rebrand.sh

Edits (each one is applied only if not applied before):
  1) timer 0.08s -> 0.5s
  2) scrubViewHierarchy: skip game render views (Unity / Metal / OpenGL)
  3) new helpers ashteIsGameView / ashteContainsGameView
  4) recolorBlueLayer / recolorBlueView / scrubLayer: never touch game render views
  5) menu styling (recolor / header icon / rounded look) runs only if the menu
     root does NOT contain a game view (prevents restyling the whole game screen)
"""
import sys, shutil

path = sys.argv[1] if len(sys.argv) > 1 else "ipa-rebrand.sh"
src = open(path, encoding="utf-8").read()
orig = src

HELPERS = '''static BOOL ashteIsGameView(UIView *v) {
    if (!v) return NO;
    NSString *c = NSStringFromClass([v class]);
    NSString *l = NSStringFromClass([v.layer class]);
    return [c hasPrefix:@"Unity"] || [c containsString:@"MTK"] || [c containsString:@"GLK"] ||
           [c containsString:@"EAGL"] || [l containsString:@"Metal"] || [l containsString:@"EAGL"];
}

static BOOL ashteContainsGameView(UIView *v) {
    if (!v) return NO;
    if (ashteIsGameView(v)) return YES;
    for (UIView *s in v.subviews) if (ashteContainsGameView(s)) return YES;
    return NO;
}

'''

edits = [
    # (label, old, new, already-applied marker)
    ("timer",
     "scheduledTimerWithTimeInterval:0.08 repeats:YES",
     "scheduledTimerWithTimeInterval:0.5 repeats:YES",
     "scheduledTimerWithTimeInterval:0.5 repeats:YES"),

    ("helpers",
     "static void recolorBlueLayer(CALayer *layer) {\n    if (!layer) return;\n",
     HELPERS + "static void recolorBlueLayer(CALayer *layer) {\n    if (!layer) return;\n"
     "    NSString *ashteLn = NSStringFromClass([layer class]);\n"
     "    if ([ashteLn containsString:@\"Metal\"] || [ashteLn containsString:@\"EAGL\"]) return;\n",
     "static BOOL ashteIsGameView("),

    ("recolorBlueView",
     "static void recolorBlueView(UIView *v) {\n    if (!v) return;\n",
     "static void recolorBlueView(UIView *v) {\n    if (!v || ashteIsGameView(v)) return;\n",
     "static void recolorBlueView(UIView *v) {\n    if (!v || ashteIsGameView(v)) return;\n"),

    ("scrubLayer",
     "static void scrubLayer(CALayer *layer) {\n    if (!layer) return;\n",
     "static void scrubLayer(CALayer *layer) {\n    if (!layer) return;\n"
     "    NSString *ashteLn2 = NSStringFromClass([layer class]);\n"
     "    if ([ashteLn2 containsString:@\"Metal\"] || [ashteLn2 containsString:@\"EAGL\"]) return;\n",
     "ashteLn2"),

    ("guard",
     "static void scrubViewHierarchy(UIView *view) {\n    if (!view || view.hidden) return;\n",
     "static void scrubViewHierarchy(UIView *view) {\n    if (!view || view.hidden) return;\n"
     "    if (ashteIsGameView(view)) return;\n",
     "if (ashteIsGameView(view)) return;"),

    ("menu-root",
     "            if (!root) root = view.superview.superview;\n            if (root) {\n",
     "            if (!root) root = view.superview.superview;\n            if (root && !ashteContainsGameView(root)) {\n",
     "if (root && !ashteContainsGameView(root))"),
]

# the old v1 inline guard is replaced by the helper-based one
V1_GUARD = (
    "    NSString *ashteCls = NSStringFromClass([view class]);\n"
    "    NSString *ashteLayerCls = NSStringFromClass([view.layer class]);\n"
    "    if ([ashteCls hasPrefix:@\"Unity\"] || [ashteCls containsString:@\"MTK\"] ||\n"
    "        [ashteLayerCls containsString:@\"Metal\"] || [ashteLayerCls containsString:@\"EAGL\"]) return;\n"
)
src = src.replace(V1_GUARD, "")

applied, skipped = [], []
for label, old, new, marker in edits:
    if marker in src:
        skipped.append(label); continue
    n = src.count(old)
    if n != 1:
        print(f"ERROR: '{label}' - expected 1 match, found {n}. File not changed.")
        sys.exit(1)
    src = src.replace(old, new)
    applied.append(label)

if src == orig:
    print("Nothing to do (already patched)."); sys.exit(0)

shutil.copyfile(path, path + ".bak")
open(path, "w", encoding="utf-8").write(src)
print("Applied:", ", ".join(applied) or "-")
print("Already there:", ", ".join(skipped) or "-")
print("Backup:", path + ".bak")
