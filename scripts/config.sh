# config.sh: the paths and engine settings every script here shares. Edit this file to adapt to another computer.
# Everything can also be set from the environment, e.g. DEEPSEEK_ROOT=/data/deepseek scripts/deepseek.sh start
export DEEPSEEK_ROOT=${DEEPSEEK_ROOT:-$HOME/basalt}          # put it on a fast NVMe, ~300 GB per model
export CUDA_HOME=${CUDA_HOME:-/opt/cuda}
export BASALT=${BASALT:-$DEEPSEEK_ROOT/engine${STOCK:+-stock}}   # built by setup.sh
LOGS=$DEEPSEEK_ROOT/logs; mkdir -p "$LOGS"
MODEL_175=$DEEPSEEK_ROOT/models/DeepSeek-V4.1-Flash-1214-STQ-1.750bpw-v2.basalt
MODEL_155=$DEEPSEEK_ROOT/models/DeepSeek-V4.1-Flash-1214-STQ-exp-test.basalt
export MODEL=${MODEL:-$MODEL_175}
ENGINE_TURBO=$DEEPSEEK_ROOT/engine-next          # newer engine for "start turbo", built by setup.sh engine-turbo
UNCENSORED=$DEEPSEEK_ROOT/models/uncensored      # small files with replacement matrices, made by setup.sh uncensored
export GPUS=${GPUS:-1,0}            # the main card first: here card 1, because card 0 also draws the desktop
RAM_GIB=${RAM_GIB:-45}              # RAM the model may lock
if [ -n "${STOCK:-}" ]; then        # STOCK=1: the unpatched engine with its defaults, for comparison
  TUNED=(); export RAM_RESERVE=${RAM_RESERVE:-6144}
else
  export RAM_RESERVE=${RAM_RESERVE:-2048}
  export BASALT_TIGHT_SPILL=${BASALT_TIGHT_SPILL:-1}      # these four exist only in the patched engine (docs/how-it-works.md)
  export BASALT_SPILL_FETCH=${BASALT_SPILL_FETCH:-1}
  export BASALT_HALF_LIFE=${BASALT_HALF_LIFE:-128}
  export BASALT_ADMIT_MARGIN=${BASALT_ADMIT_MARGIN:-1}
  TUNED=(--resident-budget-gib "$RAM_GIB" --pool-workers "${WORKERS:-12}" --peer-reserve-mib 300)
fi
