#!/usr/bin/env bash
# ==============================================================================
# Written by Edwin Daniel Navarro Monserrat
#
# run_cecret_local.sh
# Wrapper for UPHL-BioNGS Cecret using LOCAL Nextflow + Docker.
# ==============================================================================

set -euo pipefail

PRIMER_SET="${PRIMER_SET:-ncov_V5.3.2}"
CECRET_DIR="${CECRET_DIR:-/home/edwin/.nextflow/assets/UPHL-BioNGS/Cecret}"
REFERENCE_GENOME="${REFERENCE_GENOME:-$CECRET_DIR/genomes/MN908947.3.fasta}"

export NXF_VER="${NXF_VER:-26.04.3}"
export NXF_OFFLINE="${NXF_OFFLINE:-true}"
PROFILE="${PROFILE:-docker}"

if [[ $# -lt 4 ]]; then
  echo "Usage:"
  echo "  $0 {wastewater|isolate} {paired|single|ont|fastas|multifastas|sheet} <INPUT_PATH> <OUTDIR> [extra args...]"
  echo
  echo "Examples:"
  echo "  $0 wastewater paired ./reads ./cecret_out -resume"
  echo "  $0 isolate paired ./reads ./cecret_out -resume"
  echo "  PROFILE=apptainer $0 wastewater paired ./reads ./cecret_out -resume"
  exit 1
fi

ANALYSIS_TYPE="$1"
MODE="$2"
INPUT_PATH="$3"
OUTDIR="$4"
shift 4
EXTRA_ARGS=("$@")

# ---- Detect system resources -------------------------------------------------
TOTAL_CPUS="$(nproc)"
USE_CPUS=$((TOTAL_CPUS - 2))
[[ "$USE_CPUS" -lt 2 ]] && USE_CPUS=2

TOTAL_MEM_GB="$(free -g | awk '/^Mem:/{print $2}')"
USE_MEM_GB=$((TOTAL_MEM_GB * 90 / 100))
[[ "$USE_MEM_GB" -lt 4 ]] && USE_MEM_GB=4

export NXF_DEFAULT_CPUS="${NXF_DEFAULT_CPUS:-$USE_CPUS}"
export NXF_DEFAULT_MEMORY="${NXF_DEFAULT_MEMORY:-${USE_MEM_GB}.GB}"
export NXF_EXECUTOR_QUEUE_SIZE="${NXF_EXECUTOR_QUEUE_SIZE:-100}"

to_abs() {
  realpath "$1"
}

INPUT_PATH_ABS="$(to_abs "$INPUT_PATH")"
OUTDIR_ABS="$(mkdir -p "$OUTDIR" && to_abs "$OUTDIR")"
REF_ABS="$(to_abs "$REFERENCE_GENOME")"

if [[ "$MODE" == "sheet" ]]; then
  [[ -f "$INPUT_PATH_ABS" ]] || { echo "[ERROR] Sample sheet not found: $INPUT_PATH_ABS"; exit 2; }
else
  [[ -d "$INPUT_PATH_ABS" ]] || { echo "[ERROR] Input directory not found: $INPUT_PATH_ABS"; exit 2; }
fi

[[ -d "$CECRET_DIR" ]] || { echo "[ERROR] Cecret directory not found: $CECRET_DIR"; exit 2; }
[[ -f "$REF_ABS" ]] || { echo "[ERROR] Reference genome not found: $REF_ABS"; exit 2; }

if [[ "$NXF_OFFLINE" == "true" ]]; then
  if ! compgen -G "$HOME/.nextflow/plugins/nf-schema-*" >/dev/null; then
    echo "[ERROR] NXF_OFFLINE=true but nf-schema plugin is not installed locally."
    exit 2
  fi
fi

if [[ "$PROFILE" == "docker" ]]; then
  command -v docker >/dev/null 2>&1 || { echo "[ERROR] Docker not found but PROFILE=docker."; exit 2; }
fi

case "$MODE" in
  paired)       INPUT_ARGS=(--reads "$INPUT_PATH_ABS") ;;
  single)       INPUT_ARGS=(--single_reads "$INPUT_PATH_ABS") ;;
  ont)          INPUT_ARGS=(--nanopore "$INPUT_PATH_ABS") ;;
  fastas)       INPUT_ARGS=(--fastas "$INPUT_PATH_ABS") ;;
  multifastas)  INPUT_ARGS=(--multifastas "$INPUT_PATH_ABS") ;;
  sheet)        INPUT_ARGS=(--sample_sheet "$INPUT_PATH_ABS") ;;
  *)
    echo "[ERROR] MODE must be one of: paired | single | ont | fastas | multifastas | sheet"
    exit 3
    ;;
esac

COMMON_ARGS=(
  --outdir "$OUTDIR_ABS"
  --primer_set "$PRIMER_SET"
  --reference_genome "$REF_ABS"
)

case "$ANALYSIS_TYPE" in
  wastewater)
    ANALYSIS_ARGS=(
      --relatedness false
      --msa false
      --iqtree false
      --heatcluster false
      --phytreeviz false
    )
    ;;
  isolate)
    ANALYSIS_ARGS=(
      --relatedness true
      --msa nextclade
    )
    ;;
  *)
    echo "[ERROR] ANALYSIS_TYPE must be one of: wastewater | isolate"
    exit 4
    ;;
esac

echo "[INFO] Analysis type          : $ANALYSIS_TYPE"
echo "[INFO] Local Cecret dir       : $CECRET_DIR"
echo "[INFO] Input                  : $INPUT_PATH_ABS"
echo "[INFO] Output                 : $OUTDIR_ABS"
echo "[INFO] Primer set             : $PRIMER_SET"
echo "[INFO] Reference              : $REF_ABS"
echo "[INFO] Nextflow version       : $NXF_VER"
echo "[INFO] Offline mode           : $NXF_OFFLINE"
echo "[INFO] Profile                : $PROFILE"
echo "[INFO] Detected CPUs          : $TOTAL_CPUS"
echo "[INFO] Assigned CPUs          : $NXF_DEFAULT_CPUS"
echo "[INFO] Detected RAM           : ${TOTAL_MEM_GB} GB"
echo "[INFO] Assigned RAM           : $NXF_DEFAULT_MEMORY"
echo "[INFO] Queue size             : $NXF_EXECUTOR_QUEUE_SIZE"

nextflow run "$CECRET_DIR" \
  -profile "$PROFILE" \
  "${INPUT_ARGS[@]}" \
  "${COMMON_ARGS[@]}" \
  "${ANALYSIS_ARGS[@]}" \
  "${EXTRA_ARGS[@]}"

echo "[INFO] Done. Results in: $OUTDIR_ABS"
