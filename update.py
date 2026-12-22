#!/usr/bin/env python3
"""Refresh apps.json from upstream GitHub releases.

For each app below, fetch the latest release, pick the IPA asset by pattern,
and rewrite the first entry of versions[]. Bundle IDs and min OS versions are
fixed facts verified from the IPAs' Info.plist files.
"""
import json
import os
import re
import urllib.request

APPS = {
    "com.pcgger.alink.apps.plus": {
        "repo": "pcgger/alink-apps-plus",
        "asset": re.compile(r"ALink-Apps-Plus-.*\.ipa$"),
        "minOSVersion": "15.0",
    },
    "com.xinqiu.yidaapp": {
        "repo": "xiaohucode/yidaRule",
        "asset": re.compile(r"yidaApp-.*-release-nosign\.ipa$"),
        "minOSVersion": "13.0",
    },
    "com.huami.facet": {
        "repo": "huami1314/Facet",
        "asset": re.compile(r"Facet_.*\.ipa$"),
        "minOSVersion": "16.0",
    },
    "com.mengangs.Cloudn": {
        "repo": "mengangs/Cloudn",
        "asset": re.compile(r"Cloudn-v.*\.ipa$"),
        "minOSVersion": "17.0",
    },
    "com.hitori.samae": {
        "repo": "Mikasa-san/Samae",
        "asset": re.compile(r"Samae-v.*\.ipa$"),
        "minOSVersion": "26.0",
    },
}


def latest_release(repo):
    req = urllib.request.Request(
        f"https://api.github.com/repos/{repo}/releases/latest",
        headers={"Accept": "application/vnd.github+json", "User-Agent": "lc-sources-updater"},
    )
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


def main():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "apps.json")
    with open(path, encoding="utf-8") as f:
        source = json.load(f)
    for app in source["apps"]:
        cfg = APPS.get(app["bundleIdentifier"])
        if not cfg:
            continue
        rel = latest_release(cfg["repo"])
        asset = next((a for a in rel["assets"] if cfg["asset"].search(a["name"])), None)
        if not asset:
            print(f"no IPA asset in {cfg['repo']} {rel['tag_name']}, skipping")
            continue
        m = re.search(r"(\d+\.\d+\.\d+)", rel["tag_name"])
        version = m.group(1) if m else rel["tag_name"].lstrip("v")
        entry = {
            "version": version,
            "date": rel["published_at"][:10],
            "downloadURL": asset["browser_download_url"],
            "size": asset["size"],
            "minOSVersion": cfg["minOSVersion"],
        }
        mb = re.search(r"build(\d+)", rel["tag_name"])
        if mb:
            entry["buildVersion"] = mb.group(1)
        old = app["versions"][0]
        if old.get("downloadURL") != entry["downloadURL"]:
            print(f"{app['name']}: {old.get('version')} -> {version}")
        app["versions"][0] = entry
    with open(path, "w", encoding="utf-8") as f:
        json.dump(source, f, ensure_ascii=False, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
