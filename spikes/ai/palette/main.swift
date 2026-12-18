import Foundation
import CoreGraphics
import ImageIO
import Vision
import UniformTypeIdentifiers
typealias V=SIMD3<Double>
struct RNG { var s:UInt64; mutating func u()->UInt64{ s &+= 0x9E3779B97F4A7C15; var z=s; z=(z^(z>>30))&*0xBF58476D1CE4E5B9; z=(z^(z>>27))&*0x94D049BB133111EB; return z^(z>>31) }; mutating func d()->Double{ Double(u()>>11)*0x1p-53 } }
func lin(_ c:Double)->Double{ c<=0.04045 ? c/12.92:pow((c+0.055)/1.055,2.4) }
func gam(_ c:Double)->Double{ let x=min(max(c,0),1); return x<=0.0031308 ? 12.92*x:1.055*pow(x,1/2.4)-0.055 }
func ok(_ r:Double,_ g:Double,_ b:Double)->V{ let r=lin(r),g=lin(g),b=lin(b)
  let l=cbrt(0.4122214708*r+0.5363325363*g+0.0514459929*b),m=cbrt(0.2119034982*r+0.6806995451*g+0.1073969566*b),s=cbrt(0.0883024619*r+0.2817188376*g+0.6299787005*b)
  return V(0.2104542553*l+0.7936177850*m-0.0040720468*s,1.9779984951*l-2.4285922050*m+0.4505937099*s,0.0259040371*l+0.7827717662*m-0.8086757660*s) }
func hex(_ c:V)->String{ let l=pow(c.x+0.3963377774*c.y+0.2158037573*c.z,3),m=pow(c.x-0.1055613458*c.y-0.0638541728*c.z,3),s=pow(c.x-0.0894841775*c.y-1.2914855480*c.z,3)
  let r=4.0767416621*l-3.3077115913*m+0.2309699292*s,g = -1.2684380046*l+2.6097574011*m-0.3413193965*s,b = -0.0041960863*l-0.7034186147*m+1.7076147010*s
  return String(format:"#%02X%02X%02X",Int(gam(r)*255+0.5),Int(gam(g)*255+0.5),Int(gam(b)*255+0.5)) }
func dist(_ a:V,_ b:V)->Double{ let d=a-b; return (d*d).sum().squareRoot() }
struct C { var c:V; var w:Double; var ch:Double { (c.y*c.y+c.z*c.z).squareRoot() } }
func pixels(_ im:CGImage,_ side:Int=160)->[V]{ let k=min(1,Double(side)/Double(max(im.width,im.height))),w=max(1,Int(Double(im.width)*k)),h=max(1,Int(Double(im.height)*k)); var b=[UInt8](repeating:0,count:w*h*4)
  b.withUnsafeMutableBytes{ let g=CGContext(data:$0.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!; g.interpolationQuality = .medium; g.draw(im,in:CGRect(x:0,y:0,width:w,height:h)) }
  return (0..<w*h).map{ ok(Double(b[$0*4])/255,Double(b[$0*4+1])/255,Double(b[$0*4+2])/255) } }
// images: each contributes total weight 1. Histogram into 0.02 OKLab bins -> weighted k-means++ (k=12) -> merge <0.06 -> keep 5-6
func palette(_ ims:[CGImage],seed:UInt64)->[C]{ var H=[SIMD3<Int32>:(V,Double)]()
  for im in ims { let p=pixels(im),w=1/Double(p.count*ims.count); for q in p { let k=SIMD3<Int32>(Int32((q.x/0.02).rounded()),Int32((q.y/0.02).rounded()),Int32((q.z/0.02).rounded())); let o=H[k] ?? (.zero,0); H[k]=(o.0+q*w,o.1+w) } }
  let keys=H.keys.sorted{ ($0.x,$0.y,$0.z)<($1.x,$1.y,$1.z) } // sorted => deterministic
  let pts=keys.map{ C(c:H[$0]!.0/H[$0]!.1,w:H[$0]!.1) }; var r=RNG(s:seed); var cs=[pts.max{$0.w<$1.w}!.c]
  while cs.count<min(12,pts.count) { let d=pts.map{p in p.w.squareRoot()*pow(cs.map{dist($0,p.c)}.min()!,2)}; var t=r.d()*d.reduce(0,+),i=0; while i<d.count-1 { t-=d[i]; if t<=0 {break}; i+=1 }; cs.append(pts[i].c) }
  var ws=[Double](); for _ in 0..<30 { var s=[V](repeating:.zero,count:cs.count); ws=[Double](repeating:0,count:cs.count); for p in pts { var b=0,bd=9.0; for j in cs.indices { let d=dist(cs[j],p.c); if d<bd {bd=d;b=j} }; s[b]+=p.c*p.w; ws[b]+=p.w }
    var mv=0.0; for j in cs.indices where ws[j]>0 { let n=s[j]/ws[j]; mv=max(mv,dist(n,cs[j])); cs[j]=n }; if mv<1e-4 {break} }
  var o=zip(cs,ws).map{C(c:$0,w:$1)}.filter{$0.w>0}
  while true { var bi=(-1,-1),bd=0.06; for i in o.indices { for j in o.indices where j>i { let d=dist(o[i].c,o[j].c); if d<bd {bd=d;bi=(i,j)} } }; if bi.0<0 {break}; let a=o[bi.0],b=o.remove(at:bi.1); o[bi.0]=C(c:(a.c*a.w+b.c*b.w)/(a.w+b.w),w:a.w+b.w) }
  return o.filter{ $0.w>0.015 || ($0.ch>0.10 && $0.w>0.005) }.sorted{$0.w>$1.w} }
func roles(_ p:[C])->[(String,C)] { var L=p; var o=[(String,C)](); func take(_ n:String,_ f:(C)->Double){ guard let i=L.indices.max(by:{f(L[$0])<f(L[$1])}) else {return}; o.append((n,L.remove(at:i))) }
  take("walls"){ 1.2*$0.c.x - 4*$0.ch + 0.6*$0.w.squareRoot() }
  take("accent"){ c in 5*c.ch + 0.6*(o.map{dist($0.1.c,c.c)}.min() ?? 0) - 1.0*max(0,c.w-0.25) }
  take("large"){ $0.w.squareRoot() - 1.0*$0.ch - abs($0.c.x-0.6)*0.6 }
  take("floor/wood"){ c in let h=atan2(c.c.z,c.c.y) * 180 / .pi; return (h>30&&h<100 ? 0.5:0) - abs(c.c.x-0.55) + 0.3*c.w.squareRoot() }
  take("accent2"){ 4*$0.ch+0.2*$0.w.squareRoot() }; return o }
func load(_ p:String)->CGImage?{ CGImageSourceCreateWithURL(URL(fileURLWithPath:p) as CFURL,nil).flatMap{CGImageSourceCreateImageAtIndex($0,0,nil)} }
// synthetic board with known areas + shading noise
let truth:[(UInt32,Double)] = [(0xF2EDE4,0.45),(0x8A9A86,0.25),(0xB07A4A,0.18),(0x2F3437,0.08),(0xD1495B,0.04)]
func synth()->CGImage{ let w=600,h=600; var b=[UInt8](repeating:255,count:w*h*4); var r=RNG(s:7); var y0=0
  for (c,f) in truth { let y1=min(h,y0+Int(f*Double(h)+0.5)); for y in y0..<y1 { for x in 0..<w { let sh=1-0.10*Double(x)/600+(r.d()-0.5)*0.06; for k in 0..<3 { let v=Double((c>>(16-8*UInt32(k)))&255); b[(y*w+x)*4+k]=UInt8(min(255,max(0,v*sh))) } } }; y0=y1 }
  return b.withUnsafeMutableBytes{ CGContext(data:$0.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()! } }
let clk=ContinuousClock(); let sy=synth(); var p=[C](); let t=clk.measure{ p=palette([sy],seed:1) }
print("synthetic",t); for (c,f) in truth { let v=ok(Double(c>>16&255)/255*0.95,Double(c>>8&255)/255*0.95,Double(c&255)/255*0.95); let m=p.min{dist($0.c,v)<dist($1.c,v)}!; print(String(format:"  truth %06X %.2f -> %@ %.2f dE_ok %.3f",c,f,hex(m.c),m.w,dist(m.c,v))) }
print("  roles",roles(p).map{"\($0.0)=\(hex($0.1.c))"})
print("  deterministic:",palette([sy],seed:1).map{hex($0.c)}==p.map{hex($0.c)},"seed2 same set:",Set(palette([sy],seed:2).map{hex($0.c)})==Set(p.map{hex($0.c)}))
var ims=[CGImage](); var fps=[(Int,VNFeaturePrintObservation)]()
for i in 0..<8 { guard let im=load(CommandLine.arguments[1]+"/room\(i).img") else {continue}; ims.append(im); var q=[C](); let t=clk.measure{ q=palette([im],seed:1) }
  print("room\(i)",t,q.map{String(format:"%@ %.2f",hex($0.c),$0.w)}.joined(separator:" ")); print("   roles",roles(q).map{"\($0.0)=\(hex($0.1.c))"}.joined(separator:" "))
  let c=VNClassifyImageRequest(),f=VNGenerateImageFeaturePrintRequest(); let tv=clk.measure{ try? VNImageRequestHandler(cgImage:im).perform([c,f]) }
  print("   vision",tv,(c.results ?? []).filter{$0.confidence>0.2}.prefix(14).map{"\($0.identifier):\(String(format:"%.2f",$0.confidence))"}.joined(separator:" ")); if let o=f.results?.first {fps.append((i,o))} }
// accent pass: chroma > 0.08 pixels only, weight = chroma, hue histogram (24 x 15 deg) with image-count vote
func accents(_ ims:[CGImage])->[(String,Double)] { var sum=[V](repeating:.zero,count:24),w=[Double](repeating:0,count:24),n=[Int](repeating:0,count:24)
  for im in ims { let p=pixels(im); var lw=[Double](repeating:0,count:24); for q in p { let ch=(q.y*q.y+q.z*q.z).squareRoot(); if ch>0.08&&q.x>0.3&&q.x<0.92 { let hu:Double=atan2(q.z,q.y)/(2*Double.pi)+1; let b:Int=Int(hu.truncatingRemainder(dividingBy:1)*24)%24; let k=ch/Double(p.count); lw[b]+=k; sum[b]+=q*k; w[b]+=k } }; for b in 0..<24 where lw[b]>0.0005 {n[b]+=1} }
  var out=[(String,Double)](); for b in 0..<24 where w[b]>0 { let sc:Double=w[b]*Double(n[b])/Double(ims.count); out.append((hex(sum[b]/w[b]),sc)) }; return out.sorted{$0.1>$1.1} }
print("ACCENTS board",accents(ims).prefix(4).map{"\($0.0) \(String(format:"%.4f",$0.1))"}); for (i,im) in ims.enumerated() { print("ACCENTS room\(i)",accents([im]).prefix(3).map{"\($0.0) \(String(format:"%.4f",$0.1))"}) }
let tb=clk.measure{ p=palette(ims,seed:1) }; print("board of \(ims.count)",tb,roles(p).map{"\($0.0)=\(hex($0.1.c))"})
for a in fps { print("fp",a.0,fps.map{b in var d:Float=0; try! a.1.computeDistance(&d,to:b.1); return String(format:"%.2f",d)}.joined(separator:" ")) }
let ids=try! VNClassifyImageRequest().supportedIdentifiers(); print("taxonomy",ids.count); let want=["sofa","couch","chair","armchair","table","desk","lamp","bed","shelf","bookshelf","rug","carpet","cabinet","curtain","mirror","plant","furniture","interior","room","wood","nightstand","dresser","modern","scandinavian","rustic","industrial","vintage","minimal","bohemian"]
for x in want { let m=ids.filter{$0.contains(x)}; print("  \(x): \(m.prefix(6))") }
