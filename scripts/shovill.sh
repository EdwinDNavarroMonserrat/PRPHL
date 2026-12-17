#!/usr/bin/env bash

# =========================================================
# Author: Edwin Daniel Navarro Monserrat
# Description: Parallel batch genome assembly with Shovill
# =========================================================

shovill_batch() {

    # Usage:
    # shovill_batch READ_DIR OUT_DIR [JOBS] [CPUS] [RAM]
    #
    # Example:
    # shovill_batch reads assemblies 4 10 32

    READ_DIR="$1"
    OUT_DIR="$2"
    JOBS="${3:-4}"
    CPUS="${4:-10}"
    RAM="${5:-32}"

    mkdir -p "$OUT_DIR"

    echo "Shovill batch assembly"
    echo "Reads: $READ_DIR"
    echo "Output: $OUT_DIR"
    echo "Parallel jobs: $JOBS"
    echo "CPUs/job: $CPUS"
    echo "RAM/job: ${RAM} GB"
    echo

    # Find R1 files with either naming convention
    shopt -s nullglob

    for R1 in "$READ_DIR"/*_R1.fastq.gz "$READ_DIR"/*_R1_001.fastq.gz; do

        FILE=$(basename "$R1")

        # Determine naming convention and locate R2
        if [[ "$FILE" == *_R1_001.fastq.gz ]]; then

            PREFIX="${FILE%_R1_001.fastq.gz}"
            R2="$READ_DIR/${PREFIX}_R2_001.fastq.gz"

            # Remove Illumina sample/lane identifiers
            SAMPLE="${PREFIX%%_S[0-9]*}"

        else

            SAMPLE="${FILE%_R1.fastq.gz}"
            R2="$READ_DIR/${SAMPLE}_R2.fastq.gz"

        fi

        # Skip if R2 is missing
        if [[ ! -f "$R2" ]]; then
            echo "Skipping $SAMPLE: R2 not found" >&2
            continue
        fi

        # Skip completed assemblies
        if [[ -f "$OUT_DIR/$SAMPLE/contigs.fa" ]]; then
            echo "Skipping $SAMPLE: already assembled" >&2
            continue
        fi

        printf "%s\t%s\t%s\n" "$SAMPLE" "$R1" "$R2"

    done | parallel \
        -j "$JOBS" \
        --colsep '\t' \
        --tagstring '[{1}]' \
        --line-buffer \
        shovill \
        --R1 {2} \
        --R2 {3} \
        --outdir "$OUT_DIR"/{1} \
        --cpus "$CPUS" \
        --ram "$RAM"
}

# Execute the function when running the script directly
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    shovill_batch "$@"
fi
