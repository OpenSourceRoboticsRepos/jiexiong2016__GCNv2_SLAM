# CLAUDE.md

## What this is

GCNv2-SLAM (Tang, Ericson, Folkesson, Jensfelt, RA-L 2019, "GCNv2: Efficient Correspondence
Prediction for Real-Time SLAM"). ORB-SLAM2 (RGB-D) with the ORB extractor replaced by GCNv2, a small
CNN that outputs keypoints and 256-bit binary descriptors (same format as ORB), run through libtorch.
No training code; pretrained TorchScript models in `GCN2/` (`gcn2_320x240.pt`, `gcn2_640x480.pt`,
`gcn2_tiny_320x240.pt`) and a GCN bag-of-words vocabulary in `Vocabulary/voc.tar.bz2`
(`GCNvoc.bin`, `ORBvoc.bin`).

## Build (upstream)

`build.sh`: DBoW2, g2o (Thirdparty), unpack vocabularies, then CMake with
`-DTORCH_PATH=<pytorch>/torch/share/cmake/Torch`. Needs OpenCV 3.x, Eigen3, Pangolin, libtorch
(README: PyTorch 1.0.1 built from source). Output: `lib/libORB_SLAM2.so`, `GCN2/rgbd_gcn`.

## Run

`GCN2/run.sh`: `GCN_PATH=<model.pt> ./rgbd_gcn <voc> <settings.yaml> <TUM seq dir> <associations>`.
Environment switches (read with getenv):
- `GCN_PATH` model file; `USE_ORB=1` use ORB features instead (with `ORBvoc.bin`);
- `FULL_RESOLUTION=1` 640x480 (otherwise images are resized to 320x240, use `TUM3_small.yaml`);
- `NN_ONLY=1` reference-keyframe tracking only (paper's comparison setting).
Writes `CameraTrajectory.txt` / `KeyFrameTrajectory.txt` (TUM format) and prints median/mean
tracking time.

## Architecture

- `src/GCNextractor.cc`: resizes grey image, runs the TorchScript model on CUDA, NMS on a grid,
  returns cv::KeyPoints + 32-byte descriptors. `src/Tracking.cc` chooses GCN or ORB extractor.
- `src/Frame.cc` has a GCN Frame constructor; the rest is ORB-SLAM2 (LocalMapping, LoopClosing,
  Optimizer with g2o, DBoW2 place recognition).

## Docker (OSRR replication)

- `Dockerfile`: stage 1 re-serializes the 2019 TorchScript models with torch 1.8.1
  (`docker/convert_models.py`: legacy format, `grid_sampler` align_corners=True); stage 2 is
  `nvidia/cuda:11.8.0-devel-ubuntu18.04` + OpenCV 3.2 + Pangolin v0.5 + libtorch 1.13.1+cu117, with
  small sed patches on a copy of the sources (Module by value, C++14, headless rgbd_gcn).
- `docker/run_tum.sh <seq_dir> <mode>`: association, SLAM run, TUM `evaluate_ate.py`, one
  `[run] RESULT` line. Modes: gcn, gcn_tiny, gcn_nnonly, orb_nnonly, orb_full, gcn_full.
- `docker/run_demo.sh` (default CMD): fr1_desk, GCNv2 320x240 with NN_ONLY=1 (paper setting), prints `[demo] RESULT: PASS|FAIL`.
- `docker/TUM1*.yaml`: freiburg1 camera settings (the repo ships only TUM3 ones).

```
docker build --progress=plain -t osrr/jiexiong2016__gcnv2_slam:demo .
docker run --rm --gpus all -v <data>:/data osrr/jiexiong2016__gcnv2_slam:demo
```
GPU required (the extractor hardcodes CUDA); ORB modes still load libtorch but do not need the GPU.
