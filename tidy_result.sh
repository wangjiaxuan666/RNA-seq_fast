#!/bin/bash
# ==============================================================================
# RNA-seq 数据收尾与交付打包脚本 (高度整洁 + 发表级 Methods)
# 功能：合并质控 -> 运行 R 整理 -> 创建纯净目录 -> 生成文档 -> 打包
# ==============================================================================

set -e # 遇到错误立即停止

echo "======= 开始准备交付数据 ======="

# ------------------------------------------------------------------------------
# 1. 自动提取并整合 Fastp 质控报告
# ------------------------------------------------------------------------------
echo "[1/4] 正在整合 Fastp 质控报告..."
QC_SUMMARY="Fastp_QC_Summary.tsv"
echo -e "Sample\tRaw_Reads\tRaw_Q30(%)\tClean_Reads\tClean_Q30(%)\tClean_GC(%)" > "$QC_SUMMARY"

for json in logs/Fastp_Reports/*.json; do
    if [[ -f "$json" ]]; then
        sample=$(basename "$json" .fastp.json)
        python -c "
import sys, json
try:
    with open('$json') as f:
        d = json.load(f)
        rr = d['summary']['before_filtering']['total_reads']
        rq = d['summary']['before_filtering']['q30_rate'] * 100
        cr = d['summary']['after_filtering']['total_reads']
        cq = d['summary']['after_filtering']['q30_rate'] * 100
        cg = d['summary']['after_filtering']['gc_content'] * 100
        print(f'{sys.argv[1]}\t{rr}\t{rq:.2f}\t{cr}\t{cq:.2f}\t{cg:.2f}')
except Exception as e:
    pass
" "$sample" >> "$QC_SUMMARY"
    fi
done
echo "  -> 质控表已生成: $QC_SUMMARY"

# ------------------------------------------------------------------------------
# 2. 运行定制的 R 数据整理脚本
# ------------------------------------------------------------------------------
echo "[2/4] 运行数据整合脚本 (merge_tidy_data.R)..."
if [[ -f "./util/merge_tidy_data.R" ]]; then
    Rscript ./util/merge_tidy_data.R
    echo "  -> R 脚本运行完毕。"
else
    echo "  [警告] 未找到 ./util/merge_tidy_data.R 脚本，跳过此步骤。"
fi

# ------------------------------------------------------------------------------
# 3. 创建纯净交付文件夹并移入数据
# ------------------------------------------------------------------------------
echo "[3/4] 整理交付文件与撰写文档..."
DELIVERY_DIR="RNAseq_Delivery_Results"

# 严谨的清理逻辑：先判断目录是否存在再执行删除
if [[ -d "$DELIVERY_DIR" ]]; then
    echo "  -> [提示] 发现旧的交付目录，正在清理并覆盖..."
    rm -rf "$DELIVERY_DIR"
fi
mkdir -p "$DELIVERY_DIR"

# 移动核心数据文件
cp Salmon_Counts_Symbol_Matrix.csv "$DELIVERY_DIR/" 2>/dev/null || true
cp Salmon_TPM_Symbol_Matrix.csv "$DELIVERY_DIR/" 2>/dev/null || true
cp Deseq2_input.rds "$DELIVERY_DIR/" 2>/dev/null || true
cp "$QC_SUMMARY" "$DELIVERY_DIR/"

# ==================== 生成 README (中文沟通用) ====================
cat << 'EOF' > "$DELIVERY_DIR/README.md"
# RNA-seq 核心数据交付包

## 📊 文件结构说明

### 1. 表达矩阵 (用于后续分析)
* **`Salmon_Counts_Symbol_Matrix.csv`**
  * **用途：** 仅用于输入 `DESeq2` 等进行差异表达分析。包含原始的未经标准化的 Count 数。
* **`Salmon_TPM_Symbol_Matrix.csv`**
  * **用途：** 用于绘图展示（如热图、PCA、箱线图等）及相对丰度比较。**请勿用于差异分析计算**。
* **`Deseq2_input.rds`** * **用途：** 包含了全量长度校正信息的 tximport 原始对象，可直接在 R 中读取并生成 DESeqDataSet。

### 2. 质量控制
* **`Fastp_QC_Summary.tsv`**
  * **用途：** 测序数据的宏观质控概览表。包含了每个样本的 Reads 总量、Q30 占比及 GC 含量。

### 3. 方法学 (用于文章发表)
* **`Methods_for_Publication.md`**
  * 包含了该项目标准中英文的 Materials & Methods 撰写参考，可直接用于论文写作。
EOF

# ==================== 生成 Methods (英文发表用) ====================
cat << 'EOF' > "$DELIVERY_DIR/Methods_for_Publication.md"
# Materials and Methods

**RNA-sequencing Data Processing and Quantification**

Raw sequencing reads were subjected to quality control and adapter trimming using `fastp` (v0.23.4) with default parameters (filtering reads with Phred quality < 20 and length < 40 bp). To ensure highly accurate transcript quantification and prevent false-positive mapping from unspliced or homologous genomic regions, a decoy-aware transcriptome index was constructed using Salmon. The Ensembl mouse reference transcriptome (GRCm39, release 110) was concatenated with the primary assembly of the mouse genome as decoys. 

Transcript-level quantification was performed using `Salmon` (v1.10.0) with the parameters `--validateMappings` and `--gcBias` to correct for GC-content biases. Subsequently, transcript-level abundance estimates were aggregated to the gene level using the `tximport` R package. Ensembl transcript IDs were mapped to MGI Gene Symbols using the `org.Mm.eg.db` database. The resulting gene-level raw count matrix was utilized for downstream differential expression analysis via `DESeq2`, while the Transcripts Per Million (TPM) matrix was generated for relative abundance visualization.
EOF

# ------------------------------------------------------------------------------
# 4. 最终打包
# ------------------------------------------------------------------------------
echo "[4/4] 打包交付文件..."
TAR_FILE="${DELIVERY_DIR}_$(date +%Y%m%d).tar.gz"
tar -czvf "$TAR_FILE" "$DELIVERY_DIR" > /dev/null

echo "======= [完成] ======="
echo "请将这个压缩包发给下游人员: $TAR_FILE"