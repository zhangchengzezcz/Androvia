#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build a private r33 image. Never run code from the supplied GApps archive."""
import argparse
import hashlib
import io
import json
import re
import base64
from pathlib import Path
import subprocess
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / ".build"
TOOLS = BUILD / "androvia-tools"
SOURCE = BUILD / "andarium-system/guest"
PRODUCER = ROOT / "android/lineage-24"
BASE = "e3ebe5bb47f59e14d8d46dc11cf9b22df1a947e38366d9d6c173ca407413344c"
GAPPS = "3e4cbb79d9b5caf74ebbbfaacf2097a59c48ad9432eaeff4c879842fda3bbd75"
APEX = "fd56d1e45eb46c9a56253129242231c0d47555e568870ae39c1317ca818efa4c"


def check(ok, message):
    if not ok:
        raise ValueError(message)


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(2**20), b""):
            result.update(block)
    return result.hexdigest()


def original_files(image, tar, entries):
    seen = {}
    def visit(name, kind):
        path = "/" + name if name != "." else "/"
        cmd = [TOOLS / "dump.erofs", "--path=" + path, image]
        info = subprocess.check_output(cmd + (["--ls"] if kind == 2 else [])).decode()
        uid, gid, mode = re.search(r"Uid: (\d+)\s+Gid: (\d+)\s+Access: (\d+)", info).groups()
        nid = re.search(r"NID: (\d+)", info)[1]
        rec = tarfile.TarInfo(name)
        rec.uid, rec.gid, rec.mode = int(uid), int(gid), int(mode, 8)
        rec.mtime = 1230768000
        for key, data in re.findall(r"^Xattr (\S+) (\w+)$", info, re.M):
            rec.pax_headers["LIBARCHIVE.xattr." + key] = base64.b64encode(bytes.fromhex(data)).decode()
        check("LIBARCHIVE.xattr.security.selinux" in rec.pax_headers, "Missing label " + path)
        if kind == 2:
            entries.pop(name, None)
            rec.type = tarfile.DIRTYPE
            tar.addfile(rec)
            for typ, child in re.findall(r"^\s*\d+\s+(\d+)\s+(.+)$", info, re.M):
                if child not in (".", ".."):
                    visit(str(Path(name) / child), int(typ))
        elif nid in seen:
            rec.type, rec.linkname = tarfile.LNKTYPE, seen[nid]
            tar.addfile(rec)
        else:
            check(name not in entries, "Conflicting file " + name)
            seen[nid] = name
            data = subprocess.check_output([*cmd, "--cat"])
            check(len(data) == int(re.search(r"Size: (\d+)", info)[1]), "Read failed " + path)
            if kind == 7:
                rec.type, rec.linkname = tarfile.SYMTYPE, data.decode()
                tar.addfile(rec)
            else:
                check(kind == 1, "Unexpected inode " + path)
                rec.size = len(data)
                tar.addfile(rec, io.BytesIO(data))
    visit(".", 2)


def layer(archive, partition, output, original):
    prefix = f"system/{partition}/"
    entries = {".": None}
    for entry in archive.namelist():
        if not entry.startswith(prefix):
            continue
        path = entry[len(prefix):]
        if not path.startswith(("etc/", "framework/", "apex/", "overlay/", "priv-app/Phonesky/",
                                "priv-app/GoogleServicesFramework/", "priv-app/GooglePartnerSetup/",
                                "priv-app/GoogleFeedback/", "priv-app/SetupWizard/",
                                "app/GoogleCalendarSyncAdapter/", "app/GoogleContactsSyncAdapter/")):
            continue
        if path.endswith("d2d_cable_migration_feature.xml"):
            continue
        content = archive.read(entry)
        if path.endswith(".apex"):
            check(hashlib.sha256(content).hexdigest() == APEX, "Unexpected Play services")
        if path.endswith(".xml"):
            check(b"D2D_CABLE_MIGRATION_FEATURE" not in content, "USB migration unsupported")
        entries[path] = content
        for parent in Path(path).parents:
            if str(parent) != ".":
                entries[str(parent)] = None
    with tarfile.open(output, "w", format=tarfile.PAX_FORMAT) as tar:
        original_files(original, tar, entries)
        for name, content in sorted(entries.items()):
            record = tarfile.TarInfo(name)
            record.pax_headers["SCHILY.xattr.security.selinux"] = "u:object_r:system_file:s0"
            record.mtime = 1230768000
            if content is None:
                record.type, record.mode = tarfile.DIRTYPE, 0o755
                tar.addfile(record)
            else:
                record.size = len(content)
                tar.addfile(record, io.BytesIO(content))
    return entries


def rebuild(archive, partition, work, template=False):
    original = work / (partition + ".img")
    new = work / (partition + ".new")
    tar = work / "layer.tar"
    entries = layer(archive, partition, tar, original)
    mkfs = [TOOLS / "mkfs.erofs", "-b4096", "-d1", "-x0"]
    if template:
        hints = work / "hints"
        hints.write_text("".join("0 " + re.escape(name) + "$\n"
                                 for name, data in entries.items() if data is not None))
        mkfs.extend(["-E", "noinline_data", "--compress-hints=" + str(hints),
                     "-T1230768000", "-U00000000-0000-4000-8000-000000000001"])
        (work / (partition + ".files")).write_text(json.dumps(
            [name for name, data in entries.items() if data is not None]))
    subprocess.run([*mkfs, "--tar=f", "-zzstd,level=9", "-C16384", new, tar], check=True)
    subprocess.run([TOOLS / "fsck.erofs", "--extract", new], check=True)
    for name, content in {**entries, "/": None}.items():
        cmd = [TOOLS / "dump.erofs", "--path=/" + name.strip("./"), new]
        check(b"SELinux 25: u:object_r:system_file:s0" in subprocess.check_output(cmd), "Label " + name)
        if content is not None:
            check(subprocess.check_output([*cmd, "--cat"]) == content, "Payload " + name)
    new.replace(original)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--template", action="store_true", help="Generate flat ZIP extents for iOS")
    args = parser.parse_args()
    package = BUILD / "MindTheGapps.zip"
    check(digest(package) == GAPPS, "Expected MindTheGapps 17 arm64 20261127_104311")
    check(digest(SOURCE / "system.img") == BASE, "Expected Andarium 1.2 r33")
    with tempfile.TemporaryDirectory(dir=BUILD) as tmp, zipfile.ZipFile(package) as archive:
        work = Path(tmp)
        layout = json.loads((SOURCE / "partition-layout.json").read_text())
        with (SOURCE / "system.img").open("rb") as disk:
            for part in layout["system_disk"]["partitions"]:
                disk.seek(part["start_bytes"])
                target = work / (part["name"] + ".img")
                target.write_bytes(disk.read(part["image_bytes"]))
                check(digest(target) == part["sha256"], "Source partition mismatch")
        for name in ("system_ext", "product"):
            print("Rebuilding", name, flush=True)
            rebuild(archive, name, work, args.template)
        dest = work / "guest"
        dest.mkdir()
        tool = ["python3", PRODUCER / "tools/ubd-disk.py"]
        subprocess.run([*tool, "assemble", "--policy", PRODUCER / "support/image/disk-policy.json",
                        "--images-dir", work, "--output-dir", dest], check=True)
        subprocess.run([*tool, "verify", "--hash", "--layout", dest / "partition-layout.json",
                        "--disk", dest / "system.img"], check=True)
        if args.template:
            for path in work.glob("*.files"):
                path.rename(dest / path.name)
        final = BUILD / ("androvia-template" if args.template else "androvia-guest")
        check(not final.exists(), "Move the previous .build/androvia-guest before rebuilding")
        dest.rename(final)


if __name__ == "__main__":
    main()
