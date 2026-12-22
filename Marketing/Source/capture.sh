#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
out=.build/press
mkdir -p "$out/home" Marketing/Source/UI
base=Sources/PhotoIntelligence
cp "$base"/Views/*.swift "$out"
sed 's/width: 1_020, height: 680/width: 1080, height: 775/' "$base"/App/*.swift > "$out/App.swift"
cat "$base"/Stores/LibrarySearch.swift Marketing/Source/Capture.swift > "$out/LibrarySearch.swift"
python3 - <<'PY'
from pathlib import Path
def change(file,old,new):
 p=Path('.build/press/'+file+'.swift')
 s=p.read_text()
 assert old in s,old
 p.write_text(s.replace(old,new))
change('LibrarySearch','import Observation','import Observation\nimport AppKit')
change('LibrarySearch','guard force || previewAssetID','if let assetID { previewAssetID = assetID; preview = Self.local(assetID); return }\n        guard force || previewAssetID')
change('LibrarySearch','func resolveReel(_ shots: [ContentIdea.Shot]) async throws -> [ReelInput] {','''func resolveReel(_ shots: [ContentIdea.Shot]) async throws -> [ReelInput] {
        if !shots.isEmpty { return shots.map { ReelInput(name:$0.asset.displayTitle,isVideo:false,sources:Self.local("v" + $0.asset.id),holdSeconds:$0.holdSeconds) } }''')
change('ContentIdeasView','idealWidth: 235)', 'idealWidth: 215, maxWidth: 215)')
change('ContentIdeasView','        ScrollView {\n            VStack(alignment: .leading, spacing: 19)', '''        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 19)''')
change('ContentIdeasView','        .sheet(isPresented: $assembling)', '''        .task {
            if idea.id == "b" {
                try? await Task.sleep(nanoseconds:250_000_000)
                proxy.scrollTo("order",anchor:.top)
            }
        }
        }
        .sheet(isPresented: $assembling)''')
change('ContentIdeasView','Text("Shot list")','Text("Shot list").id("order")')
change('ContentIdeasView','var topic = ""','var topic = "California in July 2026"')

change('ContentIdeasView','        .sheet(isPresented: $assembling)', '''        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("demoExport"))) { _ in assembling = true }
        .sheet(isPresented: $assembling)''')
change('ReelView','reel = output','''try? Data(contentsOf:output.file).write(to:LibrarySearch.work.appendingPathComponent("Pacific-reel.mp4"),options:.atomic)
            reel = output''')
change('LibrarySearchView','@State private var model = LibrarySearch()', '@State private var model = LibrarySearch(defaults:UserDefaults(suiteName:UUID().uuidString)!)')
change('LibrarySearchView','''            query = model.submittedQuery ?? ""
            model.open(model.library)''','''            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            NSApp.appearance = NSAppearance(named:.darkAqua)
            model.sample()
            query = model.submittedQuery ?? ""
            await model.shoot("Search")
            model.selection = "2"
            await model.shoot("Drive")
            model.tab = .footage
            await model.shoot("Browse")
            model.toggleReelPick(model.footage[4])
            model.momentSelection = "3"
            await model.shoot("Pick")
            model.toggleReelPick(model.footage[4])
            model.tab = .ideas
            await model.shoot("Ideas")
            model.ideaSelection = "b"
            await model.shoot("Carousel")
            model.ideaSelection = "a"
            model.shotSelection = "1"
            await model.shoot("Draft")
            for i in [0,1,4,5,8] {
                model.requestPreview(for:String(i))
                model.toggleReelPick(model.footage[i])
            }
            model.createFromPicks()
            await model.shoot("Manual")
            NotificationCenter.default.post(name:Notification.Name("demoExport"),object:nil)
            try? await Task.sleep(nanoseconds:5_000_000_000)
            await model.shoot("Export",true)
            exit(0)''')
PY
xcrun swiftc -disable-sandbox -module-name DemoCapture "$base"/Models/*.swift "$base"/Services/*.swift "$out"/*.swift -o "$out/demo" > "$out/compile.log" 2>&1 || { head -80 "$out/compile.log"; exit 1; }
CFFIXED_USER_HOME="$PWD/$out/home" "$out/demo"
