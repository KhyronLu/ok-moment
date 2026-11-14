#!/usr/bin/env python3
"""Check the frozen LumaQ source assets without loading untrusted checkpoints."""
import hashlib
import json
from pathlib import Path


def main():
    root = Path(__file__).resolve().parents[1] / "models" / "lumaq-w001"
    manifest = json.loads((root / "manifest.json").read_text())
    for item in manifest["files"]:
        path = root / item["path"]
        data = path.read_bytes()
        if len(data) != item["size"] or hashlib.sha256(data).hexdigest() != item["sha256"]:
            raise SystemExit(f"Model asset verification failed: {item['path']}")
    print(f"Verified {len(manifest['files'])} frozen LumaQ files")


if __name__ == "__main__":
    main()
