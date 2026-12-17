"""Pack Global860 drawing instructions, sprite sequences and distant overview levels."""
from collections import defaultdict
from functools import cache
from hashlib import file_digest
from pathlib import Path
from struct import pack
from sys import argv
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED, ZIP_STORED

SIGNATURES = '1277983123 1277298068'


def write(archive, name, data, compression=ZIP_DEFLATED):
    info = ZipInfo(name)
    info.create_system = 0
    archive.writestr(info, data, compress_type=compression)


def write_tables(archive, output, sequences):
    # Commands reference stable sequence numbers. The optional table contains
    # only additional phases, never the first sprite or drawing instructions.
    base, extra = bytearray(), bytearray()
    for code, ids in enumerate(sequences):
        base += pack('<BI', 1, ids[0])
        if len(ids) > 1:
            extra += pack('<HB' + 'I' * (len(ids) - 1), code, len(ids) - 1, *ids[1:])
    write(archive, 'sequences.bin', base)
    with ZipFile(output, 'x', allowZip64=False) as addon:
        write(addon, 'phases.bin', extra)


def build(source, overview, output, animations):
    if (source / 'signatures.txt').read_text().strip() != SIGNATURES:
        raise ValueError('Expected the Global860 DAT and SPR')
    header, *rows = (overview / 'index.txt').read_text().splitlines()
    if header != f'ASTRAHD 1 16 32 {SIGNATURES} 147505' or len(rows) != 147505:
        raise ValueError('Expected the full Global860 map')
    types = {}
    for line in (source / 'types.txt').read_text().splitlines():
        item, *data = map(int, line.split())
        types[item] = data
    sequences = {}

    @cache
    def pieces(item, px, py, pz):
        w, h, layers, nx, ny, nz, phases, dx, dy, *sprites = types[item]
        stride = w * h * layers * nx * ny * nz
        start = ((pz * ny + py) * nx + px) * layers * h * w
        result = []
        for i in range(w * h * layers):
            ids = tuple(sprites[start + i::stride])
            if len(ids) != phases:
                raise ValueError(item)
            if not any(ids):
                continue
            if len(set(ids)) == 1:
                ids = ids[:1]
            code = sequences.setdefault(ids, len(sequences))
            result.append((dx + i % w * 32, dy + i // w % h * 32, code))
        return result

    with ZipFile(output, 'x', allowZip64=False) as archive:
        index = []
        for z in range(16):
            # Commands retain the original ground, middle and top drawing order.
            chunks = defaultdict(bytearray)
            with (source / f'{z}.txt').open() as stream:
                for line in stream:
                    if not line.strip():
                        continue
                    item, x, y, px, py, pz = map(int, line.split())
                    for dx, dy, code in pieces(item, px, py, pz):
                        sx, sy = x - dx, y - dy
                        for cy in range(sy // 512, (sy + 31) // 512 + 1):
                            for cx in range(sx // 512, (sx + 31) // 512 + 1):
                                if not (0 <= cx < 4096 and 0 <= cy < 4096):
                                    continue
                                chunks[cx, cy] += pack('<hhI', sx - cx * 512, sy - cy * 512, code)
            # One archive entry per 4x4 group keeps ZIP directory overhead small.
            for gx, gy in sorted({(x // 4, y // 4) for x, y in chunks}):
                block = bytearray()
                for i in range(16):
                    commands = chunks.get((gx * 4 + i % 4, gy * 4 + i // 4), b'')
                    block += pack('<I', len(commands))
                    block += commands
                if len(block) > 1024 * 1024:
                    raise ValueError('Oversized block')
                write(archive, f'blocks/{z}-{gx}-{gy}.bin', block)
            for level in (1, 2, 4, 8):
                for x, y in sorted({(x // level, y // level) for x, y in chunks}):
                    index.append(f'{level} {x * level * 16} {y * level * 16} {z}')
            print('Floor', z, len(chunks), 'chunks', len(sequences), 'sequences', flush=True)

        for row in rows:
            level, x, y, z, name = row.split()
            if int(level) >= 16:
                if name != f'satellite-{level}-{x}-{y}-{z}.png':
                    raise ValueError(name)
                write(archive, name, (overview / name).read_bytes(), ZIP_STORED)
                index.append(f'{level} {x} {y} {z}')
        write_tables(archive, animations, sequences)
        write(archive, 'global860.txt', f'GLOBAL860 1 16 32 {SIGNATURES} {len(index)}\n' + '\n'.join(index) + '\n')
    for path in (output, animations):
        with path.open('rb') as file:
            print(path.name, path.stat().st_size, file_digest(file, 'sha256').hexdigest())


if __name__ == '__main__':
    build(*map(Path, argv[1:]))
