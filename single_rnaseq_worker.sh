#!/bin/bash
# ==============================================================================
# RNA-seq 单样本极速定量流水线 (Fastp + Salmon Decoy)
# 架构特性：断点续传、模块解耦、极简 I/O、自动清理
# ==============================================================================

# ---------- 0. 参数接收与默认配置 ----------
if [ "$#" -lt 3 ]; then
    echo "Usage: $0 <SampleID> <R1.fq.gz> <R2.fq.gz> [Threads]"
    exit 1
fi

SAMPLE=$1
R1=$2
R2=$3
THREADS=${4:-8}

# 模块开关 (可由环境变量覆盖)
RUN_STEP1_QC=${RUN_STEP1_QC:-true}
RUN_STEP2_SALMON=${RUN_STEP2_SALMON:-true}
RUN_CLEANUP=${RUN_CLEANUP:-true}

# ---------- 1. 路径与环境配置 ----------
# 激活你刚配好的 Miniforge 纯净环境
source "/data/wangjiaxuan/miniforge3/bin/activate" rnaseq
export PYTHONWARNINGS="ignore"
set -o pipefail  # 管道防报错穿透

# 数据库路径 (请确认你的索引绝对路径)
SALMON_INDEX="/data/wangjiaxuan/refer/mmGRCm39_salmon_db/mouse_salmon_index_decoy"

# 目录结构规划
CLEAN_DIR="01.Clean_Data"
QUANT_DIR="02.Salmon_Quant"
LOG_DIR="logs"
QC_DIR="${LOG_DIR}/Fastp_Reports"

mkdir -p "$CLEAN_DIR" "$QUANT_DIR" "$LOG_DIR" "$QC_DIR"

# 统一日志重定向
LOG_FILE="$LOG_DIR/${SAMPLE}.process.log"
exec > >(tee -a "$LOG_FILE") 2>&1

# ---------- 2. 计时与监控函数 (直接复用你的经典设计) ----------
function get_time() { date "+%Y-%m-%d %H:%M:%S" ; }

function timestamp_start() {
    MODULE_NAME=$1
    CUR_START=$(date +%s)
    echo "[$(get_time)] >>> START: $MODULE_NAME"
}

function timestamp_end() {
    CUR_END=$(date +%s)
    DIFF=$((CUR_END - CUR_START))
    NOW_TIME=$(get_time)
    echo "[$NOW_TIME] <<< END: $MODULE_NAME | Time: ${DIFF}s"
    echo "[TIME_AUDIT] [$NOW_TIME] Sample: $SAMPLE | Module: $MODULE_NAME | Time: ${DIFF}s" >> $LOG_DIR/time_summary.audit
}

# ---------- 执行流程 ----------
echo "======= [$(get_time)] Processing: $SAMPLE ======="

if [[ -f "$LOG_DIR/${SAMPLE}.all_done" ]]; then
    echo "[INFO] Sample $SAMPLE is already marked as DONE. Skipping entirely."
    exit 0
fi

# ==============================================================================
# --- Step 1: 极速质控 (fastp) ---
# ==============================================================================
CLN_R1="${CLEAN_DIR}/${SAMPLE}.clean_1.fastq.gz"
CLN_R2="${CLEAN_DIR}/${SAMPLE}.clean_2.fastq.gz"
JSON_OUT="${QC_DIR}/${SAMPLE}.fastp.json"
HTML_OUT="${QC_DIR}/${SAMPLE}.fastp.html"

if [[ "$RUN_STEP1_QC" == "true" ]] && [[ ! -f "$LOG_DIR/${SAMPLE}.s1.done" ]]; then
    timestamp_start "Step1_Fastp_QC"

    fastp -i "$R1" -I "$R2" \
          -o "$CLN_R1" -O "$CLN_R2" \
          -q 20 -u 30 -l 40 \
          -j "$JSON_OUT" -h "$HTML_OUT" \
          -w "$THREADS"

    if [[ -s "$CLN_R1" && -s "$CLN_R2" ]]; then
        touch "$LOG_DIR/${SAMPLE}.s1.done"
        timestamp_end
    else
        echo "[ERROR] fastp failed or produced empty files."
        exit 1
    fi
fi

# ==============================================================================
# --- Step 2: 转录本极速定量 (Salmon with Decoy) ---
# ==============================================================================
OUT_QUANT="${QUANT_DIR}/${SAMPLE}_quant"

if [[ "$RUN_STEP2_SALMON" == "true" ]] && [[ ! -f "$LOG_DIR/${SAMPLE}.s2.done" ]]; then
    timestamp_start "Step2_Salmon_Quant"
    
    # 动态检测输入：如果 QC 没跑但有 clean 数据，则用 clean；否则直接用 raw（Salmon 容错率高）
    if [[ -f "$LOG_DIR/${SAMPLE}.s1.done" ]]; then
        IN1="$CLN_R1" ; IN2="$CLN_R2"
    else
        IN1="$R1" ; IN2="$R2"
        echo "[WARNING] Using raw FASTQ for Salmon because QC step was skipped."
    fi

    # 核心定量命令
    salmon quant -i "$SALMON_INDEX" \
                 -l A \
                 -1 "$IN1" -2 "$IN2" \
                 -p "$THREADS" \
                 --validateMappings \
                 --gcBias \
                 -o "$OUT_QUANT"

    if [[ -f "${OUT_QUANT}/quant.sf" ]]; then
        touch "$LOG_DIR/${SAMPLE}.s2.done"
        timestamp_end
    else
        echo "[ERROR] Salmon failed. Check logs."
        exit 1
    fi
fi

# ==============================================================================
# --- Final Cleanup (防卫式清理) ---
# ==============================================================================
if [[ "$RUN_CLEANUP" == "true" ]]; then
    CAN_CLEAN="true"
    [[ "$RUN_STEP2_SALMON" == "true" && ! -f "$LOG_DIR/${SAMPLE}.s2.done" ]] && CAN_CLEAN="false"

    if [[ "$CAN_CLEAN" == "true" ]]; then
        echo "[$(get_time)] >>> ALL TARGET STEPS SUCCESSFUL: $SAMPLE. Starting cleanup."
        
        touch "$LOG_DIR/${SAMPLE}.all_done"
    else
        echo "[$(get_time)] >>> SKIP CLEANUP: $SAMPLE has incomplete steps. Check logs."
    fi
fi

echo "======= [$(get_time)] FINISHED: $SAMPLE ======="