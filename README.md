# dcm2bids-XA60-human

Tooling for converting **Siemens MAGNETOM Prisma syngo MR XA60 Enhanced DICOM**
into either a fully validated **BIDS** dataset or a **single‑series NIfTI** for
quick inspection.

Designed against a single-subject pilot (`hum_0779`) where each anatomical
acquisition is stored twice — once without (`rec-orig`) and once with
(`rec-norm`) the Siemens *Prescan Normalize* filter applied — and the BIDS
`rec-<label>` entity is used to keep both reconstructions distinguishable.

---

## Contents

| File | Purpose |
|------|---------|
| `convert.sh` | Full pipeline: DICOM → BIDS via `dcm2bids` + `bids-validator` + QC table. Idempotent. |
| `dicom2nii.sh` | Minimal one-series DICOM → NIfTI via `dcm2niix`. No BIDS. |
| `config.json` | `dcm2bids` configuration: T1w/T2w × `rec-{orig,norm}`. |
| `HANDOFF.md` | Project context, decisions, and gotchas from the bring-up. |
| `.gitignore` | Excludes logs and `nii_out/` from version control. |

---

## Requirements

A conda environment named `bids` containing:

```bash
conda create -n bids -c conda-forge \
    python=3.12 dcm2bids=3.2 dcm2niix
# bids-validator via deno (used only by convert.sh)
conda install -n bids -c conda-forge deno
deno install -g -n bids-validator jsr:@bids/validator
```

Both scripts auto-activate `bids`; you do not need to activate it manually.

Tested with:

- `dcm2bids` 3.2.0 (Python 3.12)
- `dcm2niix` v1.0.20260416
- `bids-validator` 2.4.1 (BIDS schema validation, via deno)

---

## Workflow 1 — DICOM → BIDS (`convert.sh`)

Use when you want a proper BIDS dataset: scaffolded root, JSON sidecars,
correctly entity-labelled NIfTIs (`sub-<id>_rec-{orig,norm}_T{1,2}w.nii.gz`),
plus a validator run and a QC summary.

### Usage

```bash
./convert.sh                                 # subject 01, default dicom/out dirs
./convert.sh 01                              # explicit subject
./convert.sh 02 /path/to/dicom               # subject + DICOM dir
./convert.sh 02 /path/to/dicom /path/out     # full override
```

Defaults:

- `SUBJECT = 01`
- `DICOM_DIR = ~/mri/hum_0779/dicom`
- `BIDS_DIR  = ~/mri/hum_0779/bids_dcm2bids`

### What it does

1. Activates the `bids` conda env and verifies `dcm2bids`, `dcm2bids_scaffold`,
   `dcm2niix`, `bids-validator`, and `python` are all on `PATH`.
2. If `${BIDS_DIR}/dataset_description.json` is missing, runs
   `dcm2bids_scaffold` to create the BIDS skeleton
   (`dataset_description.json`, `participants.{tsv,json}`, `README`,
   `.bidsignore`, `CHANGES`, `code/`, `derivatives/`, `sourcedata/`).
   **Subsequent runs leave the scaffold alone** — `--force` would wipe
   `sub-<label>/` and is deliberately not used here.
3. Runs `dcm2bids ... --force_dcm2bids` to (re)build `sub-<SUBJECT>/anat/`.
   The logs are tee’d to `dcm2bids.log`.
4. Runs `bids-validator` on the dataset; logs to `bids-validator.log`.
   The script exits non-zero if validation fails.
5. Prints a tab-separated QC table (one row per anat sidecar) with:
   `SeriesNumber`, `SeriesDescription`, `RepetitionTime`, `EchoTime`,
   `FlipAngle`, `InversionTime`, and a boolean `NORM` flag derived from
   `ImageTypeText`.

### Output tree (example)

```
bids_dcm2bids/
├── dataset_description.json
├── participants.tsv / participants.json
├── README · CHANGES · .bidsignore
├── code/  derivatives/  sourcedata/
├── tmp_dcm2bids/sub-01/      ← localizer, AAHead_Scout, anything unmatched
└── sub-01/anat/
    ├── sub-01_rec-orig_T1w.{nii.gz,json}
    ├── sub-01_rec-norm_T1w.{nii.gz,json}
    ├── sub-01_rec-orig_T2w.{nii.gz,json}
    └── sub-01_rec-norm_T2w.{nii.gz,json}
```

### How `config.json` matches series

`dcm2bids` 3.2 builds an **all-matches** graph (not first-match) and warns on
multi-matches, so the criteria for `rec-orig` and `rec-norm` must be **mutually
exclusive**. We exploit the structure of XA60’s `ImageTypeText`:

- NORM-reconstructed: 5-element list, `NORM` at position 3
  → criterion `["*", "*", "*", "NORM", "*"]`
- Plain reconstructed: 4-element list, no `NORM`
  → criterion `["*", "*", "*", "*"]`

`dcm2bids`’ `compare_list` requires the criterion list to have the **same
length** as the sidecar field — a naive `"ImageTypeText": ["NORM"]` will
silently match nothing.

Series 1 (localizer), 2/8 (AAHead_Scout), 3–5/9–11 (Scout MPR reformats), and
99 (PhoenixZIPReport) are not described in `config.json`, so they land in
`tmp_dcm2bids/sub-<SUBJECT>/` and are excluded from the BIDS tree.

### Idempotency / safety

- Scaffold creation is gated on the absence of `dataset_description.json`.
- `--force_dcm2bids` is used for the conversion only; it deletes and recreates
  `sub-<SUBJECT>/anat/`, leaving everything else (custom edits to
  `dataset_description.json`, `participants.tsv`, etc.) untouched.

### Remaining validator warnings

Two cosmetic classes survive even after `dataset_description.json` polish, and
are expected:

- `TOO_FEW_AUTHORS` — single-author dataset; intrinsic.
- `SIDECAR_KEY_RECOMMENDED` — `PulseSequenceType`, `SequenceName`,
  `SpoilingType`, `ParallelReductionFactorOutOfPlane`,
  `InstitutionalDepartmentName`, `PartialFourierDirection`. `dcm2niix` does
  not currently extract these from XA60 Enhanced DICOM nested sequences.

---

## Workflow 2 — Single-series DICOM → NIfTI (`dicom2nii.sh`)

Use when you only want a NIfTI for one acquisition (e.g. QC, registration
target, quick volumetry) and do not need BIDS, participants, sidecars on disk
in a particular layout, etc.

### Usage

```bash
./dicom2nii.sh /path/to/series                       # -> <series>/nii_out/
./dicom2nii.sh /path/to/series /path/to/output
```

The first form writes alongside the DICOMs themselves — convenient when the
DICOM share is mounted read‑write; supply an explicit output path if it is
not.

### What it does

1. Activates the `bids` conda env.
2. Runs:
   ```bash
   dcm2niix -z y -b y -ba y -f "%p" -o <out> <dicom_dir>
   ```
   - `-z y` — gzip the NIfTI
   - `-b y` — BIDS-style JSON sidecar
   - `-ba y` — anonymize the sidecar
   - `-f "%p"` — filename = SeriesDescription
3. Lists the resulting `*.nii*` / `*.json` files.

### Output

```
<series>/nii_out/
├── <SeriesDescription>.nii.gz
└── <SeriesDescription>.json
```

If the input directory contains more than one series, `dcm2niix` will emit
one NIfTI per series and may append `a` / `b` / … to disambiguate collisions
on `%p`. The script does **not** demultiplex variants the way `convert.sh`
does — point it at a folder that holds exactly the series you want.

### Working with a Windows-mounted network share

For shares like `Y:\MRI\…` exposed via WSL, mount once per WSL session:

```bash
sudo mkdir -p /mnt/y
sudo mount -t drvfs Y: /mnt/y
```

Then call `dicom2nii.sh /mnt/y/MRI/.../<series>` exactly as for a local path.

---

## When to use which

| You want… | Use |
|-----------|-----|
| A reusable, validated BIDS dataset for this subject/project | `convert.sh` |
| A single NIfTI from one series for inspection / registration | `dicom2nii.sh` |
| To add a new acquisition family (DWI, fMRI, fieldmap, …) | Edit `config.json`, then `convert.sh` |
| To re-export one previously converted series outside the BIDS tree | `dicom2nii.sh` on its DICOM folder |

---

## Notes / gotchas

- **XA60 Enhanced DICOM is one file per series.** `dcm2niix` ≥ v1.0.20241022
  handles it; older builds strip `RepetitionTime` / `EchoTime` / `FlipAngle`
  / `InversionTime` from nested sequences. Always check those four fields
  are non-empty in the produced sidecars.
- **No `auto_extract_entities`.** That CLI flag adds dcm2niix `BidsGuess`
  fields that would force `run-N` over our `rec-<label>` entity. Leave it off.
- **No `IntendedFor` decisions yet.** No fieldmap / no DWI in this pilot;
  add them when needed.
- **Physio.** If/when an fMRI run is added, expect `*_physio.dcm` siblings;
  describe them as `datatype: func`, `suffix: physio` in `config.json`.
- `participants.tsv` and `dataset_description.json` are scaffolded with
  placeholder content; `convert.sh` does **not** overwrite manual edits to
  them on re-run.
