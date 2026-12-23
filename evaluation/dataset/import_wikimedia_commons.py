#!/usr/bin/env python3
"""Download attributed, openly licensed images from Wikimedia Commons categories."""

from __future__ import annotations

import argparse
import csv
import hashlib
import html
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
DATASET = Path(__file__).resolve().parent
MANIFEST = DATASET / "manifest.csv"
API = "https://commons.wikimedia.org/w/api.php"
USER_AGENT = "RASAD-complaint-evaluation-dataset/1.0 (Wikimedia Commons attribution preserved)"
FIELDS = (
    "image_path",
    "expected_category",
    "expected_priority",
    "source_url",
    "license",
    "creator",
    "title",
    "tags",
)

CATEGORY_SOURCES = {
    "pothole": ("Potholes",),
    "garbage_accumulation": ("Illegal dumping", "Litter"),
    "street_lighting": ("Damaged street lights", "Street lights"),
    "water_leak": ("Water pipeline leaks", "Water leakage", "Pipe bursts"),
    "unrelated": ("Domestic cats",),
}
TITLE_MATCHERS = {
    "pothole": re.compile(r"pothole|bache|hole.{0,30}road|road.{0,30}hole", re.I),
    "garbage_accumulation": re.compile(
        r"dump|garbage|rubbish|trash|litter|waste|basura|zaborra", re.I
    ),
    "street_lighting": re.compile(
        r"damag|broken|fallen|decapitat|tilt|street.?light|lamp.?post|lantern|farola|laterne|straßenlampe",
        re.I,
    ),
    "water_leak": re.compile(
        r"leak|burst|broken water pipe|water pipe.{0,20}damage|water main.{0,20}break",
        re.I,
    ),
    "unrelated": re.compile(r".", re.S),
}
TITLE_EXCLUDES = {
    "water_leak": re.compile(
        r"A photo of a water leak on Camberwell Place 2022-10-08_(?:[2-9]|10)\.jpg"
        r"|Water pipeline leak @ Bord de Mars 02"
        r"|The water leak at Camberwell Place"
        r"|Tiverton .*14364(?:17|32)"
        r"|U\.S\. Sailors .*battle leaks.*wet trainer",
        re.I,
    ),
    "street_lighting": re.compile(
        r"2026-11-28 15 48 (?:04|33|38)"
        r"|2026-11-29 14 21 (?:00|26)"
        r"|Decapitated lamppost in Central Park 0[23]\.jpg"
        r"|Umgestürzte Laterne vor dem Rathaus Düsseldorf, 13 März 2024 \((?:2|4)\)"
        r"|Castle Buildings, Kingston upon Hull Feb24 (?:From Waterhouse Lane|Streetlight)"
        r"|Trinity United Methodist Church damaged after the 1989 tornado"
        r"|Broken \(4182613125\)\.jpg"
        r"|Streetlights (?:projekt|selection)\.JPG"
        r"|Beschädigte Straßenlampe in Westerland\.webp",
        re.I,
    ),
    "garbage_accumulation": re.compile(
        r"3 Illegal Waste Disposal Site in Jerusalem"
        r"|DUMPING ON NARRAGANSETT BAY SHORE"
        r"|Illegal Dumping Area Off the New Jersey Turnpike",
        re.I,
    ),
    "unrelated": re.compile(r"20220523-FPAC-PJK-0283 TONED \(cropped", re.I),
}
LABELS = {
    "pothole": "pothole",
    "garbage_accumulation": "garbage_accumulation",
    "street_lighting": "street_lighting",
    "water_leak": "water_leak",
    "unrelated": "unrelated",
}
ALLOWED_LICENSES = re.compile(
    r"^(CC0|Public domain|CC BY(?:-SA)?(?: \d(?:\.\d)?)?)\b", re.I
)
IMAGE_EXTENSION = re.compile(r"\.(?:jpe?g|png|webp)$", re.I)


def api_json(params: dict[str, str]) -> dict[str, Any]:
    url = f"{API}?{urllib.parse.urlencode(params)}"
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            if exc.code != 429 or attempt == 3:
                raise
            time.sleep(min(2 ** (attempt + 1), 8))
    raise RuntimeError("Wikimedia API retry limit exceeded")


def category_files(category: str) -> list[str]:
    titles: list[str] = []
    continuation: dict[str, str] = {}
    while True:
        params = {
            "action": "query",
            "list": "categorymembers",
            "cmtitle": f"Category:{category}",
            "cmtype": "file",
            "cmlimit": "200",
            "format": "json",
            **continuation,
        }
        data = api_json(params)
        titles.extend(
            item["title"]
            for item in data.get("query", {}).get("categorymembers", [])
            if IMAGE_EXTENSION.search(item.get("title", ""))
        )
        continuation = data.get("continue", {})
        if not continuation:
            break
    return titles


def image_pages(titles: list[str]) -> list[dict[str, Any]]:
    pages: list[dict[str, Any]] = []
    for start in range(0, len(titles), 40):
        chunk = titles[start : start + 40]
        data = api_json(
            {
                "action": "query",
                "titles": "|".join(chunk),
                "prop": "imageinfo",
                "iiprop": "url|extmetadata",
                "iiurlwidth": "960",
                "format": "json",
            }
        )
        pages.extend(data.get("query", {}).get("pages", {}).values())
        time.sleep(0.2)
    return pages


def plain_text(value: str) -> str:
    return html.unescape(re.sub(r"<[^>]*>", "", value)).strip()


def extract_candidates(label: str) -> list[dict[str, Any]]:
    candidates: list[dict[str, Any]] = []
    seen_titles: set[str] = set()
    matcher = TITLE_MATCHERS[label]
    excluded = TITLE_EXCLUDES.get(label)
    for category in CATEGORY_SOURCES[label]:
        category_candidates = []
        for title in category_files(category):
            if (
                title in seen_titles
                or not matcher.search(title)
                or (excluded is not None and excluded.search(title))
            ):
                continue
            seen_titles.add(title)
            category_candidates.append({"title": title, "category": category})
        candidates.extend(category_candidates)
    return candidates


def attributed_page(page: dict[str, Any], category: str) -> dict[str, str] | None:
    imageinfo = (page.get("imageinfo") or [{}])[0]
    metadata = imageinfo.get("extmetadata", {})
    license_name = plain_text(metadata.get("LicenseShortName", {}).get("value", ""))
    if not ALLOWED_LICENSES.match(license_name):
        return None
    artist = plain_text(metadata.get("Artist", {}).get("value", ""))
    return {
        "title": page.get("title", ""),
        "expected_category": category,
        "expected_priority": "not_applicable" if category == "unrelated" else "medium",
        "source_url": imageinfo.get("descriptionurl", ""),
        "license": license_name,
        "creator": artist or "Unknown (Commons file page)",
        "original_url": imageinfo.get("url", ""),
        "thumbnail_url": imageinfo.get("thumburl", ""),
    }


def safe_extension(url: str, title: str) -> str:
    extension = Path(urllib.parse.urlparse(url).path).suffix.lower()
    if extension not in {".jpg", ".jpeg", ".png", ".webp"}:
        extension = Path(title).suffix.lower()
    return extension if extension in {".jpg", ".jpeg", ".png", ".webp"} else ".jpg"


def download_image(url: str, destination: Path) -> str:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=45) as response:
        content = response.read()
    digest = hashlib.sha256(content).hexdigest()
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(content)
    try:
        with Image.open(destination) as image:
            image.verify()
    except (OSError, ValueError):
        destination.unlink(missing_ok=True)
        raise ValueError(f"Downloaded file is not a valid image: {url}")
    return digest


def read_existing_manifest() -> list[dict[str, str]]:
    if not MANIFEST.exists():
        return []
    with MANIFEST.open("r", encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source)
        return list(reader)


def import_category(
    label: str, target: int, seen_hashes: set[str], start_index: int = 0
) -> list[dict[str, str]]:
    candidates = extract_candidates(label)
    pages = image_pages([candidate["title"] for candidate in candidates])
    by_title = {page.get("title"): page for page in pages}
    downloaded: list[dict[str, str]] = []
    folder = DATASET / "images" / LABELS[label]

    for candidate in candidates:
        page = by_title.get(candidate["title"])
        if page is None:
            continue
        record = attributed_page(page, label)
        if record is None or not record["source_url"] or not record["thumbnail_url"]:
            continue
        extension = safe_extension(record["thumbnail_url"], record["title"])
        output_path = folder / f"{start_index + len(downloaded) + 1:03d}{extension}"
        try:
            digest = download_image(record["thumbnail_url"], output_path)
        except (OSError, urllib.error.URLError, ValueError) as exc:
            print(f"Skipping {record['title']}: {exc}", file=sys.stderr)
            continue
        if digest in seen_hashes:
            output_path.unlink(missing_ok=True)
            continue
        seen_hashes.add(digest)
        relative_path = output_path.relative_to(DATASET).as_posix()
        downloaded.append(
            {
                "image_path": relative_path,
                "expected_category": record["expected_category"],
                "expected_priority": record["expected_priority"],
                "source_url": record["source_url"],
                "license": record["license"],
                "creator": record["creator"],
                "title": record["title"],
                "tags": "",
            }
        )
        if len(downloaded) >= target:
            break
        time.sleep(0.1)
    return downloaded


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--per-category", type=int, default=20)
    parser.add_argument("--unrelated", type=int, default=10)
    args = parser.parse_args()
    if args.per_category < 1 or args.unrelated < 1:
        parser.error("Image targets must be positive integers")

    existing = read_existing_manifest()
    seen_paths = {row.get("image_path", "") for row in existing}
    seen_hashes: set[str] = set()
    for row in existing:
        path = DATASET / row["image_path"]
        if path.is_file():
            seen_hashes.add(hashlib.sha256(path.read_bytes()).hexdigest())

    rows = list(existing)
    failures: list[str] = []
    for label in LABELS:
        target = args.unrelated if label == "unrelated" else args.per_category
        current = sum(row.get("expected_category") == label for row in existing)
        if current >= target:
            print(f"{label}: already has {current} manifest rows")
            continue
        existing_indices = [
            int(Path(row["image_path"]).stem)
            for row in existing
            if row.get("expected_category") == label
            and Path(row.get("image_path", "")).stem.isdigit()
        ]
        start_index = max(existing_indices, default=0)
        added = import_category(label, target - current, seen_hashes, start_index)
        added = [row for row in added if row["image_path"] not in seen_paths]
        rows.extend(added)
        seen_paths.update(row["image_path"] for row in added)
        total = current + len(added)
        print(f"{label}: added {len(added)}, total {total}, target {target}")
        if total < target:
            failures.append(f"{label}: {total}/{target}")

    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    with MANIFEST.open("w", encoding="utf-8-sig", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=FIELDS)
        writer.writeheader()
        writer.writerows(rows)

    if failures:
        print("Targets not reached: " + "; ".join(failures), file=sys.stderr)
        return 1
    print(f"Manifest written with {len(rows)} sourced image rows: {MANIFEST}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
