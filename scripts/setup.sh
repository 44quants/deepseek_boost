#!/usr/bin/env bash
# setup.sh STEP...   sets everything up from nothing; safe to re-run
#   engine        clone Basalt-Ampere at the tested commit, apply our patch, build (about 4 minutes)
#   engine-turbo  the same for the newer engine behind "start turbo", in its own folder (docs/turbo.md)
#   test          build and run the engine's accuracy test for the model's number format
#   model         download and verify the 1.75-bit model (300 GB)
#   model-small   download and verify the 1.55-bit model (287 GB)
#   uncensored    fetch the replacement matrices of both uncensored versions (downloads 6 GB, keeps 2.9 GB; needs a model)
#   verify        only re-check the SHA-256 of the models that are there
# ARCH=86 is for RTX 30-series cards. STOCK=1 setup.sh engine builds the unpatched engine into engine-stock.
set -euo pipefail
D=$(dirname "$(readlink -f "$0")"); . "$D/config.sh"
FORK=https://github.com/dunkman/Basalt-Ampere; COMMIT=3c7a824a8379f064be0337824e4f35287141f5be
PATCH=$D/../patches/basalt-3090-final.patch; COMMIT_TURBO=fb32b5bcdd50c715bd6d056e066962001f6ce3ff
export PATH=$CUDA_HOME/bin:$PATH
configure() { cmake -S "$BASALT" -B "$BASALT/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CUDA_ARCHITECTURES="${ARCH:-86}" -DBASALT_MODELS=deepseek41 -DBUILD_TESTING="$1" > "$LOGS/cmake.log" 2>&1 || { tail -20 "$LOGS/cmake.log"; exit 1; }; }
build() { nice cmake --build "$BASALT/build" -j "${JOBS:-$(nproc)}" "$@" > "$LOGS/build.log" 2>&1 || { grep -E 'error|FAILED' "$LOGS/build.log" | head; echo "build failed: $LOGS/build.log"; exit 1; }; }
engine() {
  for t in git cmake ninja g++ nvcc; do command -v $t >/dev/null || { echo "missing: $t"; exit 1; }; done
  if [ ! -d "$BASALT/.git" ]; then
    git clone -q "$FORK" "$BASALT"; git -C "$BASALT" -c advice.detachedHead=false checkout -q "$COMMIT"
    [ -n "${STOCK:-}" ] || git -C "$BASALT" apply --index "$PATCH"
  fi
  configure OFF; build
  LD_LIBRARY_PATH=$CUDA_HOME/lib64 "$BASALT/bin/basalt" doctor
}
unit_test() {   # the format's CPU code against a double-precision reference
  configure ON; build --target stq_pair1_parity
  "$(find "$BASALT/build" "$BASALT/bin" -name stq_pair1_parity -type f | head -1)" | tail -1; configure OFF
}
check() { echo "checking $(basename "$2")"; echo "$1  $2" | nice sha256sum -c --quiet && echo "  OK"; }
S175=62ba6501ffaea903b00b5cd0ff85d67a793856a969cc2423c51b8d9518f57e75
S155=b3444dcc6d7ea17c6f53e239605f663af3842f80601b18470d9db9f1b76fc55a
fetch() {   # repo revision sha file bytes
  if [ "$(stat -c %s "$4" 2>/dev/null)" = "$5" ]; then check "$3" "$4"; return; fi   # complete already: only check it
  command -v hf >/dev/null || { echo "missing: hf (uv tool install huggingface_hub)"; exit 1; }
  local need=$((300 - $(stat -c %s "$4" 2>/dev/null || echo 0) / 1000000000)) free; free=$(df -B1G --output=avail "$DEEPSEEK_ROOT" | tail -1)
  [ "$free" -gt $((need + 10)) ] || { echo "only $free GB free on $DEEPSEEK_ROOT, need $need"; exit 1; }
  hf download "$1" "$(basename "$4")" --revision "$2" --local-dir "$(dirname "$4")"; check "$3" "$4"
}
[ $# -gt 0 ] || { sed -n '2,10p' "$0"; exit 1; }
for s in "$@"; do case $s in
  engine) engine ;;
  engine-turbo) (BASALT=$ENGINE_TURBO COMMIT=$COMMIT_TURBO PATCH=$D/../patches/basalt-3090-turbo.patch; engine) ;;
  test) unit_test ;;
  model) fetch florian862-art/DeepSeek-V4.1-Flash-1214-STQ-Basalt 6b81219a3dbf5a4593e7514b4f1d121bd65fbe6d $S175 "$MODEL_175" 300093740257 ;;
  model-small) fetch florian862-art/DGX-Spark-DeepSeek-V4.1-1214-STQ-Exp 3032cfcb890ee5a1db6a1c15026e1d9c589b2d16 $S155 "$MODEL_155" 286504195291 ;;
  uncensored) for k in openuncensored cloudroom; do "$BASALT/.venv/bin/python" "$D/fetch_uncensored.py" $k "$MODEL"; done ;;
  verify) if [ -f "$MODEL_175" ]; then check $S175 "$MODEL_175"; fi; if [ -f "$MODEL_155" ]; then check $S155 "$MODEL_155"; fi ;;
  *) echo "unknown step: $s"; exit 1 ;;
esac; done
