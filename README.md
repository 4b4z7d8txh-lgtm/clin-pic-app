# ClinPic — Photo Duplicate & Similarity Cleaner (iOS)

A privacy-first iOS app that scans the photo library **entirely on-device**, finds duplicate and near-duplicate photos (with special sensitivity to burst sequences shot within a configurable time window), scores every photo against photographic quality criteria, recommends the best keeper per group, and lets the user clean up photo-by-photo, by swiping, or with one-tap **Smart Cleanup** — all guarded by a stackable, post-detection **Smart Filters** layer that can protect specific people, all people, animals, favorites, screenshots and whole albums from any deletion batch.

Built to match the core experience of the *Clever Cleaner* benchmark (Similars, Heavies, Swipe, Screenshots, Lives) and extend it with content-aware filtering and per-photo "why was this flagged" transparency.

## Requirements

- Xcode 16+, iOS 17.0 minimum deployment target (iOS 18+ unlocks the Vision aesthetics score — the app degrades gracefully below that)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate the project file

```bash
brew install xcodegen
xcodegen generate        # produces ClinPic.xcodeproj
open ClinPic.xcodeproj
```

Run the unit tests with **⌘U** or:

```bash
xcodebuild test -project ClinPic.xcodeproj -scheme ClinPic \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

> Note: Neural-Engine-backed Vision requests (`CalculateImageAestheticsScoresRequest`, feature prints) do not run on the Simulator — end-to-end scanning behaviour must be verified on physical hardware. The unit-test suite targets the pure logic layer and runs anywhere.

## Architecture

```
ClinPic/
├── App/                    SwiftUI app entry
├── Models/                 PhotoItem, PhotoCluster, QualityScore,
│                           ContentTags, SmartFilter, ScanSettings
├── Engine/                 PURE, unit-tested core logic (no PhotoKit/Vision):
│   ├── TimestampClusterer  sliding time-window burst grouping (+GPS signal)
│   ├── PerceptualHash      64-bit dHash + Hamming distance
│   ├── SimilarityGrouper   merges exact/burst/near-duplicate signals
│   ├── FilterEngine        post-detection smart-filter application
│   └── EyeOpenness         eye-aspect-ratio blink heuristic
├── Services/               platform integrations:
│   ├── PhotoLibraryService PhotoKit enumeration, pixel access, deletion
│   ├── ImageAnalysisService SHA-256, dHash frontend, Laplacian sharpness,
│   │                       exposure/noise, faces, humans/animals (Vision)
│   ├── QualityScorer       composite score + iOS 18 aesthetics gate
│   ├── PersonMatcher       tagged-person identity matching (face feature prints)
│   ├── ScanEngine          cancellable, thermally-throttled pipeline orchestrator
│   ├── AnalysisCache       SwiftData cache (no re-analysis across launches)
│   └── DeletionService     staging, undo-last-batch, recoverable-trash commit
├── ViewModels/             AppViewModel (scan state + live filter application)
└── Views/                  Similars/Bursts/Screenshots/Heavies/Swipe tabs,
                            cluster detail, Smart Filters panel, deletion
                            summary, settings
ClinPicTests/               XCTest suite for the Engine + staging logic
```

The split is deliberate: everything in `Engine/` (and the scoring math in `Models/`) is pure Swift with no Apple-framework dependencies beyond CoreGraphics/CoreLocation value types, so the detection, ranking and filtering behaviour is fully unit-testable. `Services/` adapts PhotoKit and Vision into that core.

## How each requirement is met

### Detection engine (spec §4.1)

| Signal | Implementation |
|---|---|
| Exact duplicates | File-size collision prefilter → SHA-256 (`CryptoKit`) of original bytes; identical hashes always group, even with no metadata |
| Near-duplicates | 64-bit dHash over a 9×8 grayscale downsample + `VNGenerateImageFeaturePrintRequest` distance as a second opinion |
| Burst clustering | Sliding time window over `PHAsset.creationDate` (default **5 s**, user-adjustable **1–30 s**), validated by visual similarity when hashes exist; falls back to time alone for undecodable formats (RAW edge case) |
| Geolocation signal | Optional: a >100 m GPS jump splits a burst even inside the window; missing GPS never splits |
| Sensitivity | Strict / Balanced / Loose presets tune both the Hamming and feature-print thresholds |

`SimilarityGrouper` merges the three signals in priority order (exact → burst → cross-time near-duplicate) without double-counting.

### Quality scoring (spec §4.2)

Composite score = weighted blend of sharpness (Laplacian variance via `vImage`), exposure (histogram clipping), noise, rule-of-thirds composition, face quality (eye-openness via eye-aspect-ratio on Vision landmarks, face sharpness, prominence) and relative resolution (originals preferred over edited derivatives). On iOS 18+ the Vision `CalculateImageAestheticsScoresRequest.overallScore` is blended in at 50% and its `isUtility` flag feeds the screenshot/document filter. Weights are user-tunable in Settings; the face weight is redistributed when no face is present so landscapes aren't penalised. The top-ranked photo per cluster is flagged **Keep**; every other member gets explicit reasons ("Blurrier than the best shot", "Eyes closed or blinking", "Lower resolution than the kept version", …).

### Review & deletion (spec §4.3)

- **One-by-one**: cluster detail view with tap-to-override keeper and per-photo reasons
- **Batch**: *Smart Cleanup* accepts recommendations across all (filtered) clusters in one tap
- **Grouped stacks**: scrollable cluster grid, expandable per stack
- **Swipe**: left = delete, right = keep, with reasons under the card
- Deletions are staged first (running "frees X MB" summary, per-photo unstage, **undo last batch**), then committed through `PHAssetChangeRequest.deleteAssets`, which routes to the system **Recently Deleted** album (~30-day recovery — never immediate permanent deletion); iOS additionally shows its own confirmation sheet.

### Post-detection Smart Filters (spec §4.4 — the differentiator)

Protective rules applied *after* clustering, toggleable per session, stackable with **AND/OR** logic, with a live count of photos remaining in the deletion queue and photos protected:

- **Specific person** — enroll 1–5 sample photos; face crops are matched via Vision feature prints (a bundled Core ML face-embedding model can drop in behind the same `PersonMatcher` interface)
- **Any person** (`VNDetectHumanRectanglesRequest` + face detection), **animals** (`VNRecognizeAnimalsRequest`), **landscapes-only** (inverted rule: only photos with no people *and* no animals stay deletable)
- **Screenshots/documents** (media subtype + iOS 18 `isUtility`), **Favorites**, **protected albums**
- Rule sets can be saved as named **presets**; the active rules persist across launches

### Non-functional (spec §5)

- **Privacy**: every stage runs on-device; `isNetworkAccessAllowed = false` on all PhotoKit requests; no networking code exists in the target
- **Performance**: analysis images are downsampled to ≤1024 px; SHA-256 only runs on file-size collisions; expensive Vision work runs only on clustered photos; SwiftData caches hashes/scores per `localIdentifier` so relaunches skip re-analysis; the scan is cancellable between photos with per-phase progress
- **Battery/thermal**: the pipeline backs off under `ProcessInfo.thermalState` pressure
- **Accessibility**: labels/hints on interactive elements, symbol + text (not colour-only) keep/delete indicators, Dynamic Type-friendly layouts
- **No ads / no dark patterns**

### Tests (spec §7)

`ClinPicTests/` covers the required edge cases at the logic layer: photos with **no metadata** (still exact-dup detectable, reported not dropped), **RAW/undecodable** formats (hash-less bursts fall back to the time window), **videos & Live Photos** (media kind carried through, surfaced in Heavies/Lives), boundary conditions of the time window, GPS splits, dHash bit math, sensitivity threshold ordering, weight redistribution/blending, keeper ranking, deletion reasons, every filter rule, AND/OR stacking, live queue counts, and staging/undo semantics.

## Known limitations / next steps

- Person matching uses face-crop feature prints — good precision for well-lit frontal faces; swap in a dedicated face-embedding Core ML model for harder cases (the interface is ready).
- `BGProcessingTask` registration for fully backgrounded scans is scaffolded via the Info.plist permitted identifier but the scheduling call is left for a follow-up.
- Heavies offers delete only; compress-in-place and Live-Photo→still conversion (Lives tab) are the next benchmark-parity items (spec §4.5 extensions).
- Android (ML Kit/MediaStore) follows the same Engine/Services split when ported.
