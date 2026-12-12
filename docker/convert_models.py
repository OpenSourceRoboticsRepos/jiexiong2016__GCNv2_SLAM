#!/usr/bin/env python3
"""Convert the 2019 (PyTorch 1.0.1, legacy model.json format) GCNv2 TorchScript files so that a
current libtorch can load them.

Two problems with the released files:
 1. libtorch >= 1.10 no longer reads the legacy TorchScript archive format
    ("Legacy model format is not supported on mobile").
 2. The traced graph calls aten::grid_sampler(input, grid, 0, 0) without align_corners, which
    became a required argument in PyTorch 1.3.  PyTorch 1.0 behaved like align_corners=True.

So: patch the serialized code to pass align_corners=True (the 1.0 behaviour), load it with
torch 1.8.1 (last versions that still read the legacy format) and re-save it in the current
format.  Weights are not touched.
Usage: python convert_models.py <in.pt> <out.pt>
"""
import re, sys, zipfile, tempfile, os
import torch

src, dst = sys.argv[1], sys.argv[2]
tmp = tempfile.NamedTemporaryFile(suffix=".pt", delete=False).name
n = 0
with zipfile.ZipFile(src) as zi, zipfile.ZipFile(tmp, "w", zipfile.ZIP_STORED) as zo:
    for item in zi.infolist():
        data = zi.read(item.filename)
        if "/code/" in item.filename and item.filename.endswith(".py"):
            txt, k = re.subn(r"torch\.grid_sampler\(input, grid, 0, 0\)",
                             "torch.grid_sampler(input, grid, 0, 0, True)", data.decode())
            n += k
            data = txt.encode()
        zo.writestr(item, data)
assert n == 1, "expected exactly one grid_sampler call, got %d" % n
m = torch.jit.load(tmp, map_location="cpu")
torch.jit.save(m, dst)
os.remove(tmp)
print("converted", src, "->", dst, "(torch", torch.__version__ + ")")
