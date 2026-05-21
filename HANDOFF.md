# Handoff — DICOM → BIDS conversion, project `hum_0779`

You are picking up an in-progress task from a previous Cursor chat that ran in
an empty-window (Windows/PowerShell) Cursor instance and could not execute WSL
commands. This Cursor window is opened from inside WSL Ubuntu-24.04, so you
have native bash, the `bids` conda env on PATH (after `conda activate bids`),
and access to all project files at `~/mri/hum_0779/`.

## Project context

Single-subject test dataset from a **Siemens MAGNETOM Prisma with syngo MR XA60**
software (Enhanced DICOM, one `.dcm` per series — see `~/mri/hum_0779/SeriesInfos.txt`).

```
~/mri/hum_0779/
├── dicom/                  # raw Siemens XA60 DICOMs (Enhanced, 1 file/series)
├── bids/                   # pre-existing BIDS produced by Brainlife ezBIDS
│                           # (sub-01_run-1/2_{T1w,T2w} + excluded scouts)
│                           # KEEP, used only for QC comparison
├── bids_dcm2bids/          # to be produced by this run (delete & recreate)
├── code/
│   ├── config.json         # dcm2bids configuration (already written, see below)
│   ├── HANDOFF.md          # this file
│   ├── dcm2bids.log        # to be written by the conversion command
│   └── bids-validator.log  # to be written by the validation command
└── SeriesInfos.txt         # protocol-level series list (DAG console export)
```

## Series inventory and conversion plan

XA60 series (from `SeriesInfos.txt` and `dcm2bids_helper` JSONs at
`~/data/helper/tmp_dcm2bids/helper/`):

| SeriesNumber | SeriesDescription              | ImageTypeText extras | BIDS target                  |
|--------------|--------------------------------|----------------------|------------------------------|
| 1            | localizer                      | —                    | exclude                      |
| 2, 8         | AAHead_Scout                   | scout                | exclude                      |
| 3–5, 9–11    | AAHead_Scout_MPR_{sag,cor,tra} | scout reformats      | exclude                      |
| 6            | T1w_MPR_0.8iso                 | (no NORM)            | `anat/sub-01_rec-orig_T1w`   |
| 7            | T1w_MPR_0.8iso                 | NORM                 | `anat/sub-01_rec-norm_T1w`   |
| 12           | T2w_SPC                        | (no NORM)            | `anat/sub-01_rec-orig_T2w`   |
| 13           | T2w_SPC                        | NORM                 | `anat/sub-01_rec-norm_T2w`   |
| 99           | PhoenixZIPReport               | —                    | exclude (dcm2niix ignores)   |

**Key decision (Plan A, user-approved):** Series 6/7 are the same physical
T1 acquisition with two reconstructions (no NORM vs Prescan Normalize filter
applied). Same for 12/13 (T2). The BIDS entity for "different reconstruction
of the same data" is `rec-<label>`, **not** `run-`. ezBIDS produced
`run-1/run-2`, which is technically a misuse of BIDS. We use `rec-orig` and
`rec-norm`.

## Tooling

```
conda activate bids
# verify:
dcm2bids --version          # 3.2.x
dcm2niix -v 2>&1 | head -1  # v1.0.20250506
bids-validator --version    # via deno
```

The bids env was created with miniforge + conda-forge, plus `deno install
-g -n bids-validator jsr:@bids/validator` for the maintained validator.

## Already done

1. `dcm2bids_helper -d ~/mri/hum_0779/dicom -o ~/data/helper` ran → helper
   JSONs confirm the inventory above (location is awkward;
   `~/mri/hum_0779/code/helper/` would be tidier for next subject).
2. `~/mri/hum_0779/code/config.json` was written (current content shown below).
3. A first conversion attempt failed because `dcm2niixOptions` was an object
   instead of a string; that is now fixed in the config.

### Current `config.json`

```json
{
    "dcm2niixOptions": "-b y -ba y -z y -f '%3s_%p'",
    "search_method": "fnmatch",
    "case_sensitive": true,
    "descriptions": [
        {
            "id": "T1w_norm",
            "datatype": "anat",
            "suffix": "T1w",
            "custom_entities": "rec-norm",
            "criteria": {
                "SeriesDescription": "T1w_MPR_0.8iso",
                "ImageTypeText": ["NORM"]
            }
        },
        {
            "id": "T1w_orig",
            "datatype": "anat",
            "suffix": "T1w",
            "custom_entities": "rec-orig",
            "criteria": {
                "SeriesDescription": "T1w_MPR_0.8iso"
            }
        },
        {
            "id": "T2w_norm",
            "datatype": "anat",
            "suffix": "T2w",
            "custom_entities": "rec-norm",
            "criteria": {
                "SeriesDescription": "T2w_SPC",
                "ImageTypeText": ["NORM"]
            }
        },
        {
            "id": "T2w_orig",
            "datatype": "anat",
            "suffix": "T2w",
            "custom_entities": "rec-orig",
            "criteria": {
                "SeriesDescription": "T2w_SPC"
            }
        }
    ]
}
```

**Why this works:** dcm2bids picks the **first** description whose criteria
all match. For SN7/13 (NORM present in `ImageTypeText`), the `_norm` entry
matches first. SN6/12 fail the `_norm` entry's NORM check, then match the
catch-all `_orig` entry. Localizer / AAHead_Scout / PhoenixZIPReport match
nothing → end up in `tmp_dcm2bids/` and are silently skipped.

## Your job

1. **Activate the env, sanity-check versions.**

2. **Run the conversion** (clean output dir first):

   ```bash
   rm -rf ~/mri/hum_0779/bids_dcm2bids

   dcm2bids \
     -d ~/mri/hum_0779/dicom \
     -p 01 \
     -c ~/mri/hum_0779/code/config.json \
     -o ~/mri/hum_0779/bids_dcm2bids \
     --force_dcm2bids 2>&1 | tee ~/mri/hum_0779/code/dcm2bids.log
   ```

3. **Inspect the tree** — must look like:

   ```
   bids_dcm2bids/
   ├── dataset_description.json
   ├── participants.tsv / .json
   ├── README
   ├── .bidsignore
   ├── CHANGES
   ├── tmp_dcm2bids/sub-01/   (scouts, localizer, PhoenixZIP)
   └── sub-01/anat/
       ├── sub-01_rec-norm_T1w.{nii.gz,json}
       ├── sub-01_rec-orig_T1w.{nii.gz,json}
       ├── sub-01_rec-norm_T2w.{nii.gz,json}
       └── sub-01_rec-orig_T2w.{nii.gz,json}
   ```

4. **QC: diff one sidecar against the ezBIDS reference**

   ```bash
   diff <(jq -S 'del(.BidsGuess, .ConversionSoftwareVersion)' \
            ~/mri/hum_0779/bids/sub-01/anat/sub-01_run-2_T1w.json) \
        <(jq -S 'del(.BidsGuess, .ConversionSoftwareVersion)' \
            ~/mri/hum_0779/bids_dcm2bids/sub-01/anat/sub-01_rec-norm_T1w.json)
   ```

   Expected: empty diff, or only `PatientName`/`PatientID`/`PatientAge`/
   `PatientSize` differences (ezBIDS sometimes adds/strips these). Geometry,
   TR/TE/FA/InversionTime, ImageType, SeriesNumber must be identical.

5. **Validate** — should pass clean (or with warnings only about
   `Authors`/`Acknowledgements` missing, which we'll fix in
   `dataset_description.json` afterwards):

   ```bash
   bids-validator ~/mri/hum_0779/bids_dcm2bids 2>&1 \
     | tee ~/mri/hum_0779/code/bids-validator.log
   ```

6. **If clean, write the final `~/mri/hum_0779/code/convert.sh`** that:
   - takes `SUBJECT` as `$1` (default `01`),
   - takes source DICOM dir as `$2` (default `~/mri/hum_0779/dicom`),
   - takes output BIDS dir as `$3` (default `~/mri/hum_0779/bids_dcm2bids`),
   - sources conda + activates the `bids` env,
   - runs the conversion with `--force_dcm2bids`,
   - runs the validator,
   - emits a small QC summary (`jq` over key sidecar fields:
     `SeriesNumber`, `SeriesDescription`, `RepetitionTime`, `EchoTime`,
     `FlipAngle`, presence of NORM in `ImageTypeText`),
   - is idempotent and safe to re-run,
   - returns nonzero on conversion or validation failure,
   - writes logs to `~/mri/hum_0779/code/{dcm2bids,bids-validator}.log`.
   Make it readable with comments and `set -euo pipefail`.

7. **Optionally fix `dataset_description.json`** with proper `Name`,
   `Authors`, `License`, and add a `participants.json` entry for sex/age
   to mirror ezBIDS's metadata (cf. `~/mri/hum_0779/bids/`).

## Important notes / gotchas

- `--auto_extract_entities` must be **OFF** (it isn't a config field; it's a
  CLI flag — leave it off). With it on, dcm2niix's `BidsGuess` would push
  `run-6/run-7` and the rec- entities would be lost.
- XA60 is `EnhancedMRImageStorage` (one `.dcm` per series). `dcm2niix`
  ≥ v1.0.20241022 handles it fine; check `RepetitionTime`, `EchoTime`,
  `FlipAngle`, `InversionTime` are non-empty in produced JSONs — known
  XA60 nested-sequence bugs in older versions strip these.
- The PMU/physio files don't exist in this study (no fMRI). If/when fMRI
  is added, expect `*_physio.dcm` siblings; they need their own
  description with `datatype: func` and `suffix: physio`.
- No fieldmap, no DWI → no `IntendedFor` headaches yet.
- There's a non-BIDS `sub-01_run-2_T1w-TO-IK.trf` in the ezBIDS folder —
  leave it alone, it's the user's manual transform.

## Hand back

When done, leave behind: `convert.sh`, the two logs, the populated
`bids_dcm2bids/` tree. Mention any validator warnings worth fixing.
