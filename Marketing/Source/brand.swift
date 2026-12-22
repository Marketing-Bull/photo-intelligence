import AppKit
import CoreText
// Outline the two weights so the mark travels without a font dependency.
func num(_ x:CGFloat)->String { String(format:"%.2f",Double(x)) }
func word(_ text:String,_ weight:String,_ x:CGFloat)->(String,CGFloat) {
    let font = CTFontCreateWithName(weight as CFString,96,nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.font:font,.kern:-3.9]))
    var d=""
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let length = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating:0,count:length)
        var points = [CGPoint](repeating:.zero,count:length)
        CTRunGetGlyphs(run,CFRange(location:0,length:0),&glyphs)
        CTRunGetPositions(run,CFRange(location:0,length:0),&points)
        for i in 0..<length {
            guard let path = CTFontCreatePathForGlyph(font,glyphs[i],nil) else { continue }
            path.applyWithBlock { ptr in
                let e = ptr.pointee
                func pt(_ j:Int)->String { num(x+points[i].x+e.points[j].x)+" "+num(96-e.points[j].y)+" " }
                switch e.type {
                case .moveToPoint:d+="M"+pt(0)
                case .addLineToPoint:d+="L"+pt(0)
                case .addQuadCurveToPoint:d+="Q"+pt(0)+pt(1)
                case .addCurveToPoint:d+="C"+pt(0)+pt(1)+pt(2)
                default:d+="Z"
                }
            }
        }
    }
    return (d, x+CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil)))
}
let (a,x)=word("Photo","HelveticaNeue-Bold",1)
let (b,end)=word("Intelligence","HelveticaNeue-Medium",x+20)
for (name,color) in [("Ink","#071523"),("White","#ffffff")] {
    let blades=(0..<6).map { "<path transform=\"rotate(\($0*60) 64 64)\" d=\"M16.55 35.8 A55.2 55.2 0 0 1 61.9 8.84 L77.46 35.8Z\"/>" }.joined()
    let star="<path d=\"M64 43 C66 58 70 62 85 64 C70 66 66 70 64 85 C62 70 58 66 43 64 C58 62 62 58 64 43Z\"/>"
    let type="<path d=\"\(a+b)\"/>"
    for (style,w,paths) in [("Symbol",128,blades+star),("Wordmark",Int(end)+6,type),("Signature",Int(end)+150,blades+star+"<g transform=\"translate(144 0)\">"+type+"</g>")] {
        let svg="<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(w) 128\" width=\"\(w)\" height=\"128\" fill=\"\(color)\"><title>Photo Intelligence</title>\(paths)</svg>"
        try svg.write(toFile:"Brand/\(style)-\(name).svg",atomically:true,encoding:.utf8)
    }
}
