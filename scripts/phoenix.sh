#!/bin/bash
# ==========================================
# PHoeNIx Runner
# Local Nextflow installation
# Written by Edwin Navarro Monserrat
# Updated: 2026-09-22
#
# Usage:
#   ./phoenix.sh reads /path/to/samplesheet.csv /path/to/output
#   ./phoenix.sh scaffolds /path/to/samplesheet.csv /path/to/output
#   ./phoenix.sh scaffolds /path/to/fasta_dir /path/to/output
#
# Examples:
#   ./phoenix.sh reads samplesheet.csv phoenix_output
#   ./phoenix.sh scaffolds scaffold_samplesheet.csv phoenix_output
#   ./phoenix.sh scaffolds genomes phoenix_output
# ==========================================

set -Eeuo pipefail

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

# ==========================================================
# ARGUMENTS
# ==========================================================

if [ "$#" -ne 3 ]; then
    echo "Usage:"
    echo "  $0 reads /path/to/samplesheet.csv /path/to/output"
    echo "  $0 scaffolds /path/to/samplesheet.csv /path/to/output"
    echo "  $0 scaffolds /path/to/fasta_dir /path/to/output"
    exit 1
fi

MODE="$1"
INPUT="$2"
OUTDIR="$3"

# ==========================================================
# REQUIRED COMMANDS
# ==========================================================

need_cmd realpath
need_cmd nextflow
need_cmd docker
need_cmd find
need_cmd gzip
need_cmd nproc
need_cmd free
need_cmd awk
need_cmd cp

# ==========================================================
# VALIDATE INPUT
# ==========================================================

case "$MODE" in

    reads)

        [ -f "$INPUT" ] || die "Samplesheet not found: $INPUT"

        INPUT_TYPE="samplesheet"
        ;;

    scaffolds)

        if [ -f "$INPUT" ]; then

            INPUT_TYPE="samplesheet"

        elif [ -d "$INPUT" ]; then

            INPUT_TYPE="directory"

        else

            die "Scaffold input must be a samplesheet file or directory: $INPUT"

        fi
        ;;

    *)

        die "Mode must be 'reads' or 'scaffolds'"
        ;;

esac

# Convert paths to absolute paths

INPUT="$(realpath "$INPUT")"

mkdir -p "$OUTDIR"
OUTDIR="$(realpath "$OUTDIR")"

# ==========================================================
# PHOENIX CONFIGURATION
# ==========================================================

PHOENIX_DIR="$HOME/.nextflow/assets/CDCgov/phoenix"
KRAKEN_DB="$PHOENIX_DIR/assets/databases"

[ -d "$PHOENIX_DIR" ] || die "PHoeNIx not found: $PHOENIX_DIR"
[ -d "$KRAKEN_DB" ] || die "Kraken2 database not found: $KRAKEN_DB"

export NXF_VER=25.10.2

echo
echo "=========================================="
echo " PHoeNIx Runner"
echo "=========================================="
echo "[INFO] PHoeNIx:          $PHOENIX_DIR"
echo "[INFO] Kraken2 DB:       $KRAKEN_DB"
echo "[INFO] Nextflow version: $NXF_VER"

# ==========================================================
# RESOURCE CONFIGURATION
# ==========================================================

TOTAL_CPUS=$(nproc)

USE_CPUS=$((TOTAL_CPUS - 2))

if [ "$USE_CPUS" -lt 2 ]; then
    USE_CPUS=2
fi

TOTAL_MEM_GB=$(free -g | awk '/^Mem:/{print $2}')

USE_MEM_GB=$((TOTAL_MEM_GB * 90 / 100))

if [ "$USE_MEM_GB" -lt 4 ]; then
    USE_MEM_GB=4
fi

export NXF_DEFAULT_CPUS="$USE_CPUS"
export NXF_DEFAULT_MEMORY="${USE_MEM_GB}.GB"

echo "[INFO] CPUs:             $TOTAL_CPUS -> using $USE_CPUS"
echo "[INFO] RAM:              $TOTAL_MEM_GB GB -> using $USE_MEM_GB GB"
echo "[INFO] Output:           $OUTDIR"
echo

# ==========================================================
# READ MODE
# ==========================================================

if [ "$MODE" = "reads" ]; then

    echo "=========================================="
    echo " PHOENIX MODE"
    echo "=========================================="

    echo "[INFO] Input type: samplesheet"
    echo "[INFO] Samplesheet: $INPUT"
    echo

    nextflow run "$PHOENIX_DIR" \
        -profile docker \
        --mode PHOENIX \
        --input "$INPUT" \
        --kraken2db "$KRAKEN_DB" \
        --outdir "$OUTDIR" \
        --create_ncbi_sheet \
        --max_cpus "$USE_CPUS" \
        --max_memory "${USE_MEM_GB}.GB"

# ==========================================================
# SCAFFOLDS MODE
# ==========================================================

elif [ "$MODE" = "scaffolds" ]; then

    echo "=========================================="
    echo " SCAFFOLDS MODE"
    echo "=========================================="

    # ======================================================
    # SCAFFOLD SAMPLESHEET
    # ======================================================

    if [ "$INPUT_TYPE" = "samplesheet" ]; then

        echo "[INFO] Input type: samplesheet"
        echo "[INFO] Samplesheet: $INPUT"
        echo

        nextflow run "$PHOENIX_DIR" \
            -profile docker \
            --mode SCAFFOLDS \
            --input "$INPUT" \
            --kraken2db "$KRAKEN_DB" \
            --outdir "$OUTDIR" \
            --max_cpus "$USE_CPUS" \
            --max_memory "${USE_MEM_GB}.GB"

    # ======================================================
    # SCAFFOLD DIRECTORY
    # ======================================================

    elif [ "$INPUT_TYPE" = "directory" ]; then

        echo "[INFO] Input type: directory"
        echo "[INFO] Assembly directory: $INPUT"
        echo

        STAGING_DIR="$OUTDIR/_phoenix_scaffolds_input"

        rm -rf "$STAGING_DIR"
        mkdir -p "$STAGING_DIR"

        COUNT=0

        echo "[INFO] Preparing scaffold files..."

        while IFS= read -r -d '' fasta; do

            filename="$(basename "$fasta")"

            case "$filename" in

                *.fasta.gz)

                    sample="${filename%.fasta.gz}"

                    cp \
                        "$fasta" \
                        "$STAGING_DIR/${sample}.scaffolds.fa.gz"
                    ;;

                *.fa.gz)

                    sample="${filename%.fa.gz}"

                    cp \
                        "$fasta" \
                        "$STAGING_DIR/${sample}.scaffolds.fa.gz"
                    ;;

                *.fasta)

                    sample="${filename%.fasta}"

                    gzip -c "$fasta" \
                        > "$STAGING_DIR/${sample}.scaffolds.fa.gz"
                    ;;

                *.fa)

                    sample="${filename%.fa}"

                    gzip -c "$fasta" \
                        > "$STAGING_DIR/${sample}.scaffolds.fa.gz"
                    ;;

                *)

                    continue
                    ;;

            esac

            COUNT=$((COUNT + 1))

        done < <(
            find "$INPUT" \
                -type f \
                \( \
                    -name "*.fasta" \
                    -o -name "*.fa" \
                    -o -name "*.fasta.gz" \
                    -o -name "*.fa.gz" \
                \) \
                -print0
        )

        [ "$COUNT" -gt 0 ] || \
            die "No FASTA assemblies found in: $INPUT"

        echo "[INFO] Prepared $COUNT assemblies."
        echo "[INFO] Staging directory: $STAGING_DIR"
        echo

        nextflow run "$PHOENIX_DIR" \
            -profile docker \
            --mode SCAFFOLDS \
            --indir "$STAGING_DIR" \
            --kraken2db "$KRAKEN_DB" \
            --outdir "$OUTDIR" \
            --max_cpus "$USE_CPUS" \
            --max_memory "${USE_MEM_GB}.GB"

    fi

fi

# ==========================================================
# COMPLETE
# ==========================================================

echo
echo "=========================================="
echo " PHoeNIx finished successfully"
echo "=========================================="
echo "[INFO] Results: $OUTDIR"
echo
