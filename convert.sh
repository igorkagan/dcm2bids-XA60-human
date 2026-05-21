#!/usr/bin/env bash
# DICOM -> BIDS conversion for project hum_0779 (Siemens MAGNETOM Prisma, XA60).
#
# Idempotent: re-runs cleanly. The BIDS scaffold (dataset_description.json,
# participants.tsv/json, README, .bidsignore, CHANGES) is created on first run
# and preserved on subsequent runs; only the sub-<label>/ tree is rebuilt
# (--force_dcm2bids deletes and re-creates it).
#
# Usage:
#   ./convert.sh                       # defaults
#   ./convert.sh 01                    # SUBJECT only
#   ./convert.sh 02 /path/to/dicom     # SUBJECT + DICOM dir
#   ./convert.sh 02 /path/to/dicom /path/to/bids_out
#
# Exits non-zero on conversion or validation failure.

set -euo pipefail

SUBJECT="${1:-01}"
DICOM_DIR="${2:-$HOME/mri/hum_0779/dicom}"
BIDS_DIR="${3:-$HOME/mri/hum_0779/bids_dcm2bids}"

CODE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${CODE_DIR}/config.json"
DCM2BIDS_LOG="${CODE_DIR}/dcm2bids.log"
VALIDATOR_LOG="${CODE_DIR}/bids-validator.log"

# Activate the bids conda env without assuming the caller already did.
CONDA_BASE="$(conda info --base 2>/dev/null || true)"
if [[ -z "${CONDA_BASE}" ]]; then
    echo "ERROR: conda not found on PATH." >&2
    exit 1
fi
# shellcheck disable=SC1091
source "${CONDA_BASE}/etc/profile.d/conda.sh"
conda activate bids

for bin in dcm2bids dcm2bids_scaffold dcm2niix bids-validator python; do
    command -v "${bin}" >/dev/null 2>&1 || { echo "ERROR: ${bin} missing from PATH" >&2; exit 1; }
done

[[ -d "${DICOM_DIR}" ]] || { echo "ERROR: DICOM dir not found: ${DICOM_DIR}" >&2; exit 1; }
[[ -f "${CONFIG}"   ]] || { echo "ERROR: config not found: ${CONFIG}"       >&2; exit 1; }

echo "=== hum_0779 DICOM -> BIDS ==="
echo "  subject : sub-${SUBJECT}"
echo "  dicom   : ${DICOM_DIR}"
echo "  bids    : ${BIDS_DIR}"
echo "  config  : ${CONFIG}"
echo

# Scaffold the BIDS root (one-time). dcm2bids no longer creates these files;
# dcm2bids_scaffold is required for a valid BIDS root. Re-runs MUST NOT pass
# --force, which would wipe sub-<label>/.
if [[ ! -f "${BIDS_DIR}/dataset_description.json" ]]; then
    mkdir -p "${BIDS_DIR}"
    echo "[scaffold] creating BIDS skeleton in ${BIDS_DIR}"
    dcm2bids_scaffold -o "${BIDS_DIR}"
fi

echo "[convert] running dcm2bids (logs -> ${DCM2BIDS_LOG})"
dcm2bids \
    -d "${DICOM_DIR}" \
    -p "${SUBJECT}" \
    -c "${CONFIG}" \
    -o "${BIDS_DIR}" \
    --force_dcm2bids 2>&1 | tee "${DCM2BIDS_LOG}"

echo
echo "[validate] running bids-validator (logs -> ${VALIDATOR_LOG})"
set +e
bids-validator "${BIDS_DIR}" 2>&1 | tee "${VALIDATOR_LOG}"
validator_rc=${PIPESTATUS[0]}
set -e
if [[ ${validator_rc} -ne 0 ]]; then
    echo "ERROR: bids-validator failed (rc=${validator_rc}). See ${VALIDATOR_LOG}" >&2
    exit "${validator_rc}"
fi

# ---- QC summary ---------------------------------------------------------
# Reads key acquisition fields from every sidecar in sub-<SUBJECT>/anat and
# prints a compact tab-separated table. Uses python (jq is not in the env).
echo
echo "[QC] sidecar summary"
ANAT_DIR="${BIDS_DIR}/sub-${SUBJECT}/anat"
if [[ -d "${ANAT_DIR}" ]]; then
    python - <<PYEOF
import json, glob, os
anat = "${ANAT_DIR}"
keys = ["SeriesNumber", "SeriesDescription", "RepetitionTime",
        "EchoTime", "FlipAngle", "InversionTime"]
header = ["file"] + keys + ["NORM"]
print("\t".join(header))
for p in sorted(glob.glob(os.path.join(anat, "*.json"))):
    with open(p) as f:
        j = json.load(f)
    norm = "NORM" in (j.get("ImageTypeText") or [])
    row = [os.path.basename(p)] + [str(j.get(k)) for k in keys] + [str(norm)]
    print("\t".join(row))
PYEOF
else
    echo "  (no anat dir found at ${ANAT_DIR})"
fi

echo
echo "=== done ==="
