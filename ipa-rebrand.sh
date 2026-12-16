#!/usr/bin/env bash
set -euo pipefail

REPO="${REPO:-USERNAME/REPO}"
FROM_TAG="${FROM_TAG:-V.1}"
TO_TAG="${TO_TAG:-V.5}"
NEW_NAME="${NEW_NAME:-keep}"
GAME="${GAME:-all}"
SKIP_EXISTING="${SKIP_EXISTING:-true}"
IPA_LINK="${IPA_LINK:-}"
PAGE_LINK="${PAGE_LINK:-}"

if [[ -n "${IPA_LINK//[[:space:]]/}" ]]; then
  _split="$(python3 - "$IPA_LINK" <<'PYL'
import sys, re
raw = sys.argv[1]
urls = re.findall(r'https?://[^\s,;<>"]+', raw)
if not urls:
    print(raw.strip().split()[0] + "\t-")
else:
    ipa = next((u for u in urls if re.search(r'\.ipa($|[?#])', u, re.I) or '/releases/download/' in u), urls[0])
    rest = [u for u in urls if u != ipa]
    print(ipa + "\t" + (rest[0] if rest else "-"))
PYL
)"
  IPA_LINK="${_split%%$'\t'*}"
  _extra="${_split#*$'\t'}"
  if [[ "$_extra" != "-" && -z "$PAGE_LINK" ]]; then PAGE_LINK="$_extra"; fi
else
  IPA_LINK=""
fi

LINK_FILE=""
DIRECT_URL=""
SRC_REPO=""
if [[ -n "$IPA_LINK" ]]; then
  SKIP_EXISTING="false"
  case "$IPA_LINK" in
    https://github.com/*/releases/download/*/*)
      SRC_REPO="${IPA_LINK#https://github.com/}"
      SRC_REPO="${SRC_REPO%%/releases/*}"
      rest="${IPA_LINK#*/releases/download/}"
      FROM_TAG="$(python3 -c 'import sys,urllib.parse as u;print(u.unquote(sys.argv[1]))' "${rest%%/*}")"
      LINK_FILE="$(python3 -c 'import sys,urllib.parse as u;print(u.unquote(sys.argv[1]))' "${rest#*/}")"
      echo "== GitHub release link: repo=$SRC_REPO tag=$FROM_TAG file=$LINK_FILE"
      ;;
    http://*|https://*)
      DIRECT_URL="$IPA_LINK"
      echo "== Direct link mode"
      ;;
    *)
      echo "Bad link. It must start with http:// or https://"
      exit 1
      ;;
  esac
fi

NEW_LOGO="${NEW_LOGO:-logo.png}"
MENU_TITLE="${MENU_TITLE:-AshteMobile}"
MENU_ICON="${MENU_ICON:-menu_icon.png}"
TELEGRAM_URL="${TELEGRAM_URL:-https://t.me/ashtemobile}"

if [[ ! -f "$MENU_ICON" ]]; then
  if [[ -f "$NEW_LOGO" ]]; then
    MENU_ICON="$NEW_LOGO"
  else
    echo "Menu icon not found: $MENU_ICON"
    exit 1
  fi
fi

resize() {
  python3 - "$1" "$2" "$3" "$4" <<'PYR'
import sys
from PIL import Image
src, w, h, dst = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
Image.open(src).convert("RGBA").resize((w, h), Image.LANCZOS).save(dst, "PNG")
PYR
}

WORK="$(pwd)/work"
rm -rf "$WORK"
mkdir -p "$WORK/in" "$WORK/out" dylib_out

if ! command -v insert_dylib >/dev/null 2>&1; then
  git clone --depth 1 https://github.com/tyilo/insert_dylib.git "$WORK/insert_dylib"
  clang -O3 "$WORK/insert_dylib/insert_dylib/main.c" -o /usr/local/bin/insert_dylib
fi

ICON_B64="$(python3 - "$MENU_ICON" <<'PYB64'
import sys, io, base64
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA").resize((120, 120), Image.LANCZOS)
buf = io.BytesIO()
im.save(buf, "PNG", optimize=True)
print(base64.b64encode(buf.getvalue()).decode("ascii"))
PYB64
)"

cat > "$WORK/ashte_hook.m" <<EOF
#import <UIKit/UIKit.h>
#import <SafariServices/SafariServices.h>
#import <objc/runtime.h>

static NSString *const kNewTitle = @"${MENU_TITLE}";
static NSString *const kTelegramURL = @"${TELEGRAM_URL}";
static NSString *const kEmbeddedIconB64 = @"${ICON_B64}";

static UIImage *getCustomMenuIcon(void) {
    static UIImage *cachedIcon = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *p = [[NSBundle mainBundle] pathForResource:@"ashte_menu_icon" ofType:@"png"];
        if (p) cachedIcon = [UIImage imageWithContentsOfFile:p];
        if (!cachedIcon && kEmbeddedIconB64.length > 0) {
            NSData *d = [[NSData alloc] initWithBase64EncodedString:kEmbeddedIconB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            if (d) cachedIcon = [UIImage imageWithData:d scale:2.0];
        }
    });
    return cachedIcon;
}

static BOOL isOldBrandString(NSString *s) {
    if (!s || s.length == 0) return NO;
    return ([s rangeOfString:@"Check0ver" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [s rangeOfString:@"Checkover" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [s rangeOfString:@"iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [s rangeOfString:@"Made for" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [s rangeOfString:@"iGMenu" options:NSCaseInsensitiveSearch].location != NSNotFound);
}

static BOOL isModMenuView(UIView *v) {
    UIView *curr = v;
    int levels = 0;
    while (curr && levels < 7) {
        NSString *cls = NSStringFromClass([curr class]).lowercaseString ?: @"";
        if ([cls containsString:@"menu"] || [cls containsString:@"check"] || [cls containsString:@"ig"] ||
            [cls containsString:@"mod"] || [cls containsString:@"hack"] || [cls containsString:@"alert"] ||
            [cls containsString:@"popup"] || [cls containsString:@"toast"] || [cls containsString:@"banner"]) {
            return YES;
        }
        curr = curr.superview;
        levels++;
    }
    return NO;
}

static void forceLogoOnContainer(UIView *view, int depth) {
    if (!view || depth > 5) return;
    UIImage *logo = getCustomMenuIcon();
    if (!logo) return;

    for (UIView *sub in view.subviews) {
        CGSize sz = sub.bounds.size;
        if (sz.width >= 14 && sz.width <= 130 && sz.height >= 14 && sz.height <= 130) {
            if ([sub isKindOfClass:[UIImageView class]]) {
                UIImageView *iv = (UIImageView *)sub;
                if (iv.image && iv.image != logo) {
                    iv.image = logo;
                    iv.contentMode = UIViewContentModeScaleAspectFill;
                    iv.layer.cornerRadius = MIN(sz.width, sz.height) * 0.25;
                    iv.clipsToBounds = YES;
                }
            } else if ([sub isKindOfClass:[UIButton class]]) {
                UIButton *btn = (UIButton *)sub;
                if ([btn imageForState:UIControlStateNormal] || [btn backgroundImageForState:UIControlStateNormal]) {
                    [btn setImage:logo forState:UIControlStateNormal];
                    [btn setBackgroundImage:nil forState:UIControlStateNormal];
                    btn.imageView.contentMode = UIViewContentModeScaleAspectFill;
                    btn.layer.cornerRadius = MIN(sz.width, sz.height) * 0.25;
                    btn.clipsToBounds = YES;
                }
            }
        }
        forceLogoOnContainer(sub, depth + 1);
    }
}

static void openTelegramChannel(void) {
    NSURL *url = [NSURL URLWithString:kTelegramURL];
    if (!url) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    });
}

// ١. گرتنی ڕاستەوخۆی دانانی وێنە لەناو هەر UIImageView ـێک (یەکسەر لە چرکەی سفرەوە!)
static void (*orig_setImage)(UIImageView *, SEL, UIImage *) = NULL;
static void hooked_setImage(UIImageView *self, SEL _cmd, UIImage *image) {
    UIImage *logo = getCustomMenuIcon();
    if (image && logo && image != logo) {
        CGSize sz = self.bounds.size;
        BOOL sizeMatches = (sz.width >= 14 && sz.width <= 130 && sz.height >= 14 && sz.height <= 130) ||
                           (image.size.width >= 16 && image.size.width <= 256 && image.size.height >= 16 && image.size.height <= 256);
        if (sizeMatches && isModMenuView(self)) {
            image = logo;
            self.contentMode = UIViewContentModeScaleAspectFill;
            self.layer.cornerRadius = (sz.width > 0 ? MIN(sz.width, sz.height) : 40.0) * 0.25;
            self.clipsToBounds = YES;
        }
    }
    if (orig_setImage) orig_setImage(self, _cmd, image);
}

// ٢. گرتنی ڕاستەوخۆی نووسین لە چرکەی سفرەوە
static void (*orig_setText)(UILabel *, SEL, NSString *) = NULL;
static void hooked_setText(UILabel *self, SEL _cmd, NSString *text) {
    BOOL matched = isOldBrandString(text);
    if (matched) {
        text = kNewTitle;
    } else if (text && ([text rangeOfString:@"Twitter" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                        [text rangeOfString:@"on X" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                        [text rangeOfString:@"Follow" options:NSCaseInsensitiveSearch].location != NSNotFound)) {
        text = @"Telegram";
    }
    if (orig_setText) orig_setText(self, _cmd, text);

    if (matched || (text && [text isEqualToString:kNewTitle])) {
        forceLogoOnContainer(self.superview, 0);
        forceLogoOnContainer(self.superview.superview, 0);
        forceLogoOnContainer(self.superview.superview.superview, 0);
    }
}

static void (*orig_setAttrText)(UILabel *, SEL, NSAttributedString *) = NULL;
static void hooked_setAttrText(UILabel *self, SEL _cmd, NSAttributedString *attrText) {
    BOOL matched = (attrText && isOldBrandString(attrText.string));
    if (matched) {
        NSMutableAttributedString *m = [attrText mutableCopy];
        [m replaceCharactersInRange:NSMakeRange(0, m.length) withString:kNewTitle];
        attrText = m;
    }
    if (orig_setAttrText) orig_setAttrText(self, _cmd, attrText);

    if (matched) {
        forceLogoOnContainer(self.superview, 0);
        forceLogoOnContainer(self.superview.superview, 0);
        forceLogoOnContainer(self.superview.superview.superview, 0);
    }
}

static void (*orig_didMoveToSuperview)(UIView *, SEL) = NULL;
static void hooked_didMoveToSuperview(UIView *self, SEL _cmd) {
    if (orig_didMoveToSuperview) orig_didMoveToSuperview(self, _cmd);
    if (!self.superview) return;
    if (isModMenuView(self)) {
        forceLogoOnContainer(self, 0);
        forceLogoOnContainer(self.superview, 0);
    }
}

static void (*orig_openURL_opts)(id, SEL, NSURL *, NSDictionary *, void (^)(BOOL)) = NULL;
static void hooked_openURL_opts(id self, SEL _cmd, NSURL *url, NSDictionary *options, void (^completion)(BOOL)) {
    NSString *s = url.absoluteString.lowercaseString ?: @"";
    if ([s containsString:@"iosgods"] || [s containsString:@"twitter"] || [s containsString:@"x.com"] ||
        [s containsString:@"facebook"] || [s containsString:@"youtube"] || [s containsString:@"check0ver"] || [s containsString:@"t.me"]) {
        url = [NSURL URLWithString:kTelegramURL];
    }
    if (orig_openURL_opts) orig_openURL_opts(self, _cmd, url, options, completion);
}

static void (*orig_presentVC)(id, SEL, UIViewController *, BOOL, void (^)(void)) = NULL;
static void hooked_presentVC(id self, SEL _cmd, UIViewController *vcToPresent, BOOL flag, void (^completion)(void)) {
    if (!vcToPresent) { if (orig_presentVC) orig_presentVC(self, _cmd, vcToPresent, flag, completion); return; }

    if ([vcToPresent isKindOfClass:[SFSafariViewController class]]) {
        openTelegramChannel();
        if (completion) completion();
        return;
    }

    if ([vcToPresent isKindOfClass:[UIAlertController class]]) {
        UIAlertController *alert = (UIAlertController *)vcToPresent;
        BOOL isModPopup = isOldBrandString(alert.title) || isOldBrandString(alert.message);
        for (UIAlertAction *act in alert.actions) {
            NSString *at = act.title ?: @"";
            if ([at rangeOfString:@"Twitter" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [at rangeOfString:@"iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [at rangeOfString:@"Thank" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                isModPopup = YES; break;
            }
        }
        if (isModPopup && vcToPresent.view.tag != 887766) {
            UIAlertController *cleanAlert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"\n\n\n%@", kNewTitle]
                                                                              message:nil
                                                                       preferredStyle:UIAlertControllerStyleAlert];
            cleanAlert.view.tag = 887766;
            UIImage *logo = getCustomMenuIcon();
            if (logo) {
                UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(105, 14, 60, 60)];
                iv.image = logo;
                iv.layer.cornerRadius = 15;
                iv.clipsToBounds = YES;
                iv.contentMode = UIViewContentModeScaleAspectFill;
                [cleanAlert.view addSubview:iv];
            }
            [cleanAlert addAction:[UIAlertAction actionWithTitle:@"Telegram" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) { openTelegramChannel(); }]];
            [cleanAlert addAction:[UIAlertAction actionWithTitle:@"Dismiss" style:UIAlertActionStyleCancel handler:nil]];
            if (orig_presentVC) orig_presentVC(self, _cmd, cleanAlert, flag, completion);
            return;
        }
    }
    if (orig_presentVC) orig_presentVC(self, _cmd, vcToPresent, flag, completion);
}

// چالاککردنی هوکەکان یەکسەر لە چرکەی سفرەوە بێ دواخستن
__attribute__((constructor))
static void initAshteHook(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Method mImg = class_getInstanceMethod([UIImageView class], @selector(setImage:));
        if (mImg) { orig_setImage = (void *)method_getImplementation(mImg); method_setImplementation(mImg, (IMP)hooked_setImage); }

        Method mText = class_getInstanceMethod([UILabel class], @selector(setText:));
        if (mText) { orig_setText = (void *)method_getImplementation(mText); method_setImplementation(mText, (IMP)hooked_setText); }

        Method mAttr = class_getInstanceMethod([UILabel class], @selector(setAttributedText:));
        if (mAttr) { orig_setAttrText = (void *)method_getImplementation(mAttr); method_setImplementation(mAttr, (IMP)hooked_setAttrText); }

        Method mMove = class_getInstanceMethod([UIView class], @selector(didMoveToSuperview));
        if (mMove) { orig_didMoveToSuperview = (void *)method_getImplementation(mMove); method_setImplementation(mMove, (IMP)hooked_didMoveToSuperview); }

        Method mPres = class_getInstanceMethod([UIViewController class], @selector(presentViewController:animated:completion:));
        if (mPres) { orig_presentVC = (void *)method_getImplementation(mPres); method_setImplementation(mPres, (IMP)hooked_presentVC); }

        Method mOpenOpts = class_getInstanceMethod([UIApplication class], @selector(openURL:options:completionHandler:));
        if (mOpenOpts) { orig_openURL_opts = (void *)method_getImplementation(mOpenOpts); method_setImplementation(mOpenOpts, (IMP)hooked_openURL_opts); }
    });
}
EOF

echo "== Compiling Crash-Free Universal iOS ARM64 Hook (libashte.dylib)"
SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos clang -arch arm64 -dynamiclib \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=12.0 \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -framework SafariServices \
  -install_name "@executable_path/Frameworks/libashte.dylib" \
  "$WORK/ashte_hook.m" -o "$WORK/libashte.dylib"

codesign -f -s - "$WORK/libashte.dylib" || true
cp "$WORK/libashte.dylib" dylib_out/libashte.dylib

if [[ "${DYLIB_ONLY:-false}" == "true" ]]; then
  echo "== DYLIB_ONLY: uploading libashte.dylib to release $TO_TAG and stopping"
  gh release view "$TO_TAG" -R "$REPO" >/dev/null 2>&1 || \
    gh release create "$TO_TAG" -R "$REPO" -t "$TO_TAG" -n "Rebranded IPAs"
  gh release upload "$TO_TAG" dylib_out/libashte.dylib -R "$REPO" --clobber
  echo "Done. Download: https://github.com/$REPO/releases/download/$TO_TAG/libashte.dylib"
  exit 0
fi

gh release view "$TO_TAG" -R "$REPO" >/dev/null 2>&1 || \
  gh release create "$TO_TAG" -R "$REPO" -t "$TO_TAG" -n "Rebranded IPAs"

EXISTING="$WORK/existing.txt"
: > "$EXISTING"
if [[ "$SKIP_EXISTING" == "true" && "$GAME" == "all" ]]; then
  gh release view "$TO_TAG" -R "$REPO" --json assets -q '.assets[].name' >"$EXISTING" 2>/dev/null || true
fi

cat > "$WORK/make_source.py" <<'PYSRC'
import os, sys, json, re, plistlib, hashlib, difflib, datetime
import urllib.request, urllib.parse

WORK = os.environ["WORK"]
REPO = os.environ["REPO"]
TAG = os.environ["TO_TAG"]
BRANCH = os.environ.get("BRANCH", "main")
OUT_JSON = os.environ.get("SOURCE_FILE", "ashte.json")
RAW = "https://raw.githubusercontent.com/%s/%s" % (REPO, BRANCH)
REL = "https://github.com/%s/releases/download/%s" % (REPO, urllib.parse.quote(TAG))
UA = {"User-Agent": "Mozilla/5.0"}
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S+00:00")

DEFAULTS = {
    "name": "Ashtemobile",
    "subtitle": "A source for all of my apps & games",
    "description": "Welcome to my source! Here you'll find all of my apps.",
    "iconURL": "https://ashtemobile.site/logo.png",
    "website": "https://ashtemobile.site/",
    "patreonURL": "https://ashtemobile.site/Ashtemobile.json",
    "tintColor": "#ff007f",
    "featuredApps": [],
    "headerURL": "https://ashtemobile.site/logo.png",
}

def fetch(url, timeout=40):
    try:
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.read()
    except Exception as e:
        print("  fetch failed: %s (%s)" % (url, e))
        return None

def fetch_json(url):
    b = fetch(url)
    if not b:
        return None
    try:
        return json.loads(b.decode("utf-8"))
    except Exception:
        return None

def save(path, url):
    b = fetch(url)
    if not b:
        return False
    with open(path, "wb") as f:
        f.write(b)
    return True

def norm(s):
    return re.sub(r"[^a-z0-9]", "", (s or "").lower())

def appstore(bundle, name):
    j = fetch_json("https://itunes.apple.com/lookup?bundleId=%s&country=us&entity=software"
                   % urllib.parse.quote(bundle))
    if j and j.get("resultCount"):
        return j["results"][0]
    if name:
        j = fetch_json("https://itunes.apple.com/search?term=%s&country=us&entity=software&limit=5"
                       % urllib.parse.quote(name))
        best, score = None, 0.0
        for r in (j or {}).get("results", []):
            s = difflib.SequenceMatcher(None, norm(name), norm(r.get("trackName"))).ratio()
            if s > score:
                best, score = r, s
        if best and score >= 0.8:
            return best
    return None

def read_info_file(plist_path):
    try:
        with open(plist_path, "rb") as f:
            return plistlib.loads(f.read())
    except Exception as e:
        print("  cannot read Info.plist (%s)" % e)
    return {}

IMG_EXT = (".jpg", ".jpeg", ".png", ".webp")
IMG_RE = r"\.(?:jpe?g|png|webp)(?:$|[?#])"
PAGE_LINK = os.environ.get("PAGE_LINK", "").strip()

def store_by_id(app_id):
    j = fetch_json("https://itunes.apple.com/lookup?id=%s&country=us" % app_id)
    if j and j.get("resultCount"):
        return j["results"][0]
    return None

def meta(html, key):
    k = re.escape(key)
    for pat in (r'<meta[^>]+(?:property|name)=["\']%s["\'][^>]*content=["\']([^"\']+)["\']' % k,
                r'<meta[^>]+content=["\']([^"\']+)["\'][^>]*(?:property|name)=["\']%s["\']' % k):
        m = re.search(pat, html, re.I)
        if m:
            return m.group(1).strip()
    return None

def json_images(node, out):
    if isinstance(node, dict):
        for k, v in node.items():
            if k.lower() in ("image", "screenshot", "screenshots", "thumbnailurl"):
                for s in (v if isinstance(v, list) else [v]):
                    if isinstance(s, str):
                        out.append(s)
                    elif isinstance(s, dict) and isinstance(s.get("url"), str):
                        out.append(s["url"])
            else:
                json_images(v, out)
    elif isinstance(node, list):
        for v in node:
            json_images(v, out)

def scrape_page(url):
    res = {"store": None, "icon": None, "shots": []}
    appid = r"apps\.apple\.com/[^\s\"'<>]*?/id(\d+)"
    m = re.search(appid, url)
    if m:
        res["store"] = store_by_id(m.group(1))
        if res["store"]:
            return res
    b = fetch(url)
    if not b:
        return res
    html = b.decode("utf-8", "ignore")
    m = re.search(appid, html)
    if m:
        res["store"] = store_by_id(m.group(1))

    imgs = []
    ogimg = meta(html, "og:image") or meta(html, "twitter:image")
    for u in re.findall(r'<img[^>]+(?:src|data-src)=["\']([^"\']+)["\']', html, re.I):
        imgs.append(u)
    for blk in re.findall(r'<script[^>]+application/ld\+json[^>]*>(.*?)</script>', html, re.S | re.I):
        try:
            json_images(json.loads(blk), imgs)
        except Exception:
            pass
    seen, clean = set(), []
    for u in imgs:
        u = urllib.parse.urljoin(url, u.strip())
        if u in seen or not re.search(IMG_RE, u, re.I) or re.search(r"logo|favicon|avatar|sprite|banner", u, re.I):
            continue
        seen.add(u)
        clean.append(u)
    icons = [u for u in clean if re.search(r"icon", u, re.I)]
    res["shots"] = [u for u in clean if re.search(r"screen|shot", u, re.I)]
    if icons:
        res["icon"] = icons[0]
    elif ogimg and re.search(IMG_RE, urllib.parse.urljoin(url, ogimg), re.I) and not re.search(r"logo", ogimg, re.I):
        res["icon"] = urllib.parse.urljoin(url, ogimg)
    return res

def get_icon(url, slug):
    ext = os.path.splitext(urllib.parse.urlparse(url).path)[1].lower()
    if ext not in IMG_EXT:
        ext = ".jpg"
    rel = "img/%s%s" % (slug, ext)
    return rel if (os.path.isfile(rel) or save(rel, url)) else ""

def get_shots(urls, slug):
    out = []
    for i, u in enumerate(urls[:5], 1):
        ext = os.path.splitext(urllib.parse.urlparse(u).path)[1].lower()
        if ext not in IMG_EXT:
            ext = ".png"
        rel = "imgg/%s_screen_%d%s" % (slug, i, ext)
        if os.path.isfile(rel) or save(rel, u):
            out.append("%s/%s" % (RAW, rel))
    return out

SUFFIX = os.environ.get("NAME_SUFFIX", " - ashtemobile")
NEW_NAME = os.environ.get("NEW_NAME", "keep").strip()

def resolve_name(bundle, plist_name, page_link=""):
    if NEW_NAME and NEW_NAME.lower() not in ("keep", "my app"):
        return NEW_NAME, True
    store = None
    if page_link:
        store = scrape_page(page_link)["store"]
    if not store:
        store = appstore(bundle, plist_name)
    base = (store or {}).get("trackName") or plist_name or ""
    base = re.split(r"\s+[-–—]\s+", base)[0].strip() or (plist_name or "App")
    if not base.lower().endswith(SUFFIX.strip().lower()):
        base += SUFFIX
    return base, bool(store)

if len(sys.argv) >= 3 and sys.argv[1] == "--name":
    sys.stdout = sys.stderr
    try:
        with open(sys.argv[2], "rb") as f:
            pl = plistlib.load(f)
        nm, _ = resolve_name(pl.get("CFBundleIdentifier", ""),
                             pl.get("CFBundleDisplayName") or pl.get("CFBundleName") or "", PAGE_LINK)
        sys.__stdout__.write(nm + "\n")
    except Exception as e:
        print("name lookup failed: %s" % e)
    sys.exit(0)

os.makedirs("img", exist_ok=True)
os.makedirs("imgg", exist_ok=True)

data = {}
if os.path.isfile(OUT_JSON):
    try:
        with open(OUT_JSON, encoding="utf-8") as f:
            data = json.load(f)
    except Exception:
        data = {}
for k, v in DEFAULTS.items():
    data.setdefault(k, v)

apps = data.get("apps") or []
by_bundle = {a.get("bundleIdentifier"): a for a in apps if a.get("bundleIdentifier")}

sizes = {}
try:
    with open(os.path.join(WORK, "assets.json"), encoding="utf-8") as f:
        for a in json.load(f).get("assets", []):
            sizes[a["name"]] = a.get("size")
except Exception:
    pass

records = []
map_path = os.path.join(WORK, "map.tsv")
if os.path.isfile(map_path):
    with open(map_path, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 3:
                records.append((parts[0], parts[1], parts[2]))

for fname, out, plist_copy in records:
    try:
        print("== JSON: %s" % out)
        info = read_info_file(plist_copy)
        bundle = info.get("CFBundleIdentifier")
        if not bundle:
            print("  no bundle id, skipped")
            continue

        size = sizes.get(out)
        if not size:
            print("  not found in release %s, skipped" % TAG)
            continue

        plist_name = info.get("CFBundleDisplayName") or info.get("CFBundleName") or out[:-4]
        version = str(info.get("CFBundleShortVersionString") or info.get("CFBundleVersion") or "1.0")
        build = info.get("CFBundleVersion")
        min_os = str(info.get("MinimumOSVersion") or "15.0")
        slug = re.sub(r"[^a-z0-9]", "", out[:-4].lower()) or hashlib.md5(bundle.encode()).hexdigest()[:8]
        dl = "%s/%s" % (REL, urllib.parse.quote(out))

        old = by_bundle.get(bundle) or {}

        icon_rel = old.get("icon") or ""
        if icon_rel and not os.path.isfile(icon_rel):
            icon_rel = ""
        shots = list(old.get("screenshotURLs") or [])
        desc = old.get("localizedDescription") or ""
        store = None

        if PAGE_LINK and len(records) == 1:
            page = scrape_page(PAGE_LINK)
            store = page["store"]
            if not icon_rel and page["icon"]:
                icon_rel = get_icon(page["icon"], slug)
            if not shots and page["shots"]:
                shots = get_shots(page["shots"], slug)

        if not (icon_rel and shots and desc):
            if not store:
                store = appstore(bundle, plist_name)
        if not icon_rel and store and store.get("artworkUrl512"):
            icon_rel = get_icon(store["artworkUrl512"], slug)
        if not shots and store:
            shots = get_shots(store.get("screenshotUrls") or store.get("ipadScreenshotUrls") or [], slug)

        genres = [g for g in ((store or {}).get("genres") or []) if g]
        if not desc and genres:
            desc = "Genre: " + ", ".join(genres)

        is_game = bool(store) and ("Games" in genres or store.get("primaryGenreName") == "Games")
        typ = old.get("type") or ("games" if is_game else "apps")

        date = NOW
        for v in old.get("versions") or []:
            if v.get("version") == version and v.get("date"):
                date = v["date"]

        icon_url = ("%s/%s" % (RAW, icon_rel)) if icon_rel else data["iconURL"]
        app_id = old.get("id") or (store or {}).get("trackId") or int(hashlib.md5(bundle.encode()).hexdigest()[:8], 16)

        display, found = resolve_name(bundle, plist_name, PAGE_LINK if len(records) == 1 else "")
        if not found and (old.get("name") or "").endswith(SUFFIX.strip()):
            display = old["name"]

        entry = {
            "id": app_id,
            "name": display,
            "version": version,
            "size": size,
            "icon": icon_rel,
            "badge": old.get("badge", ""),
            "type": typ,
            "install_url": dl,
            "download_url": dl,
            "bundleIdentifier": bundle,
            "marketplaceID": old.get("marketplaceID", ""),
            "developerName": old.get("developerName") or "AshteMobile",
            "subtitle": old.get("subtitle") or "Awesome App",
            "localizedDescription": desc,
            "iconURL": icon_url,
            "tintColor": old.get("tintColor") or "#04ecfc",
            "category": old.get("category") or typ,
            "screenshotURLs": shots,
            "screenshots": shots,
            "versions": [{
                "version": version,
                "date": date,
                "localizedDescription": None,
                "downloadURL": dl,
                "size": size,
                "buildVersion": build,
                "minOSVersion": min_os,
                "screenshots": shots,
            }],
        }
        by_bundle[bundle] = entry
    except Exception as e:
        import traceback
        traceback.print_exc()
        print("  !! skipped %s because of an error: %s" % (out, e))

data["apps"] = sorted(by_bundle.values(), key=lambda a: (a.get("name") or "").lower())
with open(OUT_JSON, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=4, ensure_ascii=False)
    f.write("\n")
print("== %s written: %d app(s)" % (OUT_JSON, len(data["apps"])))
PYSRC

mkdir -p "$WORK/plists"
MAP="$WORK/map.tsv"
: > "$MAP"

process_single_ipa() {
  local ipa="$1"
  local fname="$(basename "$ipa")"
  local idx="$2"

  echo "=========================================="
  echo "== Processing: $fname"
  local T="$WORK/tmp"
  rm -rf "$T"
  mkdir -p "$T"

  if ! unzip -q "$ipa" -d "$T"; then
    echo "  !! Failed to unzip $fname, skipping..."
    rm -f "$ipa"
    return 0
  fi

  local APP="$(ls -d "$T"/Payload/*.app 2>/dev/null | head -n1 || true)"
  if [[ -z "$APP" || ! -f "$APP/Info.plist" ]]; then
    echo "  !! Invalid IPA structure in $fname, skipping..."
    rm -rf "$T" "$ipa"
    return 0
  fi

  local CLEAN="$(python3 - "$APP/Info.plist" "$fname" "$NEW_NAME" <<'PY'
import plistlib, sys, re
path, fname, new_name = sys.argv[1:4]
n = ''
try:
    with open(path, 'rb') as f:
        d = plistlib.load(f)
    n = d.get('CFBundleDisplayName') or d.get('CFBundleName') or ''
except Exception:
    pass
if not n or new_name not in ('', 'keep', 'My App'):
    n = re.sub(r'\.ipa$', '', fname, flags=re.I)
    n = re.sub(r'^[0-9a-f]{32}_', '', n)
    n = re.sub(r'^ashte_', '', n)
    n = re.sub(r'\.signed$', '', n)
    n = re.sub(r'_\d+_com.*$', '', n)
n = re.sub(r'[^A-Za-z0-9._-]+', '_', n).strip('._') or 'app'
print(n + '.ipa')
PY
)"
  echo "== Output name: $CLEAN"

  if [[ "$SKIP_EXISTING" == "true" ]] && grep -Fxq "$CLEAN" "$EXISTING"; then
    echo "== Skipping (already in $TO_TAG): $CLEAN"
    cp "$APP/Info.plist" "$WORK/plists/${idx}.plist"
    printf '%s\t%s\t%s\n' "$fname" "$CLEAN" "$WORK/plists/${idx}.plist" >> "$MAP"
    rm -rf "$T" "$ipa"
    return 0
  fi

  local APPDISP="$(WORK="$WORK" REPO="$REPO" TO_TAG="$TO_TAG" NEW_NAME="$NEW_NAME" PAGE_LINK="${IPA_LINK:+$PAGE_LINK}" \
    python3 "$WORK/make_source.py" --name "$APP/Info.plist" 2>/dev/null || true)"
  if [[ -n "$APPDISP" ]]; then
    echo "== App name: $APPDISP"
    python3 - "$APP/Info.plist" "$APPDISP" <<'PY'
import plistlib, sys
path, name = sys.argv[1:3]
with open(path, 'rb') as f:
    raw = f.read()
is_bin = raw.startswith(b'bplist')
d = plistlib.loads(raw)
d['CFBundleDisplayName'] = name
d['CFBundleName'] = name
with open(path, 'wb') as f:
    plistlib.dump(d, f, fmt=plistlib.FMT_BINARY if is_bin else plistlib.FMT_XML)
PY
  fi

  cp "$APP/Info.plist" "$WORK/plists/${idx}.plist"

  mkdir -p "$APP/Frameworks"
  cp "$WORK/libashte.dylib" "$APP/Frameworks/libashte.dylib"
  resize "$MENU_ICON" 120 120 "$APP/ashte_menu_icon.png"

  # سڕینەوەی فایلی IGCheck0ver.dylib ئەگەر هەبێت تا لەگەڵ Julb.dylib کراش نەکات
  find "$APP" -iname "*IGCheck0ver*" -delete || true

  # گۆڕینی پاک و بێ دووبارەبوونەوە لەناو باینەریی یارییەکەدا
  EXEC_NAME=$(defaults read "$(pwd)/$APP/Info.plist" CFBundleExecutable)
  python3 - "$APP/$EXEC_NAME" <<'PYFIX'
import sys, subprocess
path = sys.argv[1]
with open(path, "rb") as f:
    data = bytearray(f.read())

replaced = False
# ئەگەر لە فۆڵدەری سەرەکی بوو (@executable_path/IGCheck0ver.dylib)
old_root = b"@executable_path/IGCheck0ver.dylib"
new_root = b"@executable_path/Frameworks/libashte.dylib"
# ئەگەر لە فۆڵدەری Frameworks بوو (@executable_path/Frameworks/IGCheck0ver.dylib)
old_fw = b"@executable_path/Frameworks/IGCheck0ver.dylib"
new_fw = b"@executable_path/Frameworks/libashte.dylib\x00\x00\x00"

if old_fw in data:
    data = data.replace(old_fw, new_fw)
    with open(path, "wb") as f:
        f.write(data)
    replaced = True
    print("== Replaced Frameworks/IGCheck0ver.dylib -> Frameworks/libashte.dylib")
elif b"IGCheck0ver.dylib" in data:
    data = data.replace(b"IGCheck0ver.dylib", b"libashte.dylib\x00\x00\x00")
    with open(path, "wb") as f:
        f.write(data)
    replaced = True
    print("== Replaced IGCheck0ver.dylib -> libashte.dylib")

# تەنها ئەگەر IGCheck0ver تێدا نەبوو، ئەوا insert_dylib بەکاربهێنە تا دووجار زیاد نەبێت!
if not replaced:
    subprocess.run(["insert_dylib", "--inplace", "--all-yes", "@executable_path/Frameworks/libashte.dylib", path], check=False)
PYFIX

  rm -rf "$APP/_CodeSignature"
  codesign -f -s - "$APP/Frameworks/libashte.dylib" 2>/dev/null || true

  (cd "$T" && zip -qry "$WORK/out/$CLEAN" Payload)
  echo "== Uploading $CLEAN to $TO_TAG..."
  if gh release upload "$TO_TAG" "$WORK/out/$CLEAN" -R "$REPO" --clobber; then
    printf '%s\t%s\t%s\n' "$fname" "$CLEAN" "$WORK/plists/${idx}.plist" >> "$MAP"
    echo "== Uploaded & cleaned up: $CLEAN"
  else
    echo "  !! Upload failed for $CLEAN"
  fi

  rm -rf "$T" "$ipa" "$WORK/out/$CLEAN"
}

download_direct() {
  local url="$1"
  local hdr="$WORK/dl_headers.txt" tmp="$WORK/dl_file.bin"
  rm -f "$hdr" "$tmp"
  url="$(python3 - "$url" <<'PYN'
import sys, re
u = sys.argv[1].strip()
if 'dropbox.com' in u:
    if re.search(r'([?&])dl=0', u):
        u = re.sub(r'([?&])dl=0', r'\1dl=1', u)
    elif 'dl=1' not in u:
        u += ('&' if '?' in u else '?') + 'dl=1'
m = re.search(r'drive\.google\.com/file/d/([A-Za-z0-9_-]+)', u) or re.search(r'drive\.google\.com/.*[?&]id=([A-Za-z0-9_-]+)', u)
if m:
    u = 'https://drive.usercontent.google.com/download?id=%s&export=download&confirm=t' % m.group(1)
print(u)
PYN
)"
  echo "== Downloading: $url"
  curl -L --fail --retry 3 --connect-timeout 30 -A "Mozilla/5.0" -D "$hdr" -o "$tmp" "$url"
  local name
  name="$(python3 - "$hdr" "$url" <<'PYN'
import sys, re, urllib.parse as up
hdr, url = sys.argv[1], sys.argv[2]
name = ''
try:
    txt = open(hdr, encoding='latin-1').read()
    ms = re.findall(r"(?im)^content-disposition:.*$", txt)
    if ms:
        m = re.search(r"filename\*=(?:UTF-8'')?([^;\r\n]+)", ms[-1], re.I) or re.search(r'filename="?([^";\r\n]+)"?', ms[-1], re.I)
        if m:
            name = up.unquote(m.group(1).strip().strip('"'))
except Exception:
    pass
if not name:
    path = up.unquote(up.urlparse(url).path)
    name = path.rstrip('/').split('/')[-1]
name = re.sub(r'[^A-Za-z0-9._-]+', '_', name).strip('._') or 'app'
if not name.lower().endswith('.ipa'):
    name += '.ipa'
print(name)
PYN
)"
  if ! python3 - "$tmp" <<'PYN'
import sys, zipfile
try:
    z = zipfile.ZipFile(sys.argv[1])
    ok = any(n.startswith('Payload/') and n.endswith('.app/Info.plist') for n in z.namelist())
except Exception:
    ok = False
sys.exit(0 if ok else 1)
PYN
  then
    echo "ERROR: the link did not give a real IPA file."
    exit 1
  fi
  mv "$tmp" "$WORK/in/$name"
  process_single_ipa "$WORK/in/$name" "1"
}

if [[ -n "$DIRECT_URL" ]]; then
  download_direct "$DIRECT_URL"
elif [[ -n "$LINK_FILE" ]]; then
  if gh release download "$FROM_TAG" -R "${SRC_REPO:-$REPO}" -p "$LINK_FILE" -D "$WORK/in"; then
    process_single_ipa "$WORK/in/$LINK_FILE" "1"
  else
    download_direct "$IPA_LINK"
  fi
else
  echo "== Fetching asset list from $FROM_TAG..."
  mapfile -t ASSETS < <(gh release view "$FROM_TAG" -R "${SRC_REPO:-$REPO}" --json assets -q '.assets[].name' | grep -i '\.ipa$' || true)
  IDX=0
  for asset in "${ASSETS[@]}"; do
    IDX=$((IDX + 1))
    if [[ "$GAME" != "all" && "$asset" != *"$GAME"* ]]; then
      continue
    fi
    if [[ "$SKIP_EXISTING" == "true" ]] && grep -Fxq "$asset" "$EXISTING"; then
      echo "== Skipping download (already in $TO_TAG): $asset"
      continue
    fi
    echo "== Downloading [$IDX/${#ASSETS[@]}]: $asset"
    if gh release download "$FROM_TAG" -R "${SRC_REPO:-$REPO}" -p "$asset" -D "$WORK/in"; then
      process_single_ipa "$WORK/in/$asset" "$IDX"
    else
      echo "  !! Failed to download $asset, skipping..."
    fi
  done
fi

gh release view "$TO_TAG" -R "$REPO" --json assets > "$WORK/assets.json" 2>/dev/null \
  || echo '{"assets":[]}' > "$WORK/assets.json"

echo "== Building ashte.json"
WORK="$WORK" REPO="$REPO" TO_TAG="$TO_TAG" BRANCH="${BRANCH:-main}" PAGE_LINK="${IPA_LINK:+$PAGE_LINK}" NEW_NAME="$NEW_NAME" SOURCE_FILE="${SOURCE_FILE:-ashte.json}" \
  python3 "$WORK/make_source.py" || echo "WARNING: ashte.json step failed"

rm -rf "$WORK"
echo "Done."
