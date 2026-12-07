#!/usr/bin/env python3
"""Print a JSON manifest of a directory tree: file count, byte total, per-kind
counts and one SHA-256 over every (relative path, size). Used to prove that the
tree embedded in the IPA is byte-for-byte the tree that was staged."""
import hashlib
import json
import os
import sys
from collections import Counter


def manifest(root):
    h = hashlib.sha256()
    kinds, files, total = Counter(), 0, 0
    entries = []
    for dp, dn, fn in os.walk(root):
        dn.sort()
        for name in fn:
            p = os.path.join(dp, name)
            if os.path.islink(p):
                continue
            rel = os.path.relpath(p, root).replace(os.sep, "/")
            entries.append((rel, os.path.getsize(p)))
    entries.sort()
    for rel, size in entries:
        h.update(("%s\t%d\n" % (rel, size)).encode("utf-8"))
        files += 1
        total += size
        kinds[os.path.splitext(rel)[1].lower() or "(none)"] += 1
    return {"files": files, "bytes": total, "sha256": h.hexdigest(), "by_extension": dict(kinds.most_common())}


if __name__ == "__main__":
    if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
        sys.exit("usage: tree_manifest.py DIR")
    print(json.dumps(manifest(sys.argv[1]), indent=2, sort_keys=True))
