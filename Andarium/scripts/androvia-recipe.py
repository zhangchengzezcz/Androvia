#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Emit a fixed, signed EROFS assembly plan without any GApps file payload."""
import base64
import hashlib
import json
import mmap
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zipfile

root = Path(__file__).resolve().parents[2]
build = root / ".build"
guest = build / "androvia-template"
base = build / "andarium-system/guest"
archive = build / "MindTheGapps.zip"
output = build / "androvia-recipe"


def require(condition, what):
    if not condition:
        raise ValueError(what)


def ranges(image, part, work, source, raw):
    name = part["name"]
    start = part["start_bytes"]
    path = work / (name + ".img")
    path.write_bytes(image[start:start + part["image_bytes"]])
    for entry in json.loads((guest / (name + ".files")).read_text()):
        info = source.getinfo("system/" + name + "/" + entry)
        details = subprocess.check_output([build / "androvia-tools/dump.erofs", "-e", "--path=/" + entry, path])
        require(b"Layout: 0 " in details and b"1 extents found" in details, entry)
        offset = start + int(re.search(rb"\|\s*\d+\s*:\s*(\d+)\.\.", details)[1])
        require(image[offset:offset + info.file_size] == source.read(info), entry)
        require(info.compress_type == 8 and not info.flag_bits & 1, entry)
        raw.seek(info.header_offset + 26)
        compressed = info.header_offset + 30 + sum(struct.unpack("<HH", raw.read(4)))
        yield offset, info.file_size, compressed, info.compress_size


def generate(work, image, original, source, raw):
    package = work / "signed.orbito"
    subprocess.run(["python3", root / "Andarium/scripts/androvia-pack.py", guest, package], check=True)
    with package.open("rb") as stream:
        header = stream.read(76 + (guest / "partition-layout.json").stat().st_size)
    layout = json.loads(header[76:])["system_disk"]
    plan = []
    parts = ("product", "system_ext")
    injections = []
    lookup = {}
    for part in json.loads((base / "partition-layout.json").read_text())["system_disk"]["partitions"]:
        if part["name"] in parts:
            for pos in range(part["start_bytes"], part["start_bytes"] + part["image_bytes"], 4096):
                lookup[hash(original[pos:pos + 4096])] = pos
    for part in layout["partitions"]:
        if part["name"] in parts:
            injections.extend(ranges(image, part, work, source, raw))
        else:
            old = next(p for p in json.loads((base / "partition-layout.json").read_text())["system_disk"]["partitions"]
                       if p["name"] == part["name"])
            require(old["sha256"] == part["sha256"], part["name"])
            injections.append((part["start_bytes"], part["image_bytes"], old["start_bytes"], 0))

    def append(kind, offset, size, compressed=0):
        if plan and kind != "zip" and plan[-1]["source"] == kind and plan[-1]["offset"] + plan[-1]["size"] == offset:
            plan[-1]["size"] += size
        else:
            plan.append(dict(source=kind, offset=offset, size=size, compressed=compressed))

    cursor = 0
    with (work / "blocks.bin").open("wb") as blocks:
        for start, size, offset, compressed in sorted(injections) + [(len(image), 0, 0, 0)]:
            require(cursor <= start, "overlap")
            while cursor < start:
                end = min(start, (cursor // 4096 + 1) * 4096)
                block = image[cursor:end]
                pos = lookup.get(hash(block))
                if pos is not None and original[pos:pos + len(block)] == block:
                    append("base", pos, len(block))
                else:
                    append("template", blocks.tell(), len(block))
                    blocks.write(block)
                cursor = end
            if size:
                append("zip" if compressed else "base", offset, size, compressed)
            cursor += size
    raw.seek(0)
    digest = hashlib.sha256(raw.read()).hexdigest()
    require(digest == "3e4cbb79d9b5caf74ebbbfaacf2097a59c48ad9432eaeff4c879842fda3bbd75", "ZIP")
    raw.seek(0)
    chunks = [hashlib.sha256(block).hexdigest() for block in iter(lambda: raw.read(8 * 1024 * 1024), b"")]
    recipe = dict(chunks=chunks, header=base64.b64encode(header).decode(), digest=digest, length=archive.stat().st_size, plan=plan)
    (work / "recipe.json").write_text(json.dumps(recipe, separators=(",", ":")))
    output.mkdir()
    for file in ("blocks.bin", "recipe.json"):
        (work / file).rename(output / file)
    print(layout["sha256"], len(plan), (output / "blocks.bin").stat().st_size)


with tempfile.TemporaryDirectory(dir=build) as staging, (guest / "system.img").open("rb") as disk, \
        (base / "system.img").open("rb") as factory, zipfile.ZipFile(archive) as zip_file, archive.open("rb") as raw:
    generate(Path(staging), mmap.mmap(disk.fileno(), 0, access=mmap.ACCESS_READ),
             mmap.mmap(factory.fileno(), 0, access=mmap.ACCESS_READ), zip_file, raw)
