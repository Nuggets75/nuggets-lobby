"""XACT sound banks for FA (tool version 43): one in-memory wave bank of MS-ADPCM mono
waves, and a sound bank with one simple cue per wave.

The cue name hash the engine uses is not known: every hash bucket points at cue 0 and the
name index chains every cue, so a lookup walks the names (the trick the Minecraft and
Medieval mods' banks use). CRC-16/X-25 over bytes 18 to the end.
"""
import struct

import numpy as np

COEF1 = [256, 512, 0, 192, 240, 460, 392]
COEF2 = [0, -256, 0, 64, 0, -208, -232]
ADAPT = [230, 230, 230, 230, 307, 409, 512, 614, 768, 614, 512, 409, 307, 230, 230, 230]
BLOCK = 262            # bytes per block (mono): 7 header bytes + 255 bytes of nibbles
SAMPLES = 512          # samples per block
ALIGN_FIELD = BLOCK - 22


def _div256(v):
    # C division (toward zero), as the reference decoders do
    return v // 256 if v >= 0 else -((-v) // 256)


def _clamp16(v):
    return -32768 if v < -32768 else (32767 if v > 32767 else v)


def _encode_block(x, pred):
    """x: 512 ints. Returns (bytes, squared error)."""
    c1, c2 = COEF1[pred], COEF2[pred]
    s2, s1 = int(x[0]), int(x[1])
    # a first step size from the first residuals
    guess = abs(int(x[2]) - _div256(s1 * c1 + s2 * c2)) if len(x) > 2 else 16
    delta = max(16, guess // 4)
    out = bytearray(struct.pack('<BhHh', pred, delta, 0, 0))
    struct.pack_into('<hh', out, 3, s1, s2)
    nibbles = []
    err = 0
    for i in range(2, SAMPLES):
        p = _div256(s1 * c1 + s2 * c2)
        target = int(x[i])
        n = (target - p) // delta if delta else 0
        # round to nearest
        r = target - p - n * delta
        if r * 2 >= delta:
            n += 1
        if n > 7:
            n = 7
        elif n < -8:
            n = -8
        s = _clamp16(p + n * delta)
        err += (s - target) * (s - target)
        s2, s1 = s1, s
        delta = (ADAPT[n & 15] * delta) >> 8
        if delta < 16:
            delta = 16
        nibbles.append(n & 15)
    for i in range(0, len(nibbles), 2):
        out.append((nibbles[i] << 4) | nibbles[i + 1])
    return bytes(out), err


def encode_adpcm(samples):
    """samples: int16 numpy array. Returns (data bytes, sample count)."""
    n = len(samples)
    blocks = (n + SAMPLES - 1) // SAMPLES
    padded = np.zeros(blocks * SAMPLES, dtype=np.int64)
    padded[:n] = samples
    data = bytearray()
    for b in range(blocks):
        x = [int(v) for v in padded[b * SAMPLES:(b + 1) * SAMPLES]]
        if not any(x):
            best = _encode_block(x, 0)[0]
        else:
            best, best_err = None, None
            for pred in range(7):
                enc, err = _encode_block(x, pred)
                if best_err is None or err < best_err:
                    best, best_err = enc, err
        assert len(best) == BLOCK, len(best)
        data += best
    return bytes(data), n


def decode_adpcm(data):
    """MS-ADPCM mono, 262-byte blocks -> list of ints."""
    out = []
    for b in range(0, len(data), BLOCK):
        blk = data[b:b + BLOCK]
        pred, delta, s1, s2 = struct.unpack_from('<Bhhh', blk, 0)
        c1, c2 = COEF1[pred], COEF2[pred]
        out.append(s2)
        out.append(s1)
        for byte in blk[7:]:
            for n in (byte >> 4, byte & 15):
                sn = n - 16 if n >= 8 else n
                p = _div256(s1 * c1 + s2 * c2)
                s = _clamp16(p + sn * delta)
                s2, s1 = s1, s
                out.append(s)
                delta = (ADAPT[n] * delta) >> 8
                if delta < 16:
                    delta = 16
    return out


def crc_x25(data):
    crc = 0xffff
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0x8408
            else:
                crc >>= 1
    return crc ^ 0xffff


def mini_format(rate):
    # tag 2 (ADPCM), 1 channel, rate, block align field, bits 0
    return 2 | (1 << 2) | (rate << 5) | (ALIGN_FIELD << 23)


FILETIME = 0x01dd625b33bc322e      # fixed, so an unchanged bank rebuilds byte for byte


def write_xwb(path, bank_name, waves, rate):
    """waves: list of (adpcm bytes, sample count)."""
    count = len(waves)
    meta = bytearray()
    data = bytearray()
    for i, (blob, nsamp) in enumerate(waves):
        while len(data) % 4:
            data.append(0)
        meta += struct.pack('<IIIIII', nsamp << 4, mini_format(rate), len(data), len(blob), 0, 0)
        data += blob
    header_len = 12 + 5 * 8
    bankdata_off = header_len
    bankdata_len = 96
    meta_off = bankdata_off + bankdata_len
    data_off = meta_off + len(meta)
    out = bytearray()
    out += b'WBND' + struct.pack('<II', 43, 42)
    out += struct.pack('<II', bankdata_off, bankdata_len)
    out += struct.pack('<II', meta_off, len(meta))
    out += struct.pack('<II', data_off, 0)
    out += struct.pack('<II', 0, 0)
    out += struct.pack('<II', data_off, len(data))
    name = bank_name.encode('ascii')
    out += struct.pack('<II', 0x00080000, count) + name.ljust(64, b'\0')
    out += struct.pack('<IIII', 24, 64, 4, 0) + struct.pack('<Q', FILETIME)
    assert len(out) == meta_off
    out += meta
    out += data
    with open(path, 'wb') as f:
        f.write(out)


def write_xsb(path, bank_name, cue_names, volume=0xb4):
    """One simple cue per wave, in order: cue i plays wave i of the bank of the same name."""
    n = len(cue_names)
    buckets = max(16, n)
    name = bank_name.encode('ascii')
    wavebank_names_off = 0x8a
    sounds_off = wavebank_names_off + 64
    simple_off = sounds_off + 12 * n
    hash_off = simple_off + 5 * n
    hashvals_off = hash_off + 2 * buckets
    names_off = hashvals_off + 6 * n
    names = b''.join(c.encode('ascii') + b'\0' for c in cue_names)
    out = bytearray(b'SDBK')
    out += struct.pack('<HHH', 43, 43, 0)
    out += struct.pack('<Q', FILETIME)
    out += struct.pack('<B', 1)
    out += struct.pack('<HHHHBHHH', n, 0, 0, buckets, 1, n, len(names), 0)
    assert len(out) == 0x22
    out += struct.pack('<IIIIIIIIII', simple_off, 0xffffffff, names_off, 0xffffffff, 0xffffffff, 0xffffffff,
                       wavebank_names_off, hash_off, hashvals_off, sounds_off)
    out += name.ljust(64, b'\0')
    assert len(out) == wavebank_names_off
    out += name.ljust(64, b'\0')
    for i in range(n):
        out += struct.pack('<BHBhBHHB', 0, 1, volume, 0, 0, 12, i, 0)
    for i in range(n):
        out += struct.pack('<BI', 4, sounds_off + 12 * i)
    for b in range(buckets):
        out += struct.pack('<H', 0)
    off = names_off
    for i, c in enumerate(cue_names):
        nxt = i + 1 if i + 1 < n else 0xffff
        out += struct.pack('<IH', off, nxt)
        off += len(c) + 1
    out += names
    struct.pack_into('<H', out, 8, crc_x25(out[18:]))
    with open(path, 'wb') as f:
        f.write(out)


def read_xsb(path):
    """Cue names in hash-chain order from bucket 0, and the CRC check."""
    d = open(path, 'rb').read()
    crc_ok = struct.unpack_from('<H', d, 8)[0] == crc_x25(d[18:])
    n = struct.unpack_from('<H', d, 0x13)[0]
    hash_off, vals_off = struct.unpack_from('<II', d, 0x3e)
    first = struct.unpack_from('<H', d, hash_off)[0]
    names = []
    i = first
    while i != 0xffff and len(names) <= n:
        off, nxt = struct.unpack_from('<IH', d, vals_off + 6 * i)
        names.append(d[off:d.index(b'\0', off)].decode())
        i = nxt
    return names, crc_ok


def read_xwb(path):
    d = open(path, 'rb').read()
    segs = [struct.unpack_from('<II', d, 12 + 8 * i) for i in range(5)]
    count = struct.unpack_from('<I', d, segs[0][0] + 4)[0]
    out = []
    for i in range(count):
        fd, fmt, po, pl, ls, lt = struct.unpack_from('<IIIIII', d, segs[1][0] + 24 * i)
        rate = (fmt >> 5) & 0x3ffff
        out.append({'samples': fd >> 4, 'rate': rate, 'tag': fmt & 3, 'ch': (fmt >> 2) & 7,
                    'align': ((fmt >> 23) & 0xff) + 22, 'data': d[segs[4][0] + po:segs[4][0] + po + pl]})
    return out


def rename_bank(xsb_path, xwb_path, new_name, out_dir):
    """Copies a bank pair under another name: the files and the names inside them (the sound
    bank's own name, the wave bank it plays from, the wave bank's name), with a new CRC.
    FAF mounts no mod's sounds folder that has a .xwb of the same file name as another mod's."""
    import os
    name = new_name.encode('ascii').ljust(64, b'\0')
    assert len(name) == 64
    xsb = bytearray(open(xsb_path, 'rb').read())
    assert xsb[:4] == b'SDBK'
    xsb[0x4a:0x4a + 64] = name
    banks = xsb[0x1b]
    table = struct.unpack_from('<I', xsb, 0x3a)[0]
    for i in range(banks):
        xsb[table + 64 * i:table + 64 * (i + 1)] = name
    struct.pack_into('<H', xsb, 8, crc_x25(xsb[18:]))
    xwb = bytearray(open(xwb_path, 'rb').read())
    assert xwb[:4] == b'WBND'
    bankdata = struct.unpack_from('<I', xwb, 12)[0]
    xwb[bankdata + 8:bankdata + 8 + 64] = name
    with open(os.path.join(out_dir, new_name + '.xsb'), 'wb') as f:
        f.write(xsb)
    with open(os.path.join(out_dir, new_name + '.xwb'), 'wb') as f:
        f.write(xwb)
