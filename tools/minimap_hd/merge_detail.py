"""Add matching native level 1 tiles to an existing HD overview pack."""

import argparse
from hashlib import file_digest
import json
import os
from pathlib import Path
import shutil

MAX_INDEX_ENTRIES = 160_000


def read_index(path, expected_magic):
    with path.open(encoding="ascii") as stream:
        magic, version, span, pixels, dat, spr, count = stream.readline().split()
        if (magic, version, span, pixels) != (expected_magic, "1", "16", "32"):
            raise ValueError(f"Unexpected index format: {path}")
        chunks = {}
        for line in stream:
            level, x, y, floor, name = line.split()
            key = tuple(map(int, (level, x, y, floor)))
            if key in chunks or name != "satellite-%d-%d-%d-%d.png" % key:
                raise ValueError(f"Unexpected chunk in {path}: {line.strip()}")
            chunks[key] = name
        if len(chunks) != int(count):
            raise ValueError(f"Index count does not match the entries in {path}")
        return (dat, spr), chunks


def sha256(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def copy_asset(source, destination):
    try:
        os.link(source, destination)
    except OSError:
        shutil.copyfile(source, destination)


def merge(overview, native, world, items, output):
    metadata = json.loads((overview / "source.json").read_text(encoding="utf-8-sig"))
    if metadata["world_sha256"].lower() != sha256(world) or metadata["items_sha256"].lower() != sha256(items):
        raise ValueError("The overview does not match the provided world and item files")
    signatures, coarse = read_index(overview / "index.txt", "ASTRAHD")
    native_signatures, detail = read_index(native / "index.base.txt", "ASTRAHDBASE")
    if signatures != native_signatures:
        raise ValueError("The overview and native renders use different asset signatures")
    if any(key[0] == 1 for key in coarse) or any(key[0] != 1 for key in detail):
        raise ValueError("Expected a coarse overview and a separate native level 1 index")
    if {key[3] for key in coarse} != {key[3] for key in detail}:
        raise ValueError("The overview and native renders cover different floors")
    count = len(detail) + len(coarse)
    if count > MAX_INDEX_ENTRIES:
        raise ValueError(f"The combined index exceeds {MAX_INDEX_ENTRIES} entries")

    output.mkdir()
    for key, name in detail.items():
        copy_asset(native / f"floor-{key[3]}" / name, output / name)
    for name in coarse.values():
        copy_asset(overview / name, output / name)
    for name in ("minimap.otmm", "city-labels.json"):
        if (overview / name).is_file():
            copy_asset(overview / name, output / name)

    metadata.update(chunks=count, base_chunks=len(detail), total_chunks=count,
                    levels=sorted({key[0] for key in detail | coarse}), max_pixels_per_tile=32)
    (output / "source.json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
    with (output / "index.txt").open("w", encoding="ascii", newline="\n") as stream:
        stream.write(f"ASTRAHD 1 16 32 {' '.join(signatures)} {count}\n")
        for key, name in sorted((detail | coarse).items()):
            stream.write("%d %d %d %d %s\n" % (*key, name))
    print(f"{len(detail):,} detail chunks and {len(coarse):,} overview chunks: {output}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for argument in ("overview", "native", "world", "items", "output"):
        parser.add_argument(argument, type=Path)
    args = parser.parse_args()
    merge(args.overview, args.native, args.world, args.items, args.output)
