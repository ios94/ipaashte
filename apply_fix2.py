#!/usr/bin/env python3
"""Tolerant fix for the libashte hook (v3). Same file name: apply_fix2.py
Usage:  python3 apply_fix2.py ipa-rebrand.sh

Never stops the workflow. Prints APPLIED / ALREADY / WARN for every edit.
 1) timer -> 0.5s (whatever number it has now)
 2) helpers to detect the game render view (Unity / Metal / OpenGL)
 3) recolor / scrub functions skip game render views
 4) menu styling runs only if the menu root does NOT contain a game view
"""
import re, sys, shutil

path = sys.argv[1] if len(sys.argv) > 1 else "ipa-rebrand.sh"
src = open(path, encoding="utf-8").read()
orig = src
log = []

HELPERS = '''/*fix:helpers*/
static BOOL ashteIsGameView(UIView *v) {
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

def insert_before(header_re, text, tag, label):
    global src
    if tag in src:
        log.append(("ALREADY", label)); return True
    m = re.search(header_re, src)
    if not m:
        log.append(("WARN", label + " - place not found")); return False
    src = src[:m.start()] + text + src[m.start():]
    log.append(("APPLIED", label)); return True

def insert_after(header_re, text, tag, label):
    global src
    if tag in src:
        log.append(("ALREADY", label)); return True
    m = re.search(header_re, src)
    if not m:
        log.append(("WARN", label + " - place not found")); return False
    src = src[:m.end()] + text + src[m.end():]
    log.append(("APPLIED", label)); return True

# remove the old v1 inline guard if it exists (exact text)
src = src.replace(
    "    NSString *ashteCls = NSStringFromClass([view class]);\n"
    "    NSString *ashteLayerCls = NSStringFromClass([view.layer class]);\n"
    "    if ([ashteCls hasPrefix:@\"Unity\"] || [ashteCls containsString:@\"MTK\"] ||\n"
    "        [ashteLayerCls containsString:@\"Metal\"] || [ashteLayerCls containsString:@\"EAGL\"]) return;\n", "")

# 1) timer
TIMER_RE = r"scheduledTimerWithTimeInterval:\s*[0-9.]+\s+repeats:\s*YES"
if re.search(TIMER_RE, src):
    new_src = re.sub(TIMER_RE, "scheduledTimerWithTimeInterval:0.5 repeats:YES", src)
    log.append(("ALREADY" if new_src == src else "APPLIED", "timer 0.5s"))
    src = new_src
else:
    log.append(("WARN", "timer - not found"))

# 2) helpers (needed by the next edits)
ok = insert_before(r"static void recolorBlueLayer\(CALayer \*layer\) \{", HELPERS, "/*fix:helpers*/", "helpers")

# Metal/EAGL layers are skipped even without helpers
insert_after(r"static void recolorBlueLayer\(CALayer \*layer\) \{\n",
    "    /*fix:rbl*/ { NSString *ln = NSStringFromClass([layer class]); if ([ln containsString:@\"Metal\"] || [ln containsString:@\"EAGL\"]) return; }\n",
    "/*fix:rbl*/", "recolorBlueLayer")
insert_after(r"static void scrubLayer\(CALayer \*layer\) \{\n",
    "    /*fix:sl*/ { NSString *ln = NSStringFromClass([layer class]); if ([ln containsString:@\"Metal\"] || [ln containsString:@\"EAGL\"]) return; }\n",
    "/*fix:sl*/", "scrubLayer")

# 3) + 4) need the helpers
if ok:
    insert_after(r"static void recolorBlueView\(UIView \*v\) \{\n",
        "    /*fix:rbv*/ if (ashteIsGameView(v)) return;\n", "/*fix:rbv*/", "recolorBlueView")
    insert_after(r"static void scrubViewHierarchy\(UIView \*view\) \{\n",
        "    /*fix:svh*/ if (ashteIsGameView(view)) return;\n", "/*fix:svh*/", "scrubViewHierarchy guard")
    if "ashteContainsGameView(root)" in src:
        log.append(("ALREADY", "menu-root"))
    else:
        pat = r"(if \(!root\) root = view\.superview\.superview;\s*\n)(\s*)if \(root\) \{"
        if re.search(pat, src):
            src = re.sub(pat, r"\1\2if (root && !ashteContainsGameView(root)) {", src, count=1)
            log.append(("APPLIED", "menu-root"))
        else:
            log.append(("WARN", "menu-root - place not found"))
else:
    log.append(("WARN", "recolorBlueView / guard / menu-root skipped (helpers missing)"))

for status, label in log:
    print(f"{status}: {label}")

if src != orig:
    shutil.copyfile(path, path + ".bak")
    open(path, "w", encoding="utf-8").write(src)
    print("File updated. Backup:", path + ".bak")
else:
    print("No change needed.")
sys.exit(0)
