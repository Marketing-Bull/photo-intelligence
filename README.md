<p align="center">
  <img src="Assets/AppIcon.png" width="112" alt="Photo Intelligence app icon">
</p>

<h1 align="center">Photo Intelligence for Mac</h1>

<p align="center"><strong>Find the best shots in your Apple Photos library and turn them into reels, on your Mac.</strong></p>

<p align="center">
  <a href="#install-it">Install</a> ·
  <a href="#use-it">Use it</a> ·
  <a href="#full-guide">Full guide</a> ·
  <a href="#search-from-claude-or-codex">Claude and Codex</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

<p align="center">
  <a href="deliverables/photo-intelligence-explainer.mp4"><img src="deliverables/photo-intelligence-explainer.gif" width="300" alt="Photo Intelligence explainer: find a moment, build a story, edit the timeline and export a reel"></a>
</p>

<p align="center"><a href="deliverables/photo-intelligence-explainer.mp4">Watch the 29-second explainer with sound</a></p>

## What it is

Photo Intelligence is a Mac app that works on top of Apple Photos. It helps you:

- **Find a shot** by typing what you remember, like `dogs from 2024` or `videos from last month`.
- **Pick the good moments** inside your photos and videos, tagged by the job they do: opener, action, cutaway, payoff.
- **Get a draft post** with a shot list, a hook and a caption.
- **Export a reel** as a vertical, square or landscape MP4. Carousels come out as a photo plan to follow.

Your originals stay where they are. The app reads your library without changing it, and the analysis runs on your Mac.

## Who it is for

- **Creators and small business owners** with thousands of photos and videos and no time to dig through them.
- **Marketers and social media managers** who make reels from footage they already have.
- **People who use Claude Code or Codex** and want it to search their photo library from the command line.

There is no download to double-click yet, so installing it takes a few commands in Terminal.

## Install it

**What you need**

| You need | Why |
| --- | --- |
| A Mac with macOS 14 or later | Runs the app |
| [Xcode](https://developer.apple.com/xcode/), opened once with its license accepted | Builds the app |
| [Homebrew](https://brew.sh) | Installs Python and FFmpeg |
| Python 3.11 | Reads your Photos library |
| FFmpeg | Reads video |
| macOS 27 with Apple Intelligence, **or** [Ollama](https://ollama.com) with a vision model | Suggests tags and drafts posts |

Search works without the last one. Speech transcription needs macOS 27.

**1. Install Python and FFmpeg.** With Homebrew:

```sh
brew install python@3.11 ffmpeg
```

**2. Download and build the app.**

```sh
git clone https://github.com/Marketing-Bull/photo-intelligence.git
cd photo-intelligence
"$(brew --prefix python@3.11)/bin/python3.11" -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
./script/build_and_run.sh
```

The app opens when the build finishes. You'll find it at `dist/Photo Intelligence.app`. Keep it in that folder, because it uses the Python setup next to it.

On first launch the app reads your main Photos library, in read-only mode. To try the build on sample media before it opens your library, run `./script/test_first_cycle.sh` in place of the last command. It makes its own synthetic photos and videos and checks search, tagging and reel export.

If the build says it requires Xcode, run `sudo xcode-select -s /Applications/Xcode.app` and try again. If your copy of Xcode has another name, use that name.

**3. No Apple Intelligence?** On macOS 27, look in System Settings under Apple Intelligence & Siri. If it's off or missing, install Ollama, then get a vision model:

```sh
ollama pull qwen2.5vl:7b
```

To update later, run `git pull` and then `./script/build_and_run.sh` again.

## Use it

The app opens your main Photos library. To use another one, click **Choose Library**. The first load can take about a minute on a large library.

### 1. Search your library

Open **Library Search** and type what you remember: a person, place, date or subject. Click a result to preview it.

<img src="Marketing/Source/Search.png" width="760" alt="Library Search showing results for California in July 2026 with a preview of a surfer on the beach">

### 2. Pick your shots

Open **Shot Browser** and click **Index Source** so the app can look inside your photos and videos. Click **Auto-Tag Scope** to have it suggest tags and roles. Then click **Pick for Reel** on up to five moments.

<img src="Marketing/Source/Browse.png" width="760" alt="Shot Browser with a list of tagged moments and a preview of a surfer riding a wave">

### 3. Get a draft

Click **Make Reel from Picks** to use your own shots. Or open **Create Posts**, type a topic and click **Generate Ideas** to have the app choose. You can edit the hook and caption, and swap any shot.

<img src="Marketing/Source/Draft.png" width="760" alt="Create Posts with a drafted hook, caption and shot list">

### 4. Export your reel

Click **Edit Timeline** to trim and reorder, add captions or mix in music. Then click **Assemble Reel**, preview it and choose **Export MP4**.

<img src="Marketing/Source/Export.png" width="560" alt="Assemble Reel window with a preview, the five-shot order and the Export MP4 button">

*The screenshots and explainer show a demo library with sample pictures.*

## Your privacy

- The app reads your Photos library in read-only mode. It does not move, change or delete your media.
- Tagging, drafting and transcription run on your Mac, through Apple Intelligence, Apple Speech or a local Ollama model.
- Tags, edits and saved projects stay in `~/Library/Application Support/Photo Intelligence`.
- If you connect Claude or Codex, the search results it reads, such as names, tags and dates, go to that AI service.

---

# Full guide

Open a section for the details.

<details>
<summary><strong>Search and preview</strong></summary>

The app opens the default library under `~/Pictures`. Use **Choose Library** in the toolbar for a different Photos library. Allow about a minute for the first load on a large library. The app keeps its search index in memory until you quit or reload.

Enter a search such as `photos of dogs from 2024`, `photos with "Taylor Example" in New York`, or `videos from last month`. Search matches Apple metadata using the words and quoted phrases you enter. It understands calendar years, month-year combinations, and relative phrases such as “last month.” Select a result to see its date, people, places, Apple classifications, and manual keywords when available. The app displays the first 100 results and the total match count.

Select a result to preview the photo or play a local video. The app reads the original, edited version, or an existing Photos preview in place. If a video file is unavailable locally, the app can show its still preview when Photos has one. The app does not request iCloud downloads or move, modify, or export media.

</details>

<details>
<summary><strong>Find and tag footage</strong></summary>

Use **Find Shots in This Item** on a Library Search result to open just that item in Shot Browser. For a video, choose **Index This Item** if you need time ranges. The preview identifies locally available originals, edited copies, Photos previews, and items that need to be made available in Photos.

1. Open **Shot Browser** and use **Filters** to choose an album, named person, capture dates, favorites, and photos or videos. **Index Source** samples the media within those source filters. You can stop it and keep the results already indexed.
2. Use **Find** to look for a subject, filename, or tag. Filter the resulting shots by orientation, minimum video length, or well-lit, higher-detail frames. Use **Required tags** for comma-separated tags that must all match.
3. Select a result to preview it. In **My tags**, add or remove searchable tags on that moment. Turn on **Whole video** to apply tags across all moments in a clip. In Photos, the original classifications and keywords stay as they were.

The index stores metadata, local visual tags, timestamps, and any observations generated while planning. It samples clips across their duration, skips very similar consecutive samples, and commits each completed photo or video as it goes. Reopening the app or indexing the same scope again keeps completed work. Records and tags stay in a per-library SQLite database under `~/Library/Application Support/Photo Intelligence/Moment Index`. The index saves no video frames or photos.

For a selected indexed shot, use **Suggest Tags & Roles** to describe the visible action and propose tags, categories, and editorial roles. Use **Auto-Tag Scope** to analyze matching indexed shots that still need suggestions. Suggestions use Apple Intelligence's on-device image model when available, with an installed local Ollama vision model as a fallback. Video analysis samples frames around the indexed moment.

**Index Status** shows indexed media, indexed moments, pending analysis, and availability for items checked on this Mac. **Auto-Tag Scope** counts eligible shots before starting a batch of up to 25, 100, or 250. Indexing and tagging run in the background while you search, browse, and preview. Stopping a job keeps completed results. Run the same source again to pick up the remaining work.

In the shot detail, edit the description, tags, categories, and roles, then choose **Save Review**. Search and the **Category** and **Shot role** filters use the reviewed values once you save them. Regenerating suggestions keeps your review. People names come from Apple Photos and apply to the whole library item. You can edit and save a review even when Apple Intelligence is unavailable.

Use **Review Queue** to cycle through unreviewed suggestions. Press **Command–Return** to accept or save the current review and advance, **Command–E** to edit the description, or **Command–Right Arrow** to skip. In **Filters**, give a combination a name and use **Save Filters** to use it again. The app restores the last workspace, library, searches, and shot filters when it opens.

Newly indexed shots show measured exposure, edge detail, frame motion, and an estimated warning when a centered vertical crop risks cutting off edge detail. The app samples around detected cuts in short clips. Long clips and clips with unreadable samples use sparse frame sampling. Use **Show Similar Moments** to include closely matching alternatives from the same scene. Existing index entries and reviews carry forward. Refresh a shot’s suggestions when you want another look at its frames.

</details>

<details>
<summary><strong>Search and compare shots</strong></summary>

Shot Browser turns phrases such as **videos of Ana from June 2026 without tag blurry** into filters. Click an inferred filter to remove it, or use **Filters** to set a person, category, date, or exclusion explicitly. Double quotes keep a phrase together. **Exact Text** limits results to literal or inflected word matches. Otherwise the app can use Apple's English sentence embeddings to match related local descriptions. The derived vectors are cached in memory as you search.

Open a result to see **Why this matched** or select **Find Visually Similar** to compare a photo or the selected frame of a video. The visual search uses saved fingerprints and can sample up to 120 local frames without fingerprints, preferring matching metadata and nearby dates for that sample. A similar frame can depict a different subject. The comparison measures colors and layout.

Create a shot collection in **Local Corrections → Collections**, then use a result's **Collections** menu to add or remove it. Use the collection and favorites filters or the **Reel Picks** view to browse your selections. Replacement shots are ranked by role, duration, crop risk, and similarity to neighboring shots where those details are available.

```sh
./script/build_and_run.sh find 'videos from June 2026 without tag blurry' --moments
./script/build_and_run.sh find '"coffee cup"' --exact --exclude-person "Casey" --exclude-weak
./script/build_and_run.sh find --collection "Breakfast reel" --exclude-duplicates
PYTHONDONTWRITEBYTECODE=1 .venv/bin/python tests/retrieval_benchmark.py
```

</details>

<details>
<summary><strong>People, categories and photo summaries</strong></summary>

Open **Shot Browser → Local Corrections** to fix a display name, add nicknames, or create a local person. People with identical names can have separate Photos IDs. Open **Edit People, Categories & Details** on an individual result to add or remove people and categories and enter subject, action, setting, framing, or visible text. Results distinguish whole-item People labels from shot-level corrections.

Use **Local Corrections → Categories** to create, rename, nest, or merge categories. A parent filter includes its subgroups. The **Bulk Edit** tab previews the current results before applying a person, category, or tag edit. **Undo Last Edit** restores the previous local values. Corrections and photo summaries are saved under `~/Library/Application Support/Photo Intelligence/Local Corrections`.

**Summarize Photos** shows the number of pictures still awaiting summaries in the current source. Start with up to 25 or choose **Process All Remaining** to cover that source. The job saves each completed picture and skips saved summaries when resumed. It reads locally available media, and reports offline or unreadable files separately. New summaries appear in both search views and in the CLI.

```sh
./script/build_and_run.sh filters
./script/build_and_run.sh find --person "Taylor" --type photo --limit 10
./script/build_and_run.sh find --person "apple:ID-from-filters" --moments
./script/build_and_run.sh find --category "Food & Drink" --facet "setting=Kitchen"
./script/build_and_run.sh find "decorative orange bands" --type photo
```

The `filters` response includes stable person and category IDs. `find` accepts an edited name, nickname, or person ID. It returns people provenance, effective categories, structured details, and any photo summary. The CLI reads both stores in read-only mode.

</details>

<details>
<summary><strong>Plan a social post</strong></summary>

1. Open **Create Posts** in the toolbar. Enter a topic, reuse your last search, or leave the field empty to start with recent media.
2. Choose **Any format**, **Short video**, or **Photo carousel**. For a reel, choose a template or let **Best fit** pick one. Click **Generate Ideas**.
3. Select an idea to see the shot order and the reasons for each pick. Click a video to preview the selected moment. Reels can use local video and stills. Carousels use photos.
4. Edit or copy the draft hook and caption. Edits stay in the open window until you generate new ideas, reload the library, or quit.

**Shot Filters** uses the same filters as **Shot Browser**. In a suggested shot list, use **Lock shot** to protect an individual pick and keep the idea when you generate more. **Replace shot** opens the index for that slot so you can preview and select an alternative. A replacement keeps the slot’s role and uses its planned duration if the new media is long enough. Review the draft hook and caption afterward.

To start with your own selections, use **Pick for Reel** on up to five moments in Shot Browser. **Make Reel from Picks** opens a draft in Create Posts, in the order you picked them. You can lock and swap individual moments, then use **Assemble Reel** to preview and export.

Library metadata narrows the search. The planner inspects photos and samples frames across candidate videos, compares visual details, removes near-duplicates, and writes from what it observes. Brief moments can fall between samples. Video analysis uses the picture track and preserves available clip audio for the edit.

On macOS 27, the app first tries the on-device Apple Intelligence model. If it cannot complete the work, the app can use an installed Ollama vision model such as `qwen2.5vl:7b` through a private loopback-only instance with cloud features disabled. FFmpeg and FFprobe are used to read local video frames. Model inference and media stay on the Mac.

</details>

<details>
<summary><strong>Reel templates</strong></summary>

The template picker includes **Camera-roll recap**, **Before & after reveal**, **Quick-cut favorites**, and **Mini how-to**, plus **Hook, build, payoff**. Templates set the structure, shot criteria, and pacing. The app writes the hook and caption from the selected visuals and can skip a template if the footage does not support it.

Use **Templates → Check Slot Fit** before generating to see which slots have eligible footage, which need visual review, and how many distinct sources are missing in the local sample. A slot can specify a role, target duration, motion, framing, available media, and a required action or result. The planner picks shots before writing the copy. It favors visibly related material and shows review flags for claims and weak endings. A variation is offered when the footage supports a different opener.

On a generated reel, edit **Setup**, **Action**, and **Payoff**, then choose **Refresh Unlocked Shots**. The draft keeps locked positions, trims, and any hook or caption you edited. **Rate Template Fit** saves feedback locally. The template library shows ratings, exports, and the average number of distinct shots.

Open **Templates → Open Template Library** to duplicate a built-in or import a JSON file. Here is a minimal import:

```json
{"title":"One clear action","source":"My template","effectiveDate":"2026-12-12","slots":[{"id":"opening","role":"opener","seconds":2.0,"motion":"preferred","framing":"vertical-friendly","media":["video"]}]}
```

The catalog is a December 11, 2026 snapshot. The recap, transformation, and favorites styles draw on the [December Instagram Reels roundup](https://later.com/blog/instagram-reels-trends/). The opening/body/close pattern draws on [TikTok Creative Codes](https://ads.tiktok.com/business/en/creative-codes).

</details>

<details>
<summary><strong>Edit, caption, mix and export a reel</strong></summary>

Select an idea and click **Edit Timeline** to preview individual shots. Drag shots to reorder them, duplicate a shot to reuse it, and set each video's in and out points. Pick a frame shape, adjust still holds and crop, and use the safe-area guides to check your framing. Set a target runtime to compare it with the timeline's current length.

Use **Save Project** to reopen the reel later and **History** to restore an earlier revision. Saved projects contain Photos identifiers and editing settings in `~/Library/Application Support/Photo Intelligence/Reel Projects`. Pin a hook or caption to keep it during a story refresh. When swapping a shot, compare the current and candidate footage side by side. If a saved source is missing, you can reconnect the shot with a Photos identifier.

Select a video shot and open **Audio & Captions** for its approximate level, peak, and clipping status. Choose **Transcribe on This Mac** to find spoken quotes. Preview a quote and use it as the shot's trim or as the starting point for a caption. Apple Speech transcription needs supported hardware, macOS 27 or later, and an installed model for the system language. Transcripts are saved in `~/Library/Application Support/Photo Intelligence/Speech Index`. You can edit caption text and source times independently of the transcript.

Open **Sound & Mix** to choose a local audio file by reference. Set where it starts in the reel and the audio file, audition that section, and adjust music and clip levels, fades, and how much the music drops under audible clips. The preview reports the rendered mix's average level and peak.

Use **Opening Text** to preview the hook or project name over the first shot. In **Assemble Reel**, choose vertical (1080 × 1920), square (1080 × 1080), or landscape (1920 × 1080). All three presets export MP4 at 30 fps. **Export MP4** saves the same rendered movie you previewed and suggests an unused filename. You can cancel a render and retry, or cancel a save and keep the preview open.

Reels use media already available on this Mac. Originals are opened read-only. The app removes the temporary preview when you close the reel window and protects existing files and Photos library folders from export. The caption is available separately in the idea.

</details>

## Search from Claude or Codex

An agent with shell access on this Mac can run these commands from the Photo Intelligence project. The commands use read-only access to the library and the existing app index and return JSON. They run without a server or model inference. By default, results contain asset IDs, metadata, tags, and relevant time ranges. Use `--include-paths` when a subsequent local step needs a specific matching file.

```sh
./script/build_and_run.sh filters
./script/build_and_run.sh find "dogs at the beach" --type photo --available-only --limit 10
./script/build_and_run.sh find --album "Summer Trip" --from 2026-06-01 --through 2026-08-31 --type photo
./script/build_and_run.sh find --person "Name in Photos" --category food-and-drink --tags "serving, table" --limit 12
./script/build_and_run.sh find --type video --role payoff --moments --limit 8
./script/build_and_run.sh find --asset-id "ID from an earlier result" --available-only --include-paths --limit 1
```

Use `find --help` for all filters, or put `--library "/path/to/Other.photoslibrary"` before `find` to use a different library. Categories and roles come from the matching indexed moments. Results prefer your reviewed values.

## Troubleshooting

- **The library won't open:** check the selected library path. If the database is busy, close Photos and try again.
- **macOS denies access:** open System Settings, then Privacy & Security, and check Photos and Full Disk Access for the app you're running. For the commands, that's your terminal.
- **"Set up the project Python environment":** run the two `.venv` commands from [Install it](#install-it) in the project folder.
- **"Install FFmpeg to inspect video frames":** run `brew install ffmpeg`.
- **"Install Ollama to analyze photos":** your Mac isn't offering Apple Intelligence to the app, so follow step 3 of [Install it](#install-it).
- **A video shows only a still:** the full file isn't on this Mac. Open it in Photos to download it, because the app doesn't request iCloud downloads.

## For developers

The app is SwiftUI with a Python worker. See the [roadmap](ROADMAP.md) for what's built and what's next, and the [Mac launch kit](Marketing/README.md) for the brand and marketing files.

<details>
<summary><strong>Tests and benchmarks</strong></summary>

**First-cycle flow test**

Run `./script/test_first_cycle.sh` on the Mac. It uses synthetic media, a separate index, and fixed suggestions. It exercises the Swift workspace model, the Python worker, and AVFoundation preview and MP4 export, then checks the original fixture files byte for byte.

**Storyboard benchmark**

Run `PYTHONDONTWRITEBYTECODE=1 .venv/bin/python tests/storyboard_benchmark.py` to compare the reel templates on the saved synthetic footage descriptions and see completion, distinct-shot counts, and variations.

**Shot-quality benchmark**

```sh
.venv/bin/python tests/shot_quality_benchmark.py
.venv/bin/python tests/shot_quality_benchmark.py --provider apple --provider ollama
```

The deterministic test checks a known cut, continuous movement, a brief flash, a fade, low-evidence tags, crop risk, duplicate grouping, reel trim bounds, and read-only CLI filters. The optional provider pass runs only on generated shapes and records timing, suggestions, and provider errors. It is a regression check for specific cases.

</details>

<details>
<summary><strong>Command-line proof of concept</strong></summary>

Verified with OSXPhotos 0.78.3 and Photos 12 on macOS 27.2.1. The initial probe confirmed read-only access to Apple classification labels and manual keywords. Its optional local sample, `classification-sample.json`, is ignored by Git.

The read-only prototype also returned matches for `show me photos of dogs from 2024` and `show me videos from 2024`.

The command-line probe samples five classified photos from the default library under `~/Pictures`. Each row lists Apple's automatic labels and any manual Photos keywords in separate fields. The sample favors a mix of photos with and without manual keywords.

From the project folder in a local terminal:

```sh
./script/build_and_run.sh probe
./script/build_and_run.sh search "show me photos of dogs from 2024" --limit 5
./script/build_and_run.sh search "show me videos from 2024" --limit 5
```

Pass `--library "/path/to/Library.photoslibrary"` before the subcommand to use another library.

The command-line search uses the same matching and ranking as the app. It builds the in-memory index on each invocation.

OSXPhotos opens the original databases with SQLite's read-only mode. The prototype disables its database-copy fallback and PhotoScript automation.

</details>

<details>
<summary><strong>The original brief</strong></summary>

> Build a local-first macOS application that connects to my existing Apple Photos library using the open-source OSXPhotos Python library. Leverage Apple’s existing image classifications, recognized people, locations, dates and metadata. Do not move, modify or duplicate my original media.
>
> First, build a proof of concept that tests database access, retrieves Apple’s existing classifications and enables natural language search. Then build an interface that recommends social media content using my existing photos and videos.

1. Verify read-only access and retrieve Apple's existing classifications. Demonstrate local search from the command line.
2. Build the searchable macOS interface and add local AI integration.
3. Use the search results to suggest social posts, choose relevant footage, and draft hooks and captions. Add reel assembly after those steps work.

</details>

## License

The code is available under the [MIT License](LICENSE). The Photo Intelligence name, logos, icons, and the artwork in `Marketing/` and `deliverables/` are not covered by that license.

Photo Intelligence uses [OSXPhotos](https://github.com/RhetTbull/osxphotos), which is also MIT licensed. It is an independent project and is not affiliated with Apple.
