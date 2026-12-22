
extension LibrarySearch {
    static var work:URL { URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Marketing/Source") }
    static func local(_ id: String) -> PreviewSources {
        PreviewSources(video:nil, images:[work.appendingPathComponent("\(id).png").path],availability:.localFile)
    }
    func sample() {
        phase = .ready(9)
        submittedQuery = "California in July 2026"
        let titles = ["First light at the beach","Inside the curl","The drive south","Paddling out","Catching the wave","Back on shore","Highway 1","Board in the dunes","One last set"]
        let roles:[ShotRole] = [.opener,.transition,.establishing,.establishing,.action,.cutaway,.establishing,.cutaway,.payoff]
        let lines = ["A surfer carries an orange board to the water.","Sunlight catches the lip of a breaking wave.","A camper van overlooks the Pacific.","Two surfers paddle through the foam.","A surfer carves across the face of a wave.","A board touches down on wet sand.","Highway 1 follows the cliffs.","An orange board stands in the dunes.","A surfer waits for a wave at sunset."]
        results = titles.indices.map { i in
            let sea = ![2,6].contains(i)
            return PhotoAsset(id:String(i),kind:.photo,filename:"IMG_\(1402+i).HEIC", title:titles[i],description:nil,date:"2026-07-\(12+i/3)",labels:sea ? ["Ocean","Beach","Surfing"] : ["Coast","Road"],keywords:["Pacific trip"],people:[0,4,5].contains(i) ? ["Kai"] : [],places:["California","United States"],context:[])
        }
        total = results.count
        selection = "0"
        footage = titles.indices.map { i in
            let labels = ShotLabels(description:lines[i],tags:results[i].labels,roles:[roles[i]],categories:[.natureAndOutdoors])
            return FootageMoment(id:String(i),asset:results[i],tick:-1,indexed:true,orientation:"landscape",tags:[],editableTags:[],assetTags:[],visualTags:results[i].labels,description:lines[i],annotation:ShotAnnotation(suggestion:labels,effective:labels,reviewed:true,provider:nil),technical:nil,timeRange:nil)
        }
        footageTotal = footage.count
        momentSelection = "4"
        func idea(_ id:String,_ title:String,_ hook:String,_ caption:String,_ direction:String,_ indexes:[Int],_ template:String?) -> ContentIdea {
            let shots = indexes.map { i in
                ContentIdea.Shot(asset:results[i],role:roles[i].title,reason:lines[i],availability:.localFile,timeRange:nil,holdSeconds:2)
            }
            drafts[id] = DraftCopy(hook:hook,caption:caption)
            return ContentIdea(id:id,format:template == nil ? .carousel : .shortVideo,title:title,hook:hook,caption:caption,direction:direction,reelTemplate:template,shots:shots)
        }
        ideas = [
            idea("a","One more wave","We said one more wave.","We got to the beach before breakfast. By the time we put the boards away, the sun was touching the water.","Open on the orange board. Cut to the breaking wave, then hold on the last light.",[0,1,4,5,8],"Camera-roll recap"),
            idea("b","The long way home","We took the slow road.","Three days on Highway 1 with a board on the roof and sand in every pocket. The orange van made it all the way home.","Start with the van. Follow the bends in the road and end at the beach.",[2,6,7,8],nil),
            idea("c","A view from above","Look down between sets.","Two boards in the blue, waiting for the next wave.","Cut from the wide view to the spray.",[3,4,5],"Quick-cut favorites")]
        ideaSelection = "a"
        lockedShots["a"] = ["0"]
    }

    @MainActor func shoot(_ name:String, _ sheet:Bool=false) async {
        try? await Task.sleep(nanoseconds:650_000_000)
        guard let win = NSApp.windows.first(where:{$0.isVisible && $0.contentView != nil && $0.frame.width > 800}) else { print("window missing");return }
        let target = sheet ? (win.attachedSheet ?? win) : win
        let view = target.contentView!.superview!
        func position(_ parent:NSView) {
            if let split = parent as? NSSplitView, split.isVertical && split.subviews.count == 2 {
                split.setPosition(tab == .ideas ? 215 : 450, ofDividerAt:0)
            } else { parent.subviews.forEach { position($0) } }
        }
        position(view)
        try? await Task.sleep(nanoseconds:350_000_000)
        view.layoutSubtreeIfNeeded()
        let rect = view.bounds
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(2*rect.width),pixelsHigh:Int(2*rect.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        bitmap.size = rect.size
        view.cacheDisplay(in:rect,to:bitmap)
        print(name,rect)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:Self.work.appendingPathComponent("UI/\(name).png"))
    }
}
