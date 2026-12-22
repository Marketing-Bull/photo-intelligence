# Photo Intelligence roadmap

99 daily build targets from December 12, 2026 through March 20, 2027. Each day has one deliverable that can be tested on its own. The dates are planning targets. Move a release if a check fails, and carry the order forward.

Version 0.7 is the baseline. **Library Search** finds whole photos and videos. **Shot Browser** finds and labels specific moments. **Create Posts** turns footage into a draft shot list, hook, caption, or reel. The first cycle makes it easier to move through those three steps.

Keep media analysis on the Mac. Prefer Apple Intelligence when its image model is available and use an installed local Ollama vision model when needed. Read the Photos library in place. Store index data, edits, and projects separately, and write new media only for user-directed exports. Use synthetic fixtures and explicitly selected local samples for quality reviews.

## Release progress

Version 0.8.10 combines days 1–11. The flow test in `script/test_first_cycle.sh` covers the Swift workspace model, the real Python worker and local index, and AVFoundation reel preview and export. Fixtures supply synthetic files, Photos-style metadata, and fixed shot suggestions.

- [x] Days 1–3. Connected Library Search to Shot Browser and Create Posts. Tested coverage, background preview, stopping, and resuming.
- [x] Days 4–5. Added scoped empty-result guidance and labels for locally available media, previews, and unavailable video.
- [x] Days 6–7. Tested restored library, tab, searches, filters, and named filter combinations.
- [x] Days 8–10. Tested bounded analysis, review and advance, and job completion messages.
- [x] Day 11. Passed the search-to-export flow with a mixed-media vertical MP4 and verified the synthetic source file checksums.

Version 0.9.10 covers days 12–22. The benchmark in `tests/shot_quality_benchmark.py` establishes expected cuts, motion, abstentions, and reel trims on generated media. The search-to-MP4 regression test also passes.

- [x] Days 12–15. Built synthetic fixtures, checked cut detection against a fade, a flash, and continuous motion, and verified that the selected reel trim stays in the detected shot.
- [x] Days 16–18. Separated visible evidence from editorial reasons, excluded nearly uniform frames from automatic picks, and routed uncertain suggestions to review.
- [x] Days 19–21. Added exposure, edge sharpness, motion, and estimated vertical crop risk. Verified duplicate suppression and a toggle to see similar indexed moments.
- [x] Day 22. Compared Apple Intelligence and the installed local Ollama model with the same generated clips. Apple Intelligence stays the first choice.

The same release adds a read-only JSON CLI for agents with local shell access.

Version 0.10.10 covers days 23–33 and adds resumable photo summaries. The app stores corrections and summaries separately from the saved moment index.

- [x] Days 23–26. Tested normalized names, distinct Photos IDs for matching names, aliases, and explicit shot-level people with provenance.
- [x] Days 27–29. Added searchable facets and category subgroups. Tested category creation, rename aliases, merge, and retained links through the CLI.
- [x] Days 30–31. Tested previewing a filtered bulk edit, applying it, and restoring the earlier tags.
- [x] Days 32–33. Added provider and review dates. Verified the existing read-only index format and preservation of older tags and reviews, and ran the app flow through MP4 export.

Version 0.11.10 covers days 34–44. The search changes cache derived text vectors in memory and save shot collections in the separate corrections store.

- [x] Days 34–39. Verified removable inferred filters, exact phrases, inflected terms, ranked descriptions, Apple sentence embeddings, binding hard filters, and match evidence.
- [x] Days 40–43. Verified visual examples, exclusions, saved collections, favorites and reel picks, and ranked swaps with slot evidence.
- [x] Day 44. The six saved synthetic queries improved from 3 of 6 to 6 of 6 expected results in the top three, with empty results dropping from 3 to 0. The app flow also passed through reel export.

Version 0.12.10 covers days 45–55. The storyboard planner reads the saved moment index in place and stores template definitions and fit ratings in the corrections database.

- [x] Days 45–50. Verified reusable slots, fit estimates, capture context, coherent ordering, opener ranking, and the visible result required for a reveal.
- [x] Days 51–54. Tested editable beats, locked-shot refresh, copy review flags, distinct variations, and local template duplication, rename, and import.
- [x] Day 55. The saved storyboard fixtures completed recap, how-to, reveal, and quick-cut templates with distinct shots. Verified ratings and exports through the app workflow. Apple Intelligence also drafted a supported story on generated media.

Version 0.13.10 covers days 56–66. Projects and revisions are stored by Photos library in the app's local Application Support directory.

- [x] Days 56–59. Verified saved projects reopen with playable source thumbnails, bounded trims, reordered shots, and independent timing for repeated sources.
- [x] Days 60–63. Tested locked slots and pinned copy during refresh. Added parallel current and candidate previews, per-shot crop and safe-area guides, and pacing controls.
- [x] Days 64–66. Restored a prior revision after relinking by Photos ID. Reopened the mixed-media project and decoded its exported MP4 to verify the edited frame order, longer trim, and crop. Verified all fixture source checksums.

Version 0.14.4 covers days 67–71. The timeline reads the selected media directly. The local Speech Index holds original transcripts, and saved reel projects hold the edited on-screen text.

- [x] Day 67. Verified audio level and peak readings on quiet, silent, and clipped audio fixtures.
- [x] Days 68–69. Used the installed Apple Speech model to transcribe a synthetic clip with delayed speech, calculate a source-relative quote trim, and reload the timestamped transcript from the app-local index.
- [x] Days 70–71. Verified caption editing, invalid timing checks, and opening text placement survive project restart. Decoded the exported MP4 to check the opening text, both caption cues, and the gap between them.

Version 0.14.10 covers days 72–77. Saved projects remember the soundtrack reference, audio mix, and export preset.

- [x] Days 72–73. Reopened a saved soundtrack reference and decoded the rendered audio to check source timing, fades, clip levels, and music reduction under audible clips.
- [x] Days 74–75. Verified vertical, square, and landscape MP4 previews and checked byte-for-byte agreement between the preview and saved movie.
- [x] Days 76–77. Canceled encoding and saving, verified cleanup, and saved successfully on retry. Decoded a mixed-media export with HEIC, rotated, variable-frame-rate, and silent sources. Fixture source checksums and the existing library index checksum matched.

The next unchecked item is day 78, profiling a large library.

## Make the existing workflow clear and dependable

A first-time user can find a whole asset, find a specific shot, and turn it into a reel draft. Indexing can stop and resume safely.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 1 | 2026-12-12 | 0.8.0 | Connect the three tabs | Add actions to open a Library Search result in Shot Browser and carry selected shots into Create Posts. |
| 2 | 2026-12-13 | 0.8.1 | Show what the index has covered | Show indexed items, indexed moments, unavailable originals, and assets waiting for richer analysis. |
| 3 | 2026-12-14 | 0.8.2 | Resume indexing visibly | Show what was saved after a stop and what the next run will skip or resume. |
| 4 | 2026-12-15 | 0.8.3 | Explain empty results | Distinguish missing named people, inactive filters, cloud-only assets, and shots still awaiting analysis. |
| 5 | 2026-12-16 | 0.8.4 | Show usable local media | Mark whether an item has a usable local original, a Photos preview, or no local playable source. |
| 6 | 2026-12-17 | 0.8.5 | Preserve session state | Restore selected library, tab, shot filters, and last search after relaunch. |
| 7 | 2026-12-18 | 0.8.6 | Add saved footage scopes | Save and recall named combinations of album, person, date, media type, category, and role. |
| 8 | 2026-12-19 | 0.8.7 | Handle large analysis runs | Show scope size before analysis and offer a bounded first batch with progress and stop controls. |
| 9 | 2026-12-20 | 0.8.8 | Review shots in batches | Move through unreviewed suggestions with keyboard shortcuts for accept, edit, and skip. |
| 10 | 2026-12-21 | 0.8.9 | Make status messages actionable | Show what succeeded, what needs a retry, and which features work while analysis runs. |
| 11 | 2026-12-22 | 0.8.10 | Test the full first-use flow | Run search, preview, tagging, swap, and export on a fixed test library and verify restart recovery. |

## Improve shot evidence and tagging quality

Use a small reviewed benchmark to compare action descriptions, wrong tags, and missed shot boundaries against 0.7.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 12 | 2026-12-23 | 0.9.0 | Create a shot quality benchmark | Build a repeatable sample of photos and clips with expected visible actions, categories, and roles. |
| 13 | 2026-12-24 | 0.9.1 | Find cuts inside videos | Detect abrupt visual changes locally and use them to propose shot boundaries. |
| 14 | 2026-12-25 | 0.9.2 | Sample representative frames | Choose frames across each proposed shot and retain a middle frame for stable subjects. |
| 15 | 2026-12-26 | 0.9.3 | Distinguish motion from cuts | Compare adjacent frames before labeling visible activity or transitions. |
| 16 | 2026-12-27 | 0.9.4 | Improve grounded action tags | Ask for subject, action, setting, and framing, and score unsupported claims against the benchmark. |
| 17 | 2026-12-28 | 0.9.5 | Separate visual evidence from editorial fit | Store what the model sees separately from how the shot might work in a reel. |
| 18 | 2026-12-29 | 0.9.6 | Defer uncertain suggestions | Leave weak role or category suggestions empty and send those shots to the review queue. |
| 19 | 2026-12-30 | 0.9.7 | Add basic technical signals | Measure resolution, exposure, blur, and motion as distinct facets with user-visible explanations. |
| 20 | 2026-12-31 | 0.9.8 | Flag crop-sensitive shots | Show likely subject clipping when fitting landscape or square material into a vertical reel. |
| 21 | 2027-01-01 | 0.9.9 | Group near-duplicate moments | Collapse near-identical stills and neighboring video ranges while keeping all alternatives available. |
| 22 | 2027-01-02 | 0.9.10 | Compare Apple and Ollama on the benchmark | Measure quality, runtime, and unavailable cases locally and choose the default route for visual tagging. |

## Make people, categories, and corrections useful

A named person can be found through Photos metadata or an explicit app-local association. Reviews survive model refreshes.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 23 | 2027-01-03 | 0.10.0 | Normalize imported people names | Handle case, spacing, and duplicate display names while preserving distinct Photos people where identifiers are available. |
| 24 | 2027-01-04 | 0.10.1 | Clarify person evidence | Show whether a name comes from Photos for the whole item or from the user for a particular shot. |
| 25 | 2027-01-05 | 0.10.2 | Add app-local shot people | Let users attach or remove a person on a specific shot and search those associations. |
| 26 | 2027-01-06 | 0.10.3 | Support person aliases | Accept nicknames in search and expose aliases in a local people editor. |
| 27 | 2027-01-07 | 0.10.4 | Design the editable taxonomy | Define stable facets for subject, action, setting, framing, and visible text. |
| 28 | 2027-01-08 | 0.10.5 | Add category subgroups | Let users drill from broad categories into useful subsets such as cooking, serving, and plated food. |
| 29 | 2027-01-09 | 0.10.6 | Add custom categories | Create, rename, and merge local categories while keeping links on previously reviewed shots. |
| 30 | 2027-01-10 | 0.10.7 | Support scoped bulk edits | Preview the affected shots before adding or removing tags, categories, or person associations in bulk. |
| 31 | 2027-01-11 | 0.10.8 | Add undo for tagging changes | Restore previous review values for single-shot and bulk changes. |
| 32 | 2027-01-12 | 0.10.9 | Track model and review provenance | Show who supplied each suggestion, when it was generated, and which values have been reviewed. |
| 33 | 2027-01-13 | 0.10.10 | Verify taxonomy migrations | Upgrade a copy of an older index and check tags, people, aliases, and reviewed labels after restart. |

## Make retrieval work with natural requests

Measure whether expected shots show up near the top and whether hard filters exclude the wrong footage.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 34 | 2027-01-14 | 0.11.0 | Parse search intent into filters | Extract people, dates, media type, and simple exclusions into editable filter chips. |
| 35 | 2027-01-15 | 0.11.1 | Improve phrase and verb matching | Match quoted phrases and common forms such as pour and pouring while preserving exact-tag filters. |
| 36 | 2027-01-16 | 0.11.2 | Add ranked text search | Rank reviewed descriptions, semantic tags, Photos metadata, and filenames with useful field weights. |
| 37 | 2027-01-17 | 0.11.3 | Add local semantic search | Index shot descriptions locally so related phrases can retrieve a candidate even without exact wording. |
| 38 | 2027-01-18 | 0.11.4 | Combine semantic and exact matches | Keep selected people, categories, roles, and date filters binding while combining search scores. |
| 39 | 2027-01-19 | 0.11.5 | Show why each shot matched | Highlight matched evidence from descriptions, tags, people, or other metadata on the result. |
| 40 | 2027-01-20 | 0.11.6 | Add search by example | Use a selected photo or frame to retrieve visually similar shots on-device. |
| 41 | 2027-01-21 | 0.11.7 | Add negative filters | Exclude named people, tags, categories, duplicates, or weak technical qualities from a scope. |
| 42 | 2027-01-22 | 0.11.8 | Add collection and favorites views | Group shot results by candidates, library favorites, or user-created project collections. |
| 43 | 2027-01-23 | 0.11.9 | Add swap-specific ranking | Rank alternatives using the selected slot’s role, length, crop, and similarity to adjacent shots. |
| 44 | 2027-01-24 | 0.11.10 | Tune retrieval on saved queries | Compare recall near the top and empty-result rates across real-style queries on the test library. |

## Fit the story before writing the hook

Reels show distinct shots with a clear arc. Each template slot exposes its requirements and evidence.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 45 | 2027-01-25 | 0.12.0 | Define reusable template slots | Specify the role, target duration, motion, framing, and allowed media for each slot. |
| 46 | 2027-01-26 | 0.12.1 | Show template fit before generating | Count eligible shots by slot and surface missing material before starting a reel draft. |
| 47 | 2027-01-27 | 0.12.2 | Group shots into moments and events | Use date, place, album, and visible similarity to group footage likely to belong together. |
| 48 | 2027-01-28 | 0.12.3 | Build a coherent shot sequence | Favor a consistent subject or event and nearby shots that add new information. |
| 49 | 2027-01-29 | 0.12.4 | Choose stronger openers | Rank first shots using visual clarity, understandable action, and fit to the reel’s premise. |
| 50 | 2027-01-30 | 0.12.5 | Find believable payoffs | Require visible evidence of the result or reveal and flag weak ending candidates. |
| 51 | 2027-01-31 | 0.12.6 | Add editable story beats | Let the user adjust the setup, action, and payoff before refreshing unlocked selections. |
| 52 | 2027-02-01 | 0.12.7 | Ground hooks and captions in evidence | Generate copy from the chosen frames and flag unverified names, outcomes, or claims for review. |
| 53 | 2027-02-02 | 0.12.8 | Offer meaningful variations | Generate distinct angles on the same footage, with different opening shots and story emphasis. |
| 54 | 2027-02-03 | 0.12.9 | Add a local template library | Let users duplicate, rename, and import template definitions locally with a source or effective date. |
| 55 | 2027-02-04 | 0.12.10 | Review template outcomes | Compare completion, shot diversity, and user-rated fit for recap, tutorial, reveal, and quick-cut templates. |

## Turn shot lists into editable reels

A draft keeps locked shots, source trims, project history, and user edits through preview, swap, and relaunch.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 56 | 2027-02-05 | 0.13.0 | Save reel projects locally | Persist draft metadata, shot references, template, copy, and settings by project. |
| 57 | 2027-02-06 | 0.13.1 | Add a simple timeline | Show the sequence with playable thumbnails, lengths, and role labels. |
| 58 | 2027-02-07 | 0.13.2 | Trim with source handles | Set in and out points constrained to available local media and preview the chosen range. |
| 59 | 2027-02-08 | 0.13.3 | Reorder and duplicate shots | Drag to reorder and preserve each segment’s timing and source reference. |
| 60 | 2027-02-09 | 0.13.4 | Keep locks across new drafts | Preserve locked slots and pinned copy when regenerating selections for the same project. |
| 61 | 2027-02-10 | 0.13.5 | Swap with side-by-side previews | Play the current shot and its candidates, then apply a swap while preserving the slot timing where possible. |
| 62 | 2027-02-11 | 0.13.6 | Adjust crop per shot | Move the crop, set scale, and preview safe areas on the target canvas. |
| 63 | 2027-02-12 | 0.13.7 | Add pacing controls | Offer trim presets and show per-slot timing against the reel’s target duration. |
| 64 | 2027-02-13 | 0.13.8 | Keep a revision history | Restore earlier versions of a draft and compare changed shots, trims, and copy. |
| 65 | 2027-02-14 | 0.13.9 | Recover missing sources | Explain which clips moved or became unavailable and offer safe relinking through the Photos item identifier. |
| 66 | 2027-02-15 | 0.13.10 | Verify editor round trips | Save, reopen, trim, lock, swap, and render a mixed-media sequence with the expected frame order. |

## Improve audio, captions, and local export

Preview and export agree on timing, typography, and framing across common reel presets.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 67 | 2027-02-16 | 0.14.0 | Measure source audio | Identify audio presence and rough loudness so quiet, silent, and clipped clips are easy to spot. |
| 68 | 2027-02-17 | 0.14.1 | Transcribe supported clips locally | Generate timestamped speech locally and keep transcripts in the app index. |
| 69 | 2027-02-18 | 0.14.2 | Cut around speech | Find candidate quote ranges with clean starts and ends and preview them against the template. |
| 70 | 2027-02-19 | 0.14.3 | Add editable on-screen captions | Edit caption wording and timing while keeping the original transcript available. |
| 71 | 2027-02-20 | 0.14.4 | Add title and hook overlays | Preview placement, line breaks, and legibility against mobile interface safe areas. |
| 72 | 2027-02-21 | 0.14.5 | Add local soundtrack import | Reference user-selected audio files and preview music timing without copying them into Photos. |
| 73 | 2027-02-22 | 0.14.6 | Add basic audio mixing | Adjust clip and music levels, fades, and ducking with a preview meter. |
| 74 | 2027-02-23 | 0.14.7 | Add export presets | Offer vertical, square, and landscape presets with explicit resolution, frame rate, and file type. |
| 75 | 2027-02-24 | 0.14.8 | Check preview and export parity | Compare rendered frames and audio timing with the in-app preview on varied inputs. |
| 76 | 2027-02-25 | 0.14.9 | Make exports recoverable | Show progress and cancellation, choose unique output names by default, and clean incomplete temporary renders. |
| 77 | 2027-02-26 | 0.14.10 | Test the export matrix | Play exports from mixed Photos stills, HEIC images, rotated clips, variable frame rate, and silent video. |

## Make the app reliable at library scale

Benchmark a large local library and verify that interrupted indexing or failed export leaves saved work intact.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 78 | 2027-02-27 | 0.15.0 | Profile a large library | Measure launch time, private memory, search latency, and indexing speed against a recorded baseline. |
| 79 | 2027-02-28 | 0.15.1 | Keep the UI responsive during work | Separate progress updates from result refreshes and make search and preview usable during long batches. |
| 80 | 2027-03-01 | 0.15.2 | Reduce index growth | Store compact text and numeric features and show how much app-local disk space the index uses. |
| 81 | 2027-03-02 | 0.15.3 | Incrementally reconcile Photos changes | Refresh added, edited, and removed items with minimal reanalysis. |
| 82 | 2027-03-03 | 0.15.4 | Add windowed results | Page large shot lists with predictable selection and sorting. |
| 83 | 2027-03-04 | 0.15.5 | Make background work considerate | Add a user-controlled CPU or battery budget and pause or resume heavy local work. |
| 84 | 2027-03-05 | 0.15.6 | Add a local index backup | Export a verified index backup and restore it to a scratch location for inspection. |
| 85 | 2027-03-06 | 0.15.7 | Recover from corruption | Validate the index and rebuild derived data while recovering separately backed up reviews when possible. |
| 86 | 2027-03-07 | 0.15.8 | Audit read-only and network behavior | Verify file access against a test Photos package and confirm image inference uses the on-device or loopback path. |
| 87 | 2027-03-08 | 0.15.9 | Add opt-in local diagnostics | Export app and index health details with filenames, names, and other private fields excluded by default. |
| 88 | 2027-03-09 | 0.15.10 | Run interruption and duration tests | Interrupt a long indexing run and a render repeatedly and check persistence, cleanup, and restart behavior. |

## Prepare a dependable 1.0

Ship 1.0 when the supported workflow, data migration, model handling, and signed build pass the release checklist.

| Day | Date | Version | Improvement | Deliverable |
| ---: | --- | --- | --- | --- |
| 89 | 2027-03-10 | 0.16.0 | Add a first-run walkthrough | Explain the three tabs, index choices, permissions, and model status in the app. |
| 90 | 2027-03-11 | 0.16.1 | Check prerequisites in the app | Show what macOS, Apple Intelligence, FFmpeg, and any existing local fallback currently support. |
| 91 | 2027-03-12 | 0.16.2 | Make workspace switching clear | Show which Photos library and reel project are open and how each index is associated. |
| 92 | 2027-03-13 | 0.16.3 | Improve accessibility | Verify VoiceOver names and focus order for filters, preview, tagging, locks, and timeline. |
| 93 | 2027-03-14 | 0.16.4 | Improve keyboard control | Document and test common shortcuts for search, playback, next review, trim, and export. |
| 94 | 2027-03-15 | 0.16.5 | Test appearance and layout | Exercise narrow windows, long names and tags, enlarged text, and light and dark appearance. |
| 95 | 2027-03-16 | 0.16.6 | Package an installable release | Build a clean install package and confirm the app finds its bundled resources outside the development checkout. |
| 96 | 2027-03-17 | 0.16.7 | Verify signing and first launch | Validate the package signature and test opening from a clean macOS account on the supported system configuration. |
| 97 | 2027-03-18 | 0.16.8 | Verify the upgrade path | Upgrade from 0.7 and preserve the index, custom tags, and any compatible project data. |
| 98 | 2027-03-19 | 0.16.9 | Run the release candidate checklist | Repeat first-use, People filters, review, story generation, timeline, export, and offline scenarios. |
| 99 | 2027-03-20 | 1.0.0 | Release 1.0 when the checks pass | Publish the installable build and release notes through the user’s chosen distribution channel after approval. |
