# b9665 / entry7 — local qualification handoff (WIP)

This branch is a private local work-in-progress on upstream main ebbe1443140fa8a37f5090110efcf0fe87a3b8de. Do not publish until the owner approves final qualification and a sanitized review.

## Scope and provenance

- Upstream: hhhbwc/pico4_120hz v1.2.1. Upstream PR #3 covers eye-buffer and BackStep; PR #4 covers global b9666/entry6. This work adds the distinct 5.13.7 b9665 Sharp LS026B3SA entry7 profile, exact stock/candidate checks and rollback.
- Exact existing experimental implementation snapshots live in contrib/b9665-entry7. These are preserved development inputs, not replacement scripts for other upstream profiles. build-b9665.py takes a display artifact directory containing upstream/ and stock inputs, and builds the older experimental package. It must not be mistaken for the later refresh-aligned ZIP.
- All local source snapshots, candidate ZIPs, original firmware artifacts, private diagnostic logs, and 120 Hz-specific evidence are retained under local-work/display-20261231/ (Git excluded). Full personal integration notes are under local-work/original-qualification/. SHA-256 copy verification lives in local-work/SHA256SUMS-display.txt. The old source directories and TrueNAS evidence remain untouched; unrelated Virtual Desktop installer APK remains in the original artifact directory and is not copied.
- The authoritative currently tested private package is pico4-120hz-b9665-entry7-refresh-aligned.zip, SHA-256 07e1330134dc7e4ab6d5d39eb6c3d9742e1d97b82aaeb65a8d5b53c06a484e0c. No proprietary binaries, calibration, device logs, personal network details or partition images are staged in this branch.

## Verified status and next step

Exact profile 120 Hz and rollback to stock were tested. VRChat achieved near-native 120 FPS (119.14 sampled, 1.71% reprojected, 0 dropped); optical pass on successful boot. Two ordinary reboots reproduced lines. A single late screen off, 3 s wait, and screen on cleared them without changing 120 Hz. Root cause (panel phase/timing) remains unproved. No automatic late per-boot correction was qualified in the copied snapshot.

Next task: add b9665-only late resync to the existing Magisk service without changing other upstream profiles, preserve the first-flash behavior/disable option and exact stock recovery, test two ordinary reboots and owner optical confirmation. Do not change DTBO or panel timings for this targeted fix. Keep local artifacts private and continue in C:\Dev\Pico4-120Hz on feature/b9665-entry7. Coordinate with any already-running Pico session before relocating its active work; this copy is a snapshot, not a deletion/move of the source.
