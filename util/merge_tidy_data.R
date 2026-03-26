# 1. 确保安装了 rtracklayer
if (!requireNamespace("rtracklayer", quietly = TRUE)) {
  BiocManager::install("rtracklayer", ask = FALSE)
}
library(rtracklayer)
library(tximport)

cat("[INFO] 正在解析官方 GTF 文件，这极其准确...\n")
# 2. 读取 GTF 文件 (提取转录本、基因ID和Symbol的对应关系)
gtf <- import("/data/wangjiaxuan/refer/mmGRCm39_salmon_db/Mus_musculus.GRCm39.110.gtf.gz")
tx2gene_df <- as.data.frame(mcols(gtf)[gtf$type == "transcript", c("transcript_id", "gene_id", "gene_name")])

# 清理转录本版本号
tx2gene_df$transcript_id <- gsub("\\..*", "", tx2gene_df$transcript_id)

# 核心修正：如果基因没有 Symbol (比如大量非编码RNA)，必须用 Ensembl Gene ID (ENSMUSG) 填补，绝不能用转录本 ID！
tx2gene_df$gene_name <- ifelse(is.na(tx2gene_df$gene_name) | tx2gene_df$gene_name == "", 
                               tx2gene_df$gene_id, 
                               tx2gene_df$gene_name)

# 提取 tximport 必须的两列结构: 1列转录本, 2列基因名
tx2gene <- unique(tx2gene_df[, c("transcript_id", "gene_name")])

# 3. 重新获取路径并运行 tximport
quant_folders <- list.dirs("02.Salmon_Quant", recursive = FALSE, full.names = TRUE)
quant_folders <- quant_folders[grep("_quant$", quant_folders)]
files <- file.path(quant_folders, "quant.sf")
names(files) <- gsub("_quant$", "", basename(quant_folders))

cat("[INFO] 正在将转录本折叠为真实的基因...\n")
txi <- tximport(files, type = "salmon", tx2gene = tx2gene, ignoreTxVersion = TRUE)

# 4. 导出完美折叠后的矩阵
write.csv(txi$abundance, file = "Salmon_TPM_Symbol_Matrix.csv", quote = FALSE)
write.csv(round(txi$counts), file = "Salmon_Counts_Symbol_Matrix.csv", quote = FALSE)
saveRDS(txi, file = "Deseq2_input.rds")

# 打印最终的基因数量，给你吃一颗定心丸
cat("[SUCCESS] 矩阵已重新生成！最终真实的基因数量为：", nrow(txi$counts), "\n")
