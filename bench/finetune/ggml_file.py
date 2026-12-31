"""Reads and writes ggml Whisper files, in 16 bits and in Q8_0, the 8-bit format.

    ggml_file.py quantise MODEL.bin TEMPLATE-q8_0.bin RESULT.bin
    ggml_file.py compare  ONE.bin OTHER.bin

A new file is written into the shape of an existing one: the same header, sound filters,
vocabulary, tensor order and tensor types. Only the numbers change. So a file made from the
official `ggml-small.en-q8_0.bin` has everything a reader of that file expects, and
quantising the unchanged model must give that official file back, byte for byte.

Q8_0 stores 32 weights together: one 16-bit scale, then 32 signed bytes. A weight is
its byte times the scale.
"""
import hashlib
import math
import pathlib
import struct
import sys

import numpy as np

F32, F16, Q8_0 = 0, 1, 8
BLOCK = np.dtype([("scale", "<f2"), ("weights", "i1", 32)])


def quantise(values):
    """ggml's own rounding: halves go away from zero, and the scale is the largest weight over 127."""
    blocks = np.asarray(values, np.float32).reshape(-1, 32)
    scale = np.abs(blocks).max(1) / np.float32(127)
    with np.errstate(divide="ignore"):
        inverse = np.where(scale > 0, np.float32(1) / scale, np.float32(0)).astype(np.float32)
    scaled = blocks * inverse[:, None]
    out = np.empty(len(blocks), BLOCK)
    out["scale"] = scale
    out["weights"] = np.trunc(scaled + np.copysign(np.float32(0.5), scaled))
    return out


def tensors(data):
    """Yields (name, shape, type, first byte, last byte) of every tensor."""
    at = 48
    mels, bins = struct.unpack_from("<2i", data, at)
    at += 8 + 4 * mels * bins
    count, = struct.unpack_from("<i", data, at)
    at += 4
    for _ in range(count):
        at += 4 + struct.unpack_from("<i", data, at)[0]
    while at < len(data):
        dimensions, name_size, kind = struct.unpack_from("<3i", data, at)
        shape = struct.unpack_from(f"<{dimensions}i", data, at + 12)[::-1]
        at += 12 + 4 * dimensions
        name = data[at:at + name_size].decode()
        at += name_size
        count = math.prod(shape)
        size = {F32: 4 * count, F16: 2 * count, Q8_0: count // 32 * BLOCK.itemsize}[kind]
        yield name, shape, kind, at, at + size
        at += size


def read(path):
    """Every tensor as 32-bit numbers."""
    data = pathlib.Path(path).read_bytes()
    out = {}
    for name, shape, kind, start, end in tensors(data):
        if kind == Q8_0:
            blocks = np.frombuffer(data[start:end], BLOCK)
            values = blocks["weights"].astype(np.float32) * blocks["scale"].astype(np.float32)[:, None]
        else:
            values = np.frombuffer(data[start:end], "<f4" if kind == F32 else "<f2").astype(np.float32)
        out[name] = values.reshape(shape)
    return out


def write(template, values, path):
    """`template` again, with the numbers of `values`. Every tensor must be there, in the same shape."""
    data = bytearray(pathlib.Path(template).read_bytes())
    left = set(values)
    for name, shape, kind, start, end in list(tensors(data)):
        new = np.asarray(values[name], np.float32).reshape(shape)
        if not np.isfinite(new).all():
            raise ValueError(f"{name} holds a number that is not finite")
        packed = quantise(new) if kind == Q8_0 else new.astype("<f4" if kind == F32 else "<f2")
        data[start:end] = packed.tobytes()
        left.remove(name)
    if left:
        raise ValueError(f"the template has no place for {sorted(left)[:3]}")
    partial = pathlib.Path(f"{path}.part")
    partial.write_bytes(data)
    partial.rename(path)
    return hashlib.sha256(data).hexdigest()


def largest_error(one, other):
    """The largest difference between two files, as a share of the largest weight of that tensor."""
    one, other = read(one), read(other)
    assert one.keys() == other.keys(), "the files do not hold the same tensors"
    return max((float(np.abs(one[n] - other[n]).max() / (np.abs(one[n]).max() + 1e-9)), n) for n in one)


if __name__ == "__main__":
    if sys.argv[1:2] == ["quantise"] and len(sys.argv) == 5:
        print(write(sys.argv[3], read(sys.argv[2]), sys.argv[4]))
    elif sys.argv[1:2] == ["compare"] and len(sys.argv) == 4:
        print("largest difference: %.4f, in %s" % largest_error(*sys.argv[2:]))
    else:
        sys.exit(__doc__)
