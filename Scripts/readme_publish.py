#!/usr/bin/env python3
"""Fill and check the public README, then write it and its assets to the public repository's folder.

The same file is in all three ElBeeHQ source repositories; only --kind and --repo differ.

  readme_publish.py --kind mac|android --repo ElBeeHQ/Name --version X.Y.Z --out DIR
                    [--source Distribution] [--min-os 15.0] [--archs "arm64 x86_64"] [--min-sdk 28]

Keeping the README current:
  * Dynamic: the release and download badges read GitHub. The minimum-system and "runs on" badges are shields.io
    endpoint badges reading assets/badges/*.json, which this script writes from the project at every release.
  * Filled at release: {{MIN_OS}} ("macOS 15 or later", "Android 9 or later") and {{RUNS_ON}} ("Apple silicon or Intel",
    "phones, tablets, Android TV, Google TV and Fire TV") come from the built app or the project (deployment target,
    architectures; minSdk and the manifest's TV features). A placeholder left unfilled stops the release.
  * Checked at release (exit 1 on failure):
      - no {{…}} left, and no hand-written "macOS N or later" / "Android N or later" (use {{MIN_OS}});
      - no version in the README older than the one being released, except those listed in a
        <!-- readme-check: allow 0.10.01 --> comment (a fact about old releases); the comment is removed;
      - every image the README shows exists: relative ones in --source, this repository's raw files in --out;
    and a reminder (not a failure) when a screenshot hasn't changed for SCREENSHOT_MAX_RELEASES releases or more.
  * Windows (the Player only): {{WINDOWS_BADGE}} is filled from Distribution/windows.json, the one place that says
    whether ElBee Player for Windows is out. {"status": "coming-soon"} gives a grey "Windows | coming soon" badge to
    elbeehq.com; when Windows ships, set {"status": "released", "download": "https://…"} and it becomes an amber
    "Download for Windows" badge to that link. A missing or unknown flag stops the release.
"""
import argparse, json, os, re, shutil, subprocess, sys
from pathlib import Path

SCREENSHOT_MAX_RELEASES = int(os.environ.get("README_SCREENSHOT_MAX_RELEASES", "6"))
ANDROID_VERSIONS = {21: "5", 22: "5.1", 23: "6", 24: "7", 25: "7.1", 26: "8", 27: "8.1", 28: "9", 29: "10", 30: "11",
                    31: "12", 32: "12L", 33: "13", 34: "14", 35: "15", 36: "16"}
ARCH_NAMES = {"arm64": "Apple silicon", "x86_64": "Intel"}
BADGE_COLOR = "FFB020"
NEUTRAL_COLOR = "6e7681"  # GitHub's muted grey: reads as information, not a download, in Dark and Light


def windows_badge(src):
    flag = src / "windows.json"
    if not flag.is_file():
        fail(f"the README has {{{{WINDOWS_BADGE}}}} but there's no {src.name}/windows.json saying whether Windows is out.")
    try:
        w = json.loads(flag.read_text())
    except json.JSONDecodeError as e:
        fail(f"{src.name}/windows.json isn't valid JSON ({e}).")
    if w.get("status") == "coming-soon":
        return (f'<a href="https://elbeehq.com"><img src="https://img.shields.io/badge/Windows-coming%20soon-{NEUTRAL_COLOR}" '
                f'alt="Windows: coming soon"></a>')
    if w.get("status") == "released":
        url = w.get("download", "")
        if not re.match(r"https://[^\s\"<>]+$", url):
            fail(f"{src.name}/windows.json says Windows is released but its \"download\" isn't an https link.")
        return (f'<a href="{url}"><img src="https://img.shields.io/badge/Download%20for-Windows-{BADGE_COLOR}" '
                f'alt="Download for Windows"></a>')
    fail(f"{src.name}/windows.json has status {w.get('status')!r}: use \"coming-soon\" or \"released\".")


def fail(msg):
    print(f"README check failed: {msg}", file=sys.stderr)
    sys.exit(1)


def vtuple(v):
    return tuple(int(x) for x in v.split("."))


def mac_facts(root, min_os, archs):
    pbx = next(root.glob("*.xcodeproj/project.pbxproj"), None)
    text = pbx.read_text() if pbx else ""
    if not min_os:
        targets = sorted(set(re.findall(r"MACOSX_DEPLOYMENT_TARGET = ([0-9.]+);", text)), key=vtuple)
        if not targets:
            fail("no MACOSX_DEPLOYMENT_TARGET in the project, so the minimum macOS can't be filled.")
        if len(targets) > 1:
            print(f"README: the project has deployment targets {targets}; using the highest.", file=sys.stderr)
        min_os = targets[-1]
    if not archs:
        block = re.search(r"\bARCHS = \(([^)]*)\);", text)
        archs = " ".join(re.findall(r"[a-z0-9_]+", block.group(1))) if block else "arm64 x86_64"  # Xcode's standard
    names = [ARCH_NAMES[a] for a in ("arm64", "x86_64") if a in archs.split()]
    if not names:
        fail(f"unknown architectures '{archs}'.")
    major = re.sub(r"\.0$", "", min_os)
    return {
        "MIN_OS": f"macOS {major} or later",
        "RUNS_ON": " or ".join(names),
        "badges": {"minimum": ("macOS", f"{major} or later"), "runs-on": ("runs on", " · ".join(names))},
    }


def android_facts(root, min_sdk):
    if not min_sdk:
        m = re.search(r"\bminSdk\s*=\s*(\d+)", (root / "app/build.gradle.kts").read_text())
        if not m:
            fail("no minSdk in app/build.gradle.kts, so the minimum Android version can't be filled.")
        min_sdk = m.group(1)
    sdk = int(min_sdk)
    if sdk not in ANDROID_VERSIONS:
        fail(f"minSdk {sdk} isn't in the Android version table: add it to readme_publish.py.")
    manifest = (root / "app/src/main/AndroidManifest.xml").read_text()
    def optional(feature):
        return re.search(rf'android:name="{re.escape(feature)}"\s+android:required="false"', manifest) is not None
    if not optional("android.software.leanback") or not optional("android.hardware.touchscreen"):
        fail("the manifest no longer declares leanback and touchscreen as optional, so 'phones, tablets and TVs' may be untrue.")
    places = ["phones", "tablets", "Android TV", "Google TV"]
    if sdk <= 30:  # Fire OS 7 is Android 9 (API 28); Fire OS 8 is Android 11 (API 30)
        places.append("Fire TV")
    return {
        "MIN_OS": f"Android {ANDROID_VERSIONS[sdk]} or later",
        "RUNS_ON": ", ".join(places[:-1]) + " and " + places[-1],
        "badges": {"minimum": ("Android", f"{ANDROID_VERSIONS[sdk]} or later"), "runs-on": ("runs on", " · ".join(places))},
    }


def releases_since(root, path):
    """How many v* tags already contain the last commit that changed path (None outside git)."""
    try:
        commit = subprocess.run(["git", "-C", str(root), "log", "-1", "--format=%H", "--", str(path)],
                                capture_output=True, text=True, check=True).stdout.strip()
        if not commit:
            return None
        tags = subprocess.run(["git", "-C", str(root), "tag", "-l", "v*", "--contains", commit],
                              capture_output=True, text=True, check=True).stdout.split()
        return len(tags)
    except (subprocess.CalledProcessError, FileNotFoundError):
        return None


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--kind", choices=["mac", "android"], required=True)
    p.add_argument("--repo", required=True, help="the public repository, e.g. ElBeeHQ/ElBeePlayer")
    p.add_argument("--version", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--source", default="Distribution")
    p.add_argument("--min-os", default="")
    p.add_argument("--archs", default="")
    p.add_argument("--min-sdk", default="")
    a = p.parse_args()

    root = Path(__file__).resolve().parent.parent
    src = Path(a.source).resolve()
    out = Path(a.out)
    version = a.version.lstrip("v")
    text = (src / "README.md").read_text()

    facts = mac_facts(root, a.min_os, a.archs) if a.kind == "mac" else android_facts(root, a.min_sdk)

    # Versions the README may name although they're older (facts about past releases).
    allowed = set()
    for m in re.finditer(r"<!--\s*readme-check:\s*allow\s+([^>]*?)\s*-->\n?", text):
        allowed.update(m.group(1).split())
    text = re.sub(r"<!--\s*readme-check:[^>]*-->\n?", "", text)

    hand = re.findall(r"(?:macOS|Android) \d+(?:\.\d+)? or later", text)
    if hand:
        fail(f"the README writes {sorted(set(hand))} by hand: use {{{{MIN_OS}}}} so the release fills it.")

    if "{{WINDOWS_BADGE}}" in text:
        text = text.replace("{{WINDOWS_BADGE}}", windows_badge(src))
    for key in ("MIN_OS", "RUNS_ON"):
        text = text.replace("{{" + key + "}}", facts[key])
    left = sorted(set(re.findall(r"\{\{[^}]*\}\}", text)))
    if left:
        fail(f"placeholders left unfilled: {', '.join(left)}.")

    older = sorted({m.group(1) for m in re.finditer(r"(?<![\w.])v?(\d+\.\d+\.\d+)(?!\w|\.\d)", text)
                    if vtuple(m.group(1)) < vtuple(version) and m.group(1) not in allowed}, key=vtuple)
    if older:
        fail(f"the README names {', '.join(older)}, older than {version} (update it, or list it in a "
             f"<!-- readme-check: allow … --> comment if it's a fact about an old release).")

    # Write the folder: README, the assets as they are, and the badge files the endpoint badges read.
    (out / "assets").mkdir(parents=True, exist_ok=True)
    shutil.copytree(src / "assets", out / "assets", dirs_exist_ok=True)
    (out / "assets/badges").mkdir(exist_ok=True)
    for name, (label, message) in facts["badges"].items():
        (out / f"assets/badges/{name}.json").write_text(json.dumps(
            {"schemaVersion": 1, "label": label, "message": message, "color": BADGE_COLOR}, ensure_ascii=False) + "\n")
    (out / "README.md").write_text(text)

    # Every image the README shows must be there.
    refs = re.findall(r'(?:src|srcset)="([^"]+)"', text) + re.findall(r"!\[[^\]]*\]\(([^)\s]+)", text)
    missing = []
    raw = f"raw.githubusercontent.com%2F{a.repo.replace('/', '%2F')}%2Fmain%2F"
    for ref in refs:
        if "://" not in ref:
            if not (src / ref).is_file():
                missing.append(f"{ref} (not in {src.name}/)")
        elif raw in ref:
            path = ref.split(raw, 1)[1].split("&")[0].replace("%2F", "/")
            if not (out / path).is_file():
                missing.append(f"{path} (the release didn't write it)")
        elif f"raw.githubusercontent.com" in ref:
            missing.append(f"{ref} (reads another repository)")
    if missing:
        fail("images the README shows are missing: " + "; ".join(missing))

    for shot in sorted((src / "assets").glob("screenshot*")):
        n = releases_since(root, shot)
        if n is not None and n >= SCREENSHOT_MAX_RELEASES:
            print(f"README reminder: {shot.name} hasn't changed for {n} releases. Is it still what the app looks like?")

    print(f"README filled and checked for {version}: {facts['MIN_OS']}; runs on {facts['RUNS_ON']}; "
          f"{len(refs)} images present.")


if __name__ == "__main__":
    main()
