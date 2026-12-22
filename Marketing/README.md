# Photo Intelligence · Mac launch kit

Open Gallery.html to compare the graphics. Click an image for its full-resolution file. All assets are local.

## Mac App Store

Use Store/01 through Store/05 in sequence. They are opaque RGB PNGs at 2880 × 1800. Use Copy/App-Store-en-US.md for the listing or the separate plain-text fields in Copy/Fields. Suggested category is Photography with Video as the secondary Mac category.

The screenshots show the native SwiftUI views in a separate demonstration build with staged results, a sample draft and generated photography. The system toolbar was cropped out. The hardware video surface was filled with the corresponding frame from the app’s own export. The media, names and descriptions are illustrative. No private Photos library was used.

The 10-second movie under Example is the output of a five-still template edit with an opening title. It is silent because the source images have no audio. It demonstrates the export and is not an App Store preview.

Before submission, confirm the developer’s copyright, support and privacy URLs, availability, pricing, age rating and data disclosures. The current local app uses the project Python environment and external media tools. Confirm packaging, sandbox access and distribution signing on the release build. No listing or ads have been published.

Apple references
- [Mac screenshot sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- [Version metadata](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)
- [Review guidelines for screenshots and previews](https://developer.apple.com/app-store/review/guidelines/#accurate-metadata)

## Brand

Use Signature-White on dark images and Signature-Ink on pale backgrounds. Leave clear space of at least half the symbol width around the signature. Use Symbol on its own for small spaces. Each logo is supplied as outlined SVG and transparent PNG. Identity.png shows the colors and type pairing. Helvetica Neue Bold carries the main line, Georgia Italic emphasizes the last phrase, and Helvetica Neue Regular sets supporting text.

Original.png is the supplied application mark. Pearl.png is a generated light treatment of that mark. The original remains the app default. Both have 1024 px PNGs, ten-size Mac iconsets and compiled ICNS files. The white and ink aperture symbols are simplified companion marks for print and digital ads.

## Campaign

Search focuses on finding media, Reel on making a short video, Local on keeping files on the Mac and Product on the export screen. Use Copy/Advertising.md for headlines, captions, a launch post and alt text. Use platform buttons for the destination link.

| Size | Placement |
| --- | --- |
| 1080 × 1080 | Square feed |
| 1080 × 1350 | Portrait feed |
| 1080 × 1920 | Story or vertical cover |
| 1200 × 628 | Landscape link or display |
| 1920 × 1080 | Widescreen display |

## Production

The editable production files live in the workspace under Marketing/Source. The launch archive contains the final deliverables. The source contact sheet and light icon were made with OpenAI ImageGen. The original icon comes from Assets/AppIcon.png. The typeset artwork uses installed Mac fonts.

- Edit the text, colors and layout in Source/layout.cjs, then run bash Marketing/Source/run.sh from the project root. It uses local Playwright and Sharp with a Chromium executable. Override CHROME and NODE_PATH for other installations.
- Source/brand.swift generates the outlined signatures from Core Text. Run it from Marketing on a Mac.
- Source/capture.sh builds an isolated demo from the app sources, with fixture data and an automatic capture sequence. Source/prepare.sh prepares the native view crops and video poster with ImageMagick and FFmpeg. Existing captures are included in the workspace.
- Source/proof.sh renders the sample through the app’s ReelAssembler. Pass a new project-relative output stem without the extension. The script also produces a frame check.
- Run python3 Marketing/Source/package.py after editing to validate the exports, regenerate the gallery and write a ZIP and SHA-256 manifest.
