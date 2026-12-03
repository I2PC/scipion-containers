#!/bin/bash
# Prints the software stack of a Scipion Apptainer image plus, when run with --nv,
# the compatibility of the current GPU driver with the image's CUDA.
#
# It runs INSIDE the image but is kept in the repo (not baked into the image), so
# it can be run against any image, old or new:
#   apptainer exec --nv build/apptainer-tomo.sif bash < apptainer/print-image-versions.sh
# build.sh runs it after every build and appends the output to
# build/apptainer-<flavour>-version.

SCIPION=/scipion/scipion3
SCIPION_PY=/opt/miniforge3/envs/scipion3/bin/python
EM_DIR=/scipion/software/em

# Driver branch that ships with each CUDA toolkit (full feature support) and the
# minimum driver for CUDA minor-version compatibility within a major version.
cuda_driver_branch() {
    case "$1" in
        11.8) echo 520 ;; 12.0) echo 525 ;; 12.1) echo 530 ;; 12.2) echo 535 ;;
        12.3) echo 545 ;; 12.4) echo 550 ;; 12.5) echo 555 ;; 12.6) echo 560 ;;
        12.8) echo 570 ;; 12.9) echo 575 ;; 13.0) echo 580 ;; *) echo "" ;;
    esac
}
cuda_minor_compat_min() {
    case "$1" in
        11) echo "450.80.02" ;; 12) echo "525.60.13" ;; *) echo "" ;;
    esac
}

echo "[system]"
( . /etc/os-release 2>/dev/null && echo "OS: $PRETTY_NAME" )
echo "glibc: $(ldd --version 2>/dev/null | head -1 | awk '{print $NF}')  (hosts need glibc <= this for --nv GPU/OpenGL)"
echo "gcc: $(gcc -dumpfullversion 2>/dev/null)"
echo "OpenMPI: $(mpirun --version 2>/dev/null | head -1 | awk '{print $NF}')"
echo

echo "[cuda]"
CUDA_VER=$(nvcc --version 2>/dev/null | sed -n 's/.*release \([0-9]*\.[0-9]*\).*/\1/p')
[ -z "$CUDA_VER" ] && CUDA_VER=$(readlink -f /usr/local/cuda 2>/dev/null | sed 's#.*cuda-##')
echo "CUDA toolkit: ${CUDA_VER:-unknown} ($(readlink -f /usr/local/cuda 2>/dev/null))"
CUDNN=$(awk '/define CUDNN_(MAJOR|MINOR|PATCHLEVEL) /{printf "%s%s", sep, $3; sep="."}' /usr/include/cudnn_version.h 2>/dev/null)
[ -n "$CUDNN" ] && echo "cuDNN: $CUDNN"
BRANCH=$(cuda_driver_branch "$CUDA_VER")
MINCOMPAT=$(cuda_minor_compat_min "${CUDA_VER%%.*}")
[ -n "$BRANCH" ] && echo "Driver for full CUDA $CUDA_VER support: >= ${BRANCH}.xx"
[ -n "$MINCOMPAT" ] && echo "Minimum driver (CUDA ${CUDA_VER%%.*}.x minor-version compatibility, no PTX JIT): >= $MINCOMPAT"
echo

echo "[gpu / driver on this host]"
if command -v nvidia-smi >/dev/null 2>&1 && DRV=$(nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null | head -1) && [ -n "$DRV" ]; then
    echo "Driver: $DRV"
    nvidia-smi --query-gpu=index,name,memory.total,compute_cap --format=csv,noheader 2>/dev/null | sed 's/^/GPU /'
    DRV_MAJOR=${DRV%%.*}
    if [ -n "$BRANCH" ] && [ "$DRV_MAJOR" -ge "$BRANCH" ] 2>/dev/null; then
        echo "Compatibility: OK (driver $DRV >= ${BRANCH}.xx for CUDA $CUDA_VER)"
    elif [ -n "$MINCOMPAT" ] && [ "$(printf '%s\n%s\n' "$MINCOMPAT" "$DRV" | sort -V | head -1)" = "$MINCOMPAT" ]; then
        echo "Compatibility: LIMITED (driver $DRV runs CUDA $CUDA_VER through minor-version compatibility; PTX JIT unavailable)"
    else
        echo "Compatibility: NOT SUPPORTED (driver $DRV is older than $MINCOMPAT)"
    fi
else
    echo "No NVIDIA driver visible (run with 'apptainer exec --nv' on a GPU host to check compatibility)"
fi
echo

echo "[python]"
echo "Scipion env: $("$SCIPION_PY" --version 2>&1)"
echo "Conda base: $(/opt/miniforge3/bin/python --version 2>&1), conda $(/opt/miniforge3/bin/conda --version 2>/dev/null | awk '{print $NF}')"
echo

echo "[scipion core]"
"$SCIPION" version 2>/dev/null
echo

echo "[scipion plugins]"
"$SCIPION_PY" -m pip list 2>/dev/null | grep -iE '^(scipion|xmipp|pyxmipp)' | sort
echo

echo "[em software (/scipion/software/em)]"
for p in "$EM_DIR"/*; do
    n=$(basename "$p")
    if [ -L "$p" ]; then
        echo "$n -> $(readlink "$p" | sed "s#^$EM_DIR/##")"
    elif [ -d "$p" ]; then
        echo "$n"
    fi
done
echo

echo "[conda envs]"
ls /opt/miniforge3/envs 2>/dev/null
