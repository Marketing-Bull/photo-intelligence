#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
python="$root/.venv/bin/python"
mkdir -p .build/cache
scratch="$(mktemp -d "$root/.build/first-cycle.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
export CLANG_MODULE_CACHE_PATH="$root/.build/cache"
library="$scratch/Synthetic.photoslibrary"
mkdir -p "$library/originals" "$library/resources" "$scratch/index" "$scratch/preferences"

if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

"$python" - "$library" <<'PY'
from pathlib import Path
from subprocess import DEVNULL, run
import sys

from visual_media import executable

library = Path(sys.argv[1])
ffmpeg = executable("ffmpeg")
assert ffmpeg and executable("ffprobe"), "Install FFmpeg to run the local flow test."
for filename, colors in (("first.mp4", ("red", "blue")), ("second.mp4", ("green", "purple"))):
    run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", f"color={colors[0]}:s=320x240:d=3",
         "-f", "lavfi", "-i", f"color={colors[1]}:s=320x240:d=3", "-f", "lavfi", "-i",
         "sine=frequency=440:duration=6", "-filter_complex",
         "[0:v][1:v]concat=n=2:v=1:a=0,drawbox=30:30:80:80:white:t=fill[v]",
         "-map", "[v]", "-map", "2:a", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
         str(library / "originals" / filename)], check=True)
for folder, filename in (("originals", "still.jpg"), ("resources", "preview.jpg")):
    run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "color=orange:s=320x240",
         "-vf", "drawbox=20:20:80:80:white:t=fill", "-frames:v", "1",
         str(library / folder / filename)], check=True)

for name, sound in (("silent", "anullsrc=r=44100:cl=mono"), ("quiet", "aevalsrc=0.003*sin(2*PI*440*t)"),
                    ("clipped", "aevalsrc=1.2*sin(2*PI*440*t)")):
    run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", sound, "-t", "1", "-c:a", "pcm_s16le",
         str(library.parent / f"{name}.wav")], check=True)

spoken = library.parent / "speech.aiff"
voice = run(["/usr/bin/say", "-v", "Samantha", "-r", "150", "-o", str(spoken),
             "A bright red apple sits on the wooden table."], capture_output=True)
if voice.returncode == 0:
    run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "color=lime:s=320x240:d=6", "-i", str(spoken),
         "-af", "adelay=800:all=1,apad", "-t", "6", "-c:v", "libx264", "-c:a", "aac",
         str(library.parent / "speech.mp4")], check=True)

matrix = library.parent / "export-fixtures"
matrix.mkdir()
run(["/usr/bin/sips", "-s", "format", "heic", str(library / "originals" / "still.jpg"),
     "--out", str(matrix / "photo.heic")], check=True, stdout=DEVNULL)
run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "color=blue:s=320x180:d=2.2", "-an",
     "-c:v", "libx264", "-pix_fmt", "yuv420p", str(matrix / "unrotated.mp4")], check=True)
run([ffmpeg, "-v", "error", "-display_rotation", "90", "-i", str(matrix / "unrotated.mp4"),
     "-c", "copy", str(matrix / "rotated.mp4")], check=True)
run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "color=magenta:s=320x240:r=30:d=2.2",
     "-vf", "select='not(mod(n,5))+not(mod(n,3))'", "-fps_mode", "vfr", "-c:v", "libx264", "-pix_fmt", "yuv420p",
     str(matrix / "variable.mp4")], check=True)
run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "aevalsrc=0.5*sin(2*PI*880*t)", "-t", "6",
     "-c:a", "pcm_s16le", str(matrix / "soundtrack.wav")], check=True)
PY

/usr/bin/shasum -a 256 "$library"/originals/* "$library"/resources/* "$scratch"/export-fixtures/* > "$scratch/before.sha256"
compiler_options=(-module-name PhotoIntelligenceFlow)
if [[ "${CODEX_SANDBOX:-}" == "seatbelt" ]]; then
    compiler_options+=(-disable-sandbox)
fi
if ! xcrun swiftc "${compiler_options[@]}" Sources/PhotoIntelligence/Models/*.swift \
    Sources/PhotoIntelligence/Services/*.swift Sources/PhotoIntelligence/Stores/LibrarySearch.swift \
    tests/FirstCycleFlow.swift tests/ReelExportFlow.swift -o "$scratch/flow" > "$scratch/swift.log" 2>&1; then
    sed -n '1,60p' "$scratch/swift.log" >&2
    exit 1
fi
CFFIXED_USER_HOME="$scratch/preferences" "$scratch/flow" "$python" "$root/tests/fixture_worker.py" "$scratch" "$@"
/usr/bin/shasum -a 256 -c "$scratch/before.sha256"
