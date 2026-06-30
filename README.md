# dcm2bids-XA60-human

Tooling for converting **Siemens MAGNETOM Prisma syngo MR XA60 Enhanced DICOM**
into either a fully validated **BIDS** dataset or NIfTI files for quick inspection.

**Code** lives in this repo (Dropbox, GitHub-backed). **Data** lives on the Windows
`E:` drive under `E:\MRI\Human\{study}\`. All conversion runs in **WSL Ubuntu**
using the conda env `bids` — no Windows binaries in the repo.

---

## WSL + Windows filesystem

| Role | Windows | WSL (use these paths in scripts / Cursor) |
|------|---------|-------------------------------------------|
| Git repo | `E:\Dropbox\Sources\Repos\dcm2bids-XA60-human` | `/mnt/e/Dropbox/Sources/Repos/dcm2bids-XA60-human` |
| Study data | `E:\MRI\Human\{study}\` | `/mnt/e/MRI/Human/{study}/` |
| Tools | — | `~/miniforge3/envs/bids` |

`E:` auto-mounts at `/mnt/e`. Network drives (`Y:`, etc.) do **not** — mount once
per WSL session:

```bash
sudo mkdir -p /mnt/y && sudo mount -t drvfs Y: /mnt/y
```

**Cursor:** open the WSL path `/mnt/e/Dropbox/Sources/Repos/dcm2bids-XA60-human`
as the workspace — not `\\wsl.localhost\...` UNC (cmd/PowerShell cwd breaks on UNC).

### Per-study data layout

```
E:\MRI\Human\{study}\
├── dicom\              raw export (s01/, s02/, … or flat .dcm)
├── dicom\nii_out\      NIfTI output from dicom2nii_study.sh (optional)
│   ├── anat\  swi\  dwi\  mra\
│   └── README.md
└── bids\               BIDS output from convert.sh
```

Pilot studies:

- `hum_0779` — XA60 Enhanced DICOM, `rec-orig` / `rec-norm` T1w/T2w
- `IK2026` — Classic DICOM, multi-modality (T1 pre/post contrast, SWI, DWI, MRA)

### Bootstrap

Every session:

```bash
cd /mnt/e/Dropbox/Sources/Repos/dcm2bids-XA60-human
source env.sh                          # sets REPO_ROOT, MRI_DATA_ROOT, activates bids
cp studies/hum_0779.env.example studies/hum_0779.env   # once
source studies/hum_0779.env            # sets DICOM_DIR, BIDS_DIR for that study
```

`studies/*.env` is gitignored (may contain patient IDs). Only `*.env.example` is tracked.

---

## Contents

| File | Purpose |
|------|---------|
| `env.sh` | Path roots + conda `bids` activation |
| `studies/*.env.example` | Per-study `DICOM_DIR` / `BIDS_DIR` / `NII_OUT` |
| `convert.sh` | DICOM → BIDS via `dcm2bids` + `bids-validator` + QC table |
| `dicom2nii.sh` | One DICOM series → NIfTI (minimal) |
| `dicom2nii_study.sh` | Whole study → NIfTI, split into anat/swi/dwi/mra |
| `config.json` | `dcm2bids` config: T1w/T2w × `rec-{orig,norm}` |
| `HANDOFF.md` | Project context and gotchas from bring-up |

---

## Requirements

```bash
conda create -n bids -c conda-forge python=3.12 dcm2bids=3.2 dcm2niix
conda install -n bids -c conda-forge deno
deno install -g -n bids-validator jsr:@bids/validator
```

Tested: `dcm2bids` 3.2.0 · `dcm2niix` v1.0.20260416 · `bids-validator` 2.4.1

After cloning on a drvfs-mounted drive:

```bash
git config core.fileMode false
chmod +x convert.sh dicom2nii.sh dicom2nii_study.sh
```

---

## Workflow 1 — DICOM → BIDS (`convert.sh`)

For XA60 Enhanced DICOM with Prescan Normalize dual reconstructions.

```bash
source env.sh && source studies/hum_0779.env
./convert.sh 01
# or explicit paths:
./convert.sh 01 /mnt/e/MRI/Human/hum_0779/dicom /mnt/e/MRI/Human/hum_0779/bids
```

Requires `DICOM_DIR` and `BIDS_DIR` (from study `.env` or args 2–3).

Output:

```
bids/
├── dataset_description.json  participants.{tsv,json}  README  …
├── tmp_dcm2bids/sub-01/      scouts, localizer (unmatched)
└── sub-01/anat/
    ├── sub-01_rec-orig_T1w.{nii.gz,json}
    ├── sub-01_rec-norm_T1w.{nii.gz,json}
    ├── sub-01_rec-orig_T2w.{nii.gz,json}
    └── sub-01_rec-norm_T2w.{nii.gz,json}
```

### `config.json` matching

Criteria must be **mutually exclusive** (dcm2bids 3.2 matches all descriptions,
not first-match). XA60 `ImageTypeText`:

- NORM (5 elements): `["*", "*", "*", "NORM", "*"]` → `rec-norm`
- plain (4 elements): `["*", "*", "*", "*"]` → `rec-orig`

A naive `"ImageTypeText": ["NORM"]` silently matches nothing (`compare_list`
requires equal list lengths).

---

## Workflow 2 — DICOM → NIfTI

### Single series (`dicom2nii.sh`)

```bash
source env.sh && source studies/IK2026.env
./dicom2nii.sh "$DICOM_DIR/s19"
# -> .../s19/nii_out/<SeriesDescription>.nii.gz
```

Point at a folder with **one series only**.

### Whole study (`dicom2nii_study.sh`)

```bash
source env.sh && source studies/IK2026.env
./dicom2nii_study.sh
# uses DICOM_DIR and NII_OUT from study env
```

Runs `dcm2niix` recursively, drops per-frame MIP clutter (`*_i[0-9]*`, never
`*_iso_*`), sorts into `anat/`, `swi/`, `dwi/`, `mra/` by series name.

---

## When to use which

| Goal | Script |
|------|--------|
| Validated BIDS dataset (XA60, rec-orig/rec-norm) | `convert.sh` |
| One series → NIfTI | `dicom2nii.sh` |
| Full study → NIfTI by modality | `dicom2nii_study.sh` |
| New acquisition type | Edit `config.json`, then `convert.sh` |

---

## Notes

- **XA60 Enhanced DICOM:** one `.dcm` per series. Check TR/TE/FA/InversionTime in
  sidecars (`dcm2niix` ≥ v1.0.20241022 required).
- **No `auto_extract_entities`** on dcm2bids CLI — would force `run-N` over `rec-<label>`.
- **Do not store NIfTI/BIDS outputs in this Dropbox repo** — keep them under
  `E:\MRI\Human\{study}\`.
- `participants.tsv` / `dataset_description.json` scaffold is created once;
  `convert.sh` does not overwrite manual edits on re-run.
