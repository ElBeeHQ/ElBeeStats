#!/usr/bin/env python3
"""Adds (or replaces) one release in appcast.xml.

Usage: update_appcast.py appcast.xml VERSION ZIP_URL LENGTH ED_SIGNATURE MIN_OS NOTES_FILE

The new release's description carries the notes of the recent releases too, newest first, one block per version.
Sparkle's update window marks the block whose data-sparkle-version matches the installed version with the class
sparkle-installed-version, and the style below hides that block and every older one, so someone on 1.0.1 sees the
notes for 1.0.2, 1.0.3 and 1.0.4, and someone on 1.0.3 sees only 1.0.4's.
"""
import re
import sys
import xml.etree.ElementTree as ET
from email.utils import formatdate
from html import escape

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)
ET.register_namespace("dc", "http://purl.org/dc/elements/1.1/")


def q(name):
    return f"{{{SPARKLE}}}{name}"


def inline(text):
    """Escapes one run of text and turns `code` and **bold** into tags."""
    text = escape(text, quote=False)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    return re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)


def markdown_to_html(markdown):
    """The small part of Markdown the changelog uses: headings, bullets (with indented continuation lines),
    paragraphs, **bold** and `code`. Sparkle shows the appcast's description as HTML, so raw Markdown would print its
    asterisks and hashes. The result is plain HTML; ElementTree escapes it once more when it is written, which is the
    one level of XML escaping Sparkle expects."""
    out, paragraph, items = [], [], []

    def flush():
        if paragraph:
            out.append("<p>" + inline(" ".join(paragraph)) + "</p>")
            paragraph.clear()
        if items:
            out.append("<ul>" + "".join(f"<li>{inline(item)}</li>" for item in items) + "</ul>")
            items.clear()

    for line in markdown.splitlines():
        text = line.strip()
        heading = re.match(r"(#{1,6})\s+(.*)", text)
        if not text:
            flush()
        elif heading:
            flush()
            level = 3 if len(heading.group(1)) <= 2 else 4
            out.append(f"<h{level}>{inline(heading.group(2))}</h{level}>")
        elif text.startswith("- "):
            if paragraph:
                flush()
            items.append(text[2:])
        elif items and line.startswith(" "):
            items[-1] += " " + text      # a wrapped bullet
        else:
            if items:
                flush()
            paragraph.append(text)
    flush()
    return "\n".join(out)


# How many releases back the update window can reach. Someone further behind sees this many, newest first.
HISTORY = 15

# Sparkle hides nothing by itself; it only marks the installed version's block.
HIDE_INSTALLED_AND_OLDER = (
    "<style>.sparkle-installed-version, .sparkle-installed-version ~ .release { display: none; }"
    " .release h2 { font-size: 15px; margin: 14px 0 4px; } .release:first-of-type h2 { margin-top: 0; }</style>"
)

# Under the notes, outside every release block, so own_notes never carries it into an older release.
RELEASES_FOOTER = ('<p style="margin-top: 16px; opacity: 0.7;">Every release: '
                  '<a href="https://github.com/ElBeeHQ/ElBeeStats/releases">ElBee Stats on GitHub</a></p>')


def release_block(version, html):
    """One release's notes, tagged with its version for Sparkle. markdown_to_html never makes a div, so the block's
    own closing tag is the first one after it, which is how own_notes finds it again."""
    return f'<div class="release" data-sparkle-version="{version}"><h2>Version {escape(version)}</h2>{html}</div>'


def own_notes(item):
    """A published release's own notes as HTML: its block from the description, or, for a release published before
    descriptions carried blocks, the whole description without its outer font div."""
    version = item.findtext(q("version")) or ""
    description = item.findtext("description") or ""
    block = re.search(r'<div class="release" data-sparkle-version="' + re.escape(version) + r'"><h2>[^<]*</h2>(.*?)</div>',
                      description, re.S)
    if block:
        return block.group(1)
    legacy = re.fullmatch(r"\s*<div[^>]*>(.*)</div>\s*", description, re.S)
    return legacy.group(1) if legacy else description


def version_key(item):
    return tuple(int(part) if part.isdigit() else 0 for part in (item.findtext(q("version")) or "").split("."))


path, version, url, length, signature, min_os, notes_file = sys.argv[1:8]
notes = open(notes_file, encoding="utf-8").read().strip()

try:
    tree = ET.parse(path)
except FileNotFoundError:
    # The first release with Sparkle: start the feed.
    rss = ET.Element("rss", {"version": "2.0"})
    head = ET.SubElement(rss, "channel")
    ET.SubElement(head, "title").text = "ElBee Stats"
    ET.SubElement(head, "link").text = "https://github.com/ElBeeHQ/ElBeeStats"
    ET.SubElement(head, "description").text = "Updates for ElBee Stats"
    ET.SubElement(head, "language").text = "en"
    tree = ET.ElementTree(rss)
channel = tree.getroot().find("channel")

# drop an existing item for this version so re-publishing is safe
for item in channel.findall("item"):
    if item.findtext(q("shortVersionString")) == version:
        channel.remove(item)

earlier = sorted(channel.findall("item"), key=version_key, reverse=True)[:HISTORY - 1]
blocks = [release_block(version, markdown_to_html(notes))]
blocks += [release_block(item.findtext(q("version")), own_notes(item)) for item in earlier]

item = ET.Element("item")
ET.SubElement(item, "title").text = f"Version {version}"
ET.SubElement(item, "pubDate").text = formatdate(usegmt=True)
ET.SubElement(item, q("version")).text = version              # compared with CFBundleVersion
ET.SubElement(item, q("shortVersionString")).text = version
ET.SubElement(item, q("minimumSystemVersion")).text = min_os
description = ET.SubElement(item, "description")
description.text = ('<div style="font-family: -apple-system, sans-serif; font-size: 13px;">' + HIDE_INSTALLED_AND_OLDER
                    + "".join(blocks) + RELEASES_FOOTER + "</div>")
enclosure = ET.SubElement(item, "enclosure")
enclosure.set("url", url)
enclosure.set("length", length)
enclosure.set("type", "application/octet-stream")
enclosure.set(q("edSignature"), signature)

# newest first, after the channel's header elements
position = 0
for index, child in enumerate(list(channel)):
    if child.tag != "item":
        position = index + 1
channel.insert(position, item)

ET.indent(tree, space="    ")
tree.write(path, encoding="utf-8", xml_declaration=True)
print(f"appcast.xml now lists {len(channel.findall('item'))} release(s); newest {version}")
