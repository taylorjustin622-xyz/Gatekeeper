#!/usr/bin/env python3
"""Writes export_manifest.json: the md5 of every game data and art file as shipped.
The Studio's Export tool compares a game folder against it to find what was changed on the phone.
    python3 tools/gen_manifest.py        (run before every commit; the pre-commit hook does it)"""
import hashlib
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIRS = ["data", "assets"]
SKIP_EXT = (".import", ".uid")


def files():
    for d in DIRS:
        for base, _, names in os.walk(os.path.join(ROOT, d)):
            for n in names:
                if n.endswith(SKIP_EXT) or n.startswith("."):
                    continue
                full = os.path.join(base, n)
                yield os.path.relpath(full, ROOT).replace(os.sep, "/"), full


def history():
    """md5s of every version of every data/art file ever committed, so an old copy of the game
    isn't mistaken for the player's own edits."""
    import subprocess
    known = {}
    log = subprocess.run(["git", "-C", ROOT, "log", "--all", "--pretty=format:", "--raw", "--no-abbrev", "--no-renames",
                          "--", *DIRS], capture_output=True, text=True).stdout
    blobs = {}
    for line in log.splitlines():
        if not line.startswith(":"):
            continue
        meta, path = line.split("\t", 1)
        sha = meta.split()[3]
        if set(sha) == {"0"} or path.endswith(SKIP_EXT):
            continue
        blobs.setdefault(sha, set()).add(path)
    shas = list(blobs)
    if shas:
        p = subprocess.Popen(["git", "-C", ROOT, "cat-file", "--batch"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        out, _ = p.communicate(("\n".join(shas) + "\n").encode())
        i = 0
        for sha in shas:
            header_end = out.index(b"\n", i)
            size = int(out[i:header_end].split()[2])
            data = out[header_end + 1: header_end + 1 + size]
            i = header_end + 1 + size + 1
            md5 = hashlib.md5(data).hexdigest()
            for path in blobs[sha]:
                known.setdefault(path, set()).add(md5)
    return {k: sorted(v) for k, v in known.items()}


def main():
    out = {}
    for rel, full in sorted(files()):
        out[rel] = hashlib.md5(open(full, "rb").read()).hexdigest()
    known = history()
    for rel, md5 in out.items():
        known[rel] = sorted(set(known.get(rel, [])) | {md5})
    json.dump({"files": out, "known": known}, open(os.path.join(ROOT, "export_manifest.json"), "w"),
              separators=(",", ":"), sort_keys=True)
    print("export_manifest.json: %d files, %d known versions" % (len(out), sum(len(v) for v in known.values())))


if __name__ == "__main__":
    main()
