#!/bin/bash
# Run GCNv2-SLAM (or the ORB baseline) on one TUM RGB-D sequence and evaluate ATE.
# Usage: run_tum.sh <sequence_dir> <mode> [outdir]
#  gcn        : GCN_PATH=gcn2_320x240, 320x240, full ORB-SLAM2 tracking (README default)
#  gcn_nnonly : NN_ONLY=1 GCNv2 320x240  (paper comparison setting: reference-keyframe tracking only)
#  orb_nnonly : NN_ONLY=1 USE_ORB=1 ORB 320x240 (paper's ORB baseline in the same pipeline)
#  orb_full   : USE_ORB=1 FULL_RESOLUTION=1, 640x480 (= plain ORB-SLAM2 RGB-D)
#  gcn_full   : FULL_RESOLUTION=1 GCN_PATH=gcn2_640x480, 640x480
#  gcn_tiny   : GCN_PATH=gcn2_tiny_320x240, 320x240
set -e
SEQ=$1; MODE=$2; OUT=${3:-/tmp/out_$(basename $SEQ)_$MODE}
G=/opt/gcnv2/GCN2; M=$G/converted
case $(basename $SEQ) in *freiburg1*) CAM=1;; *freiburg2*) CAM=2;; *) CAM=3;; esac
small=$G/TUM3_small.yaml; full=$G/TUM3.yaml
[ $CAM = 1 ] && small=/opt/docker/TUM1_small.yaml && full=/opt/docker/TUM1.yaml
[ $CAM = 2 ] && { echo "fr2 config not provided"; exit 1; }
mkdir -p $OUT; cd $OUT
python /opt/tum/associate.py $SEQ/rgb.txt $SEQ/depth.txt > assoc.txt
VOC=/opt/gcnv2/Vocabulary/GCNvoc.bin
case $MODE in
  gcn)        ENVS="GCN_PATH=$M/gcn2_320x240.pt"; CFG=$small;;
  gcn_tiny)   ENVS="GCN_PATH=$M/gcn2_tiny_320x240.pt"; CFG=$small;;
  gcn_nnonly) ENVS="NN_ONLY=1 GCN_PATH=$M/gcn2_320x240.pt"; CFG=$small;;
  orb_nnonly) ENVS="NN_ONLY=1 USE_ORB=1"; CFG=$small; VOC=/opt/gcnv2/Vocabulary/ORBvoc.bin;;
  orb_full)   ENVS="USE_ORB=1 FULL_RESOLUTION=1"; CFG=$full; VOC=/opt/gcnv2/Vocabulary/ORBvoc.bin;;
  gcn_full)   ENVS="FULL_RESOLUTION=1 GCN_PATH=$M/gcn2_640x480.pt"; CFG=$full;;
  *) echo "unknown mode $MODE"; exit 1;;
esac
echo "[run] $(basename $SEQ) mode=$MODE cfg=$(basename $CFG) $ENVS"
env $ENVS /opt/gcnv2/GCN2/rgbd_gcn $VOC $CFG $SEQ assoc.txt > slam.log 2>&1 || { tail -20 slam.log; echo "[run] rgbd_gcn exit code $?"; }
grep -E "median tracking time|mean tracking time" slam.log || true
NF=$(wc -l < assoc.txt); NT=$(wc -l < CameraTrajectory.txt 2>/dev/null || echo 0)
ATE=$(python /opt/tum/evaluate_ate.py $SEQ/groundtruth.txt CameraTrajectory.txt 2>/dev/null || echo nan)
echo "[run] RESULT seq=$(basename $SEQ) mode=$MODE frames=$NF poses=$NT ATE_RMSE_m=$ATE $(grep 'median tracking' slam.log | tr -d '\n')"
