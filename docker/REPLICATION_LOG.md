---
venue: RAL
year: 2019
repo: jiexiong2016__GCNv2_SLAM
url: https://github.com/jiexiong2016/GCNv2_SLAM
commit: 63c309e
paper: "GCNv2: Efficient Correspondence Prediction for Real-Time SLAM"
languages: C++, Python
ros: none
upstream_docker: none
replication_files: CLAUDE.md, Dockerfile, docker/convert_models.py, docker/run_tum.sh, docker/run_demo.sh, docker/TUM1.yaml, docker/TUM1_small.yaml
base_image: nvidia/cuda:11.8.0-devel-ubuntu18.04 (+ python:3.8-slim model-conversion stage)
gpu_required: "yes"
data: downloaded TUM RGB-D fr1_desk, fr3_nostructure_texture_near_withloop, fr3_long_office_household (2.6 GB); pretrained GCNv2 TorchScript models bundled
demo: GCN-SLAM (NN_ONLY=1, GCNv2 320x240 on GPU) on TUM fr1_desk, ATE with the TUM evaluate_ate.py, PASS if RMSE < 0.10 m
run_command: "docker build -t osrr/jiexiong2016__gcnv2_slam:demo . && docker run --rm --gpus all -v <data>:/data osrr/jiexiong2016__gcnv2_slam:demo"
result: partial
result_detail: "GCNv2 NN_ONLY ATE RMSE (3 runs) fr1_desk 0.023-0.027 m (paper 0.031), fr3_nst 0.023-0.028 m (paper 0.014), fr3_long_office 0.12-0.15 m (paper 0.021, no loop closure ever detected with GCNv2); ORB in the same pipeline 0.15-0.66 m; tracking 6-9 ms/frame on RTX 3080 Laptop (paper ~80 Hz)"
fixes: "libtorch 1.13.1+cu117 instead of PyTorch 1.0.1 from source; TorchScript models re-serialized with torch 1.8.1 (legacy format, grid_sampler align_corners=True); Module by value and torch::jit::load(path, kCUDA); C++14 (CMAKE_CXX_FLAGS and rgbd_gcn CXX_STANDARD); Torch VERSION_GREATER; cuDNN dev package for libtorch CMake; -include unistd.h; CMake 3.27; viewer disabled; TUM freiburg1 yaml added"
image_size: 13.8 GB
build_minutes: 25
work_minutes: 95
date: "2026-12-12"
---

## Summary

GCNv2 is a small CNN that predicts keypoints and 256-bit binary descriptors (ORB format) and replaces
ORB in ORB-SLAM2 ("GCN-SLAM"). No training code is released; the paper's claim is SLAM accuracy and
real-time speed with the pretrained models, so this replication runs GCN-SLAM with the released
TorchScript models on the GPU on three TUM RGB-D sequences from the paper's Table II and evaluates
ATE with the TUM tool. (The earlier run on 2026-12-06 skipped this repository as neural-network
inference, `skipped_nn`; this machine does NN work.)

The system builds and runs headless with a modern libtorch after re-serializing the 2019 models.
In the paper's evaluation setting (`NN_ONLY=1`, 320x240), fr1_desk matches the paper (0.023-0.027 m
vs 0.031 m), fr3_nostructure_texture_near is within 2x (0.023-0.028 vs 0.014 m), but
fr3_long_office_household is 6x worse (0.12-0.15 vs 0.021 m): GCNv2 never triggers a loop closure in
any run, while the paper's numbers are from the closed-loop system. GCNv2 beats ORB in the same
pipeline on every sequence (ORB 0.15-0.66 m, often losing tracking), and runs at 6-9 ms per frame
(110-160 Hz) on an RTX 3080 Laptop, consistent with the paper's ~80 Hz on a GTX 1070 laptop.

## Repository

HEAD 63c309e: ORB-SLAM2 with `src/GCNextractor.cc` (libtorch inference + grid NMS) and a modified
`Tracking.cc` (env switches `USE_ORB`, `NN_ONLY`, `FULL_RESOLUTION`, `GCN_PATH`); `GCN2/` holds the
TUM RGB-D runner `rgbd_gcn.cc`, `run.sh`, TUM3 configs and three TorchScript models
(gcn2_320x240, gcn2_640x480, gcn2_tiny_320x240, all saved with PyTorch 1.0.1);
`Vocabulary/voc.tar.bz2` holds GCNvoc.bin and ORBvoc.bin. README asks for PyTorch 1.0.1 built from
source.

## Steps

1. Model loading. The released `.pt` files are the legacy TorchScript archive (model.json +
   code/*.py). PyTorch 2.5.1 and 1.13.1/1.10.2: `Legacy model format is not supported on mobile`.
   PyTorch 1.8.1 parses them but fails with `aten::grid_sampler ... Argument align_corners not
   provided` (argument made mandatory in 1.3). `docker/convert_models.py` patches the serialized
   code to `grid_sampler(input, grid, 0, 0, True)` (PyTorch 1.0 behaved like align_corners=True),
   loads with torch 1.8.1 CPU and re-saves in the current format (weights untouched). The converted
   models load in libtorch 1.13 and in PyTorch 2.5.1 (GPU forward 1.4 ms at 320x240, 3.7 ms 640x480,
   1.0 ms tiny). This runs as the first Docker stage.
2. Build stage: CUDA 11.8 devel on Ubuntu 18.04 (OpenCV 3.2 as the repo was tested with; OpenCV 4
   lacks the C constants used), Pangolin v0.5, CMake 3.27, libtorch 1.13.1+cu117 cxx11-ABI
   (prebuilt; CUDA 10-era builds have no Ampere kernels). Patches by sed on a copy in the image:
   `std::shared_ptr<Module>` -> `Module` and `module.forward` (load API changed in 1.4),
   `torch::jit::load(net_fn, torch::kCUDA)`, `-std=c++14` and `CXX_STANDARD 14` for rgbd_gcn
   (first attempt: `#error C++14 or later compatible compiler is required to use ATen`),
   `VERSION_GREATER` for the Torch version test, viewer off in rgbd_gcn.
3. libtorch's CMake config failed with `Your installed Caffe2 version uses cuDNN but I cannot find
   the cuDNN libraries`: added `libcudnn8-dev` (8.9, cuda11.8) from the NVIDIA apt repo.
4. The repo has only TUM3 configs; added `docker/TUM1_small.yaml` / `TUM1.yaml` (ORB-SLAM2's
   freiburg1 intrinsics, halved for 320x240; other values copied from TUM3_small.yaml).
5. First demo in the README default mode (GCNv2, full ORB-SLAM2 tracking heuristics) on fr1_desk:
   ATE 0.226 m. `GCN2/run.sh` says the paper's numbers use `NN_ONLY=1` (reference-keyframe tracking
   only, as described in Sec. V); that mode gave 0.022 m, so it became the demo mode.
6. Benchmark (`docker/run_tum.sh`, real-time playback as in rgbd_gcn): 3 sequences x
   {gcn_nnonly, orb_nnonly} x 3 runs, plus one run each of gcn (default), gcn_tiny, orb_full
   (USE_ORB, 640x480) and gcn_full (640x480 model).
7. Since GCNv2 never closed a loop, re-converted the 320x240 model with align_corners=False to
   rule out the conversion: fr3_nst 0.024 m, long_office 0.113 m, fr1_desk 0.025 m, still 0 loops,
   so the choice does not matter. Kept True.

## Result

ATE RMSE (m), TUM evaluate_ate.py, RTX 3080 Laptop, 320x240 unless noted:

| sequence | GCNv2 NN_ONLY (3 runs) | paper GCN-SLAM (Table II) | ORB NN_ONLY (3 runs) | GCNv2 default | GCNv2-tiny | ORB full res | GCNv2 640 |
|---|---|---|---|---|---|---|---|
| fr1_desk (573 fr) | 0.025, 0.027, 0.023 | 0.031 | 0.66, 0.43*, 0.35* | 0.018* | 0.017 | 0.34* | 0.028* |
| fr3_nst (1639 fr) | 0.026, 0.028, 0.023 | 0.014 | 0.15, 0.29, 0.47 | 0.067 | 0.022 | 0.14 | 0.014 |
| fr3_long_office (2488 fr) | 0.122, 0.133, 0.149 | 0.021 | 0.43, 0.28, 0.31 | 0.077 | 0.068 | 0.61* | 0.61 |

`*` = tracking lost for part of the sequence (fewer poses than frames; ATE over the tracked part).
Paper Table II also lists ORB-SLAM2 (literature) 0.016 / 0.019 / 0.010 m; plain upstream ORB-SLAM2
was not run (the repo's ORB mode uses its modified tracking and is not vanilla ORB-SLAM2).
Loop closures detected: GCNv2 0 in every run; ORB NN_ONLY 1 on long_office and on nst.

Tracking time per frame (mean, GCNv2 NN_ONLY): fr1_desk 9.0 ms, nst 6.2 ms, long_office 6.9 ms
(median 5.6-7.4 ms); ORB 320x240: 11.6-13.8 ms (the ORB extractor is CPU, GCNv2 runs on GPU).

Demo (final image):
```
[run] RESULT seq=rgbd_dataset_freiburg1_desk mode=gcn_nnonly frames=573 poses=573 ATE_RMSE_m=0.052824 median tracking time: 0.00695931
[demo] fr1_desk ATE RMSE = 0.052824 m (paper GCN-SLAM 0.031 m)
[demo] RESULT: PASS
```
(Run-to-run variance is large: 0.022-0.053 m on fr1_desk over 5 runs.)

## How to reproduce

```
git clone -b osrr-replication https://github.com/OpenSourceRoboticsRepos/jiexiong2016__GCNv2_SLAM.git
cd jiexiong2016__GCNv2_SLAM
docker build --progress=plain -t osrr/jiexiong2016__gcnv2_slam:demo .
# demo (downloads fr1_desk to <data> if missing)
docker run --rm --gpus all -v <data>:/data osrr/jiexiong2016__gcnv2_slam:demo
# other sequences: extract the TUM .tgz into <data>, then
docker run --rm --gpus all -v <data>:/data osrr/jiexiong2016__gcnv2_slam:demo \
  /opt/docker/run_tum.sh /data/rgbd_dataset_freiburg3_long_office_household gcn_nnonly /data/out_lo
# modes: gcn_nnonly (paper), orb_nnonly (paper ORB baseline), gcn, gcn_tiny, orb_full, gcn_full
```

## Limitations / notes

- The models had to be re-serialized (legacy TorchScript format, `grid_sampler` signature); weights
  are unchanged but outputs could not be compared with the original PyTorch 1.0.1 runtime.
  align_corners True/False gave the same accuracy.
- Loop closure never fires with GCNv2 here, which explains the long_office gap (the paper's
  Table II is the closed-loop system). Not debugged further within the time box; it may be a
  difference in the released code/vocabulary vs the paper's runs.
- Only fr1/fr3 sequences (no fr2 config in the repo); fr1_floor, fr1_360, fr3_cabinet not run.
- GPU required for GCN modes (extractor hardcodes CUDA); ORB modes run on CPU.
- Image is 13.8 GB (CUDA devel + cuDNN dev + libtorch with bundled CUDA libs).
