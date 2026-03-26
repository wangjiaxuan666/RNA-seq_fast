#!/bin/bash
# ==============================================================================
# 批量并发调度器 (多样本并行投递)
# ==============================================================================

# 1. 设置原始数据目录
RAW_DIR="/data/wangjiaxuan/Program/milk_stool_silva_shen2026/RNA/rna_rawdata/"

# 2. 设置并发数 (重要！)
# Salmon 定量每个样本约需 10-15GB 内存。
# 如果你的服务器有 128GB 内存，建议 MAX_JOBS=6；如果是 256GB，可以设为 12 全开。
MAX_JOBS=4 
THREADS_PER_JOB=6

# ... 前面配置 MAX_JOBS=4 等参数保持不变 ...

echo "[INFO] Scanning directory: $RAW_DIR"
echo "[INFO] Starting GNU Parallel with $MAX_JOBS concurrent jobs..."

# 使用纯净单引号隔离变量，绝对安全！
ls ${RAW_DIR}/*.R1.fq.gz | parallel -j "$MAX_JOBS" --bar \
    'R1="{}"; \
     R2="${R1/.R1.fq.gz/.R2.fq.gz}"; \
     FILE_NAME=$(basename "$R1"); \
     SAMPLE="${FILE_NAME%.R1.fq.gz}"; \
     echo "[Dispatching] -> $SAMPLE"; \
     ./single_rnaseq_worker.sh "$SAMPLE" "$R1" "$R2" '"$THREADS_PER_JOB"

echo "[INFO] All processing finished!"

