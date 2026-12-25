#!/usr/bin/env python3
"""Write a REPRODUCIBLE .tar.gz of a directory: the same files give the same bytes.

Usage: reproducible_tgz.py <source-dir> <output.tar.gz>

Why reproducible: the archive is what `copy` compares against the one already on the host, so it
must change exactly when a file's name, content or executable bit changes, and never otherwise.
A plain `tar czf` embeds mtimes, owners, the walk order and gzip's own timestamp, and would differ
on every run — every stage would report `changed` and re-extract for nothing.

Python's tarfile rather than GNU tar's --sort/--mtime/--owner flags, which the BSD tar on a macOS
controller does not have; the interpreter running the playbook is always there.
"""
import gzip
import io
import os
import sys
import tarfile


def main(src, out):
    src = os.path.realpath(src)
    entries = []
    for root, dirs, files in os.walk(src):
        dirs.sort()
        for name in sorted(files):
            entries.append(os.path.join(root, name))

    # THE SAFETY NET. The staged tree is REPLACED by whatever this archive holds, so an empty one
    # — a mistyped or missing source path walks to nothing — would wipe the staging area. Refuse,
    # and the play stops before anything on the host is touched.
    if not entries:
        sys.exit("reproducible_tgz: no files under %s; refusing to build an empty archive" % src)

    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.GNU_FORMAT) as tar:
        for path in entries:
            rel = os.path.relpath(path, src)
            info = tar.gettarinfo(path, arcname=rel)
            info.mtime = 0
            info.uid = info.gid = 0
            info.uname = info.gname = ""
            # Content and the executable bit are what matter; the source tree's other mode bits
            # are an accident of checkout and umask.
            info.mode = 0o755 if info.mode & 0o111 else 0o644
            with open(path, "rb") as fh:
                tar.addfile(info, fh)

    with open(out, "wb") as fh:
        # mtime=0 and no filename: gzip otherwise stamps both into its header.
        with gzip.GzipFile(filename="", mode="wb", fileobj=fh, mtime=0) as gz:
            gz.write(raw.getvalue())


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: reproducible_tgz.py <source-dir> <output.tar.gz>")
    main(sys.argv[1], sys.argv[2])
