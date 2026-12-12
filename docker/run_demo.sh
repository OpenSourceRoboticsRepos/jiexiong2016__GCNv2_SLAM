#!/bin/bash
# Default demo: TUM fr1_desk (downloaded to /data if missing), GCN-SLAM with GCNv2 320x240 on the GPU,
# in the paper evaluation setting (NN_ONLY=1, see GCN2/run.sh).
set -e
D=/data; SEQ=$D/rgbd_dataset_freiburg1_desk
if [ ! -f $SEQ/groundtruth.txt ]; then
  echo "[demo] downloading TUM fr1_desk (344 MB)"; mkdir -p $D
  curl -sSL https://cvg.cit.tum.de/rgbd/dataset/freiburg1/rgbd_dataset_freiburg1_desk.tgz | tar xz -C $D
fi
nvidia-smi -L || { echo "[demo] no GPU (run with --gpus all)"; echo "[demo] RESULT: FAIL"; exit 1; }
out=$(/opt/docker/run_tum.sh $SEQ gcn_nnonly /tmp/demo | tee /dev/stderr | grep "RESULT seq")
ate=$(echo "$out" | sed -n 's/.*ATE_RMSE_m=\([0-9.na]*\).*/\1/p')
if python -c "import sys; a=float('$ate'); sys.exit(0 if a==a and a<0.10 else 1)"; then
  echo "[demo] fr1_desk ATE RMSE = $ate m (paper GCN-SLAM 0.031 m)"; echo "[demo] RESULT: PASS"
else echo "[demo] ATE = $ate m"; echo "[demo] RESULT: FAIL"; exit 1; fi
