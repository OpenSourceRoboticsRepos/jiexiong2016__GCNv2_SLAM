# GCNv2-SLAM (RA-L 2019) - OSRR replication image (GPU, headless).
#
# Build:  docker build --progress=plain -t osrr/jiexiong2016__gcnv2_slam:demo .
# Demo:   docker run --rm --gpus all -v <data>:/data osrr/jiexiong2016__gcnv2_slam:demo
#         (downloads TUM fr1_desk, 344 MB, into /data if absent; runs GCN-SLAM (NN_ONLY=1) with the
#          pretrained GCNv2 320x240 model; evaluates ATE with the TUM tool; prints [demo] RESULT)
# One run: docker run --rm --gpus all -v <data>:/data osrr/jiexiong2016__gcnv2_slam:demo \
#          /opt/docker/run_tum.sh /data/rgbd_dataset_freiburg3_long_office_household <mode>
#          mode = gcn | gcn_nnonly | orb_nnonly | orb_full | gcn_full   (see docker/run_tum.sh)
#
# Changes w.r.t. upstream (applied to a copy inside the image, upstream files untouched):
#  - libtorch 1.13.1+cu117 (cxx11 ABI, prebuilt) instead of PyTorch 1.0.1 built from source
#    (CUDA 10 builds have no Ampere kernels); CMake flag -std=c++14 (libtorch >= 1.5 needs it).
#  - GCNextractor uses the TorchScript Module by value (torch::jit::load API changed in 1.4).
#  - TorchScript models re-serialized with torch 1.8.1 (legacy format unreadable in >= 1.10),
#    grid_sampler call given align_corners=True (= PyTorch 1.0 behaviour). See docker/convert_models.py.
#  - Viewer disabled in rgbd_gcn (headless).

# ---- stage 1: convert the 2019 TorchScript models -------------------------------------------
FROM python:3.8-slim AS convert
RUN pip install --no-cache-dir torch==1.8.1+cpu -f https://download.pytorch.org/whl/torch_stable.html
COPY GCN2/*.pt /in/
COPY docker/convert_models.py /convert_models.py
RUN mkdir /out && for m in gcn2_320x240 gcn2_640x480 gcn2_tiny_320x240; do \
      python /convert_models.py /in/$m.pt /out/$m.pt; done

# ---- stage 2: build GCNv2-SLAM -----------------------------------------------------------
FROM nvidia/cuda:11.8.0-devel-ubuntu18.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential git curl ca-certificates unzip pkg-config \
      libopencv-dev libeigen3-dev libglew-dev libgl1-mesa-dev libegl1-mesa-dev libboost-dev \
      python python-numpy bzip2 && rm -rf /var/lib/apt/lists/*
# CMake >= 3.18 for the libtorch 1.13 CMake config
RUN curl -sSL https://github.com/Kitware/CMake/releases/download/v3.27.9/cmake-3.27.9-linux-x86_64.tar.gz \
      | tar xz -C /opt && ln -s /opt/cmake-3.27.9-linux-x86_64/bin/cmake /usr/local/bin/cmake
# cuDNN headers/libs: libtorch's CMake config refuses to configure without them
RUN apt-get update && apt-get install -y --no-install-recommends libcudnn8-dev=8.9.*+cuda11.8 libcudnn8=8.9.*+cuda11.8 \
    && rm -rf /var/lib/apt/lists/*
# libtorch 1.13.1 + CUDA 11.7 (bundles its own cuDNN; runs on sm_86)
RUN curl -sSL -o /tmp/lt.zip https://download.pytorch.org/libtorch/cu117/libtorch-cxx11-abi-shared-with-deps-1.13.1%2Bcu117.zip \
    && unzip -q /tmp/lt.zip -d /opt && rm /tmp/lt.zip
# Pangolin v0.5 (ORB-SLAM2 era); only linked, the viewer is not started
RUN git clone -q --depth 1 -b v0.5 https://github.com/stevenlovegrove/Pangolin.git /tmp/Pangolin \
    && cmake -S /tmp/Pangolin -B /tmp/Pangolin/build -DCMAKE_BUILD_TYPE=Release -DBUILD_EXAMPLES=OFF -DBUILD_TESTS=OFF \
    && make -C /tmp/Pangolin/build -j"$(nproc)" install && rm -rf /tmp/Pangolin
# TUM RGB-D benchmark tools (associate.py, evaluate_ate.py; mirror of the TUM svn)
RUN mkdir -p /opt/tum && cd /opt/tum && for f in associate.py evaluate_ate.py; do \
      curl -sSLO https://raw.githubusercontent.com/jbriales/rgbd_benchmark_tools/master/src/rgbd_benchmark_tools/$f; done

COPY . /opt/gcnv2
WORKDIR /opt/gcnv2
RUN sed -i 's#std::shared_ptr<torch::jit::script::Module> module;#torch::jit::script::Module module;#' include/GCNextractor.h \
    && sed -i 's#module = torch::jit::load(net_fn);#module = torch::jit::load(net_fn, torch::kCUDA);#; s#module->forward#module.forward#' src/GCNextractor.cc \
    && sed -i 's#-std=c++11#-std=c++14#; s#Torch_VERSION GREATER 1.0.1#Torch_VERSION VERSION_GREATER 1.0.1#; s#CXX_STANDARD 11#CXX_STANDARD 14#' CMakeLists.txt \
    && sed -i 's#ORB_SLAM2::System::RGBD,true)#ORB_SLAM2::System::RGBD,false)#' GCN2/rgbd_gcn.cc \
    && grep -q 'RGBD,false' GCN2/rgbd_gcn.cc && grep -q 'module.forward' src/GCNextractor.cc
COPY --from=convert /out/ /opt/gcnv2/GCN2/converted/
ENV CXXFLAGS="-include unistd.h"
RUN cd Thirdparty/DBoW2 && cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && make -C build -j"$(nproc)" \
    && cd ../g2o && cmake -S . -B build -DCMAKE_BUILD_TYPE=Release && make -C build -j"$(nproc)" \
    && cd ../../Vocabulary && tar -xjf voc.tar.bz2 && rm voc.tar.bz2 \
    && cd .. && cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DTORCH_PATH=/opt/libtorch/share/cmake/Torch \
    && make -C build -j"$(nproc)" && rm -rf build/CMakeFiles
ENV LD_LIBRARY_PATH=/opt/libtorch/lib:/opt/gcnv2/lib:/opt/gcnv2/Thirdparty/DBoW2/lib:/opt/gcnv2/Thirdparty/g2o/lib
COPY docker/ /opt/docker/
RUN chmod +x /opt/docker/*.sh
CMD ["/opt/docker/run_demo.sh"]
