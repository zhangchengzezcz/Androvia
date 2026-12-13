#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Sign a locally verified Android disk layout and append its bound GPT disk."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
KEY = ROOT / ".build/androvia-signing.pem"
PUBLIC = ROOT / "Andarium/Andarium/Shared/AndroviaKey.bin"
SSL = os.environ.get("OPENSSL", "/opt/homebrew/opt/openssl@3/bin/openssl")
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("guest", type=Path, nargs="?")
parser.add_argument("output", type=Path, nargs="?")
args = parser.parse_args()
if not KEY.exists():
    if PUBLIC.exists():
        raise SystemExit("Signing key missing. Restore your original private key.")
    os.umask(0o077)
    subprocess.run([SSL, "genpkey", "-algorithm", "Ed25519", "-out", KEY], check=True)
pub = subprocess.check_output([SSL, "pkey", "-in", KEY, "-pubout", "-outform", "DER"])[-32:]
if PUBLIC.exists() and pub != PUBLIC.read_bytes():
    raise SystemExit("Key mismatch")
PUBLIC.write_bytes(pub)
if args.guest is None and args.output is None:
    raise SystemExit(0)
if not args.output or args.output.exists():
    raise SystemExit("Specify a new .orbito output path")
disk = args.guest / "system.img"
layout = args.guest / "partition-layout.json"
subprocess.run(["python3", ROOT / "android/lineage-24/tools/ubd-disk.py", "verify",
                "--hash", "--policy", ROOT / "android/lineage-24/support/image/disk-policy.json", "--layout", layout, "--disk", disk], check=True)
data = layout.read_bytes()
if not 0 < len(data) <= 65536 or json.loads(data)["system_disk"]["size_bytes"] != disk.stat().st_size:
    raise SystemExit("Invalid layout or disk")
signature = subprocess.check_output([SSL, "pkeyutl", "-sign", "-rawin", "-inkey", KEY, "-in", layout])
with tempfile.TemporaryDirectory(dir=args.output.parent) as staging:
    temp = Path(staging) / "package"
    with temp.open("wb") as output, disk.open("rb") as source:
        output.write(b"ORBITO01" + len(data).to_bytes(4, "big") + signature + data)
        shutil.copyfileobj(source, output, 1024 * 1024)
    os.link(temp, args.output)
