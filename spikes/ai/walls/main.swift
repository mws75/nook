import Foundation
import CoreGraphics
import CoreText
import CoreImage
import ImageIO
import Vision
import UniformTypeIdentifiers

// ---------- ground truth + synthetic drawing ----------
let S = 1.5, M = 150.0               // px per cm, margin px
struct W { var v: Bool; var c, a, b, t: Double } // vertical?, centre, start, end, thickness (cm)
struct O { var v: Bool; var c, a, b: Double; var kind: String }
let gtW = [W(v:false,c:0,a:0,b:900,t:20),W(v:false,c:700,a:0,b:900,t:20),W(v:true,c:0,a:0,b:700,t:20),W(v:true,c:900,a:0,b:700,t:20),
           W(v:true,c:500,a:0,b:700,t:10),W(v:false,c:450,a:0,b:500,t:10),W(v:false,c:400,a:500,b:900,t:10)]
let gtO = [O(v:true,c:500,a:300,b:380,kind:"door"),O(v:true,c:500,a:550,b:630,kind:"door"),O(v:false,c:450,a:200,b:290,kind:"door"),O(v:true,c:0,a:100,b:190,kind:"door"),
           O(v:false,c:0,a:150,b:330,kind:"window"),O(v:false,c:0,a:620,b:780,kind:"window"),O(v:false,c:700,a:150,b:300,kind:"window"),O(v:true,c:900,a:500,b:580,kind:"window")]
let gtRooms = [("LIVING",485.0,435.0),("KITCHEN",485.0,235.0),("BEDROOM",385.0,385.0),("BATH",385.0,285.0)]
func draw(hollow: Bool) -> CGImage {
  let w = Int(900*S+2*M), h = Int(700*S+2*M)
  let g = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!
  g.setFillColor(gray:1,alpha:1); g.fill(CGRect(x:0,y:0,width:w,height:h))
  g.translateBy(x:0,y:Double(h)); g.scaleBy(x:1,y:-1)          // top-left origin
  func P(_ x:Double,_ y:Double)->CGPoint{CGPoint(x:M+x*S,y:M+y*S)}
  func R(_ v:Bool,_ c:Double,_ a:Double,_ b:Double,_ t:Double)->CGRect{
    v ? CGRect(x:M+(c-t/2)*S,y:M+a*S,width:t*S,height:(b-a)*S) : CGRect(x:M+a*S,y:M+(c-t/2)*S,width:(b-a)*S,height:t*S)}
  if hollow { g.setStrokeColor(gray:0,alpha:1); g.setLineWidth(5); for x in gtW { g.stroke(R(x.v,x.c,x.a-x.t/2,x.b+x.t/2,x.t)) }
    g.setFillColor(gray:1,alpha:1); for x in gtW { g.fill(R(x.v,x.c,x.a-x.t/2,x.b+x.t/2,x.t).insetBy(dx:1,dy:1)) } }
  else { g.setFillColor(gray:0.1,alpha:1); for x in gtW { g.fill(R(x.v,x.c,x.a-x.t/2,x.b+x.t/2,x.t)) } }
  g.setStrokeColor(gray:0,alpha:1); g.setLineWidth(2)
  for o in gtO { let t = (o.c==0||o.c==900||(!o.v && o.c==700)) ? 20.0:10.0
    g.setFillColor(gray:1,alpha:1); g.fill(R(o.v,o.c,o.a,o.b,hollow ? t+5 : t+2))
    if hollow { for e in [o.a,o.b] { let r = R(o.v,o.c,e-0.7,e+0.7,t); g.setFillColor(gray:0,alpha:1); g.fill(r) } }
    if o.kind=="window" { for d in [-t/2,0,t/2] { let a=o.v ? P(o.c+d,o.a):P(o.a,o.c+d), b=o.v ? P(o.c+d,o.b):P(o.b,o.c+d); g.move(to:a); g.addLine(to:b); g.strokePath() } }
    else { let r=(o.b-o.a)*S, hp=o.v ? P(o.c,o.a):P(o.a,o.c)      // leaf + quarter arc
      if o.v { g.move(to:hp); g.addLine(to:CGPoint(x:hp.x+r,y:hp.y)); g.strokePath(); g.addArc(center:hp,radius:r,startAngle:0,endAngle:.pi/2,clockwise:false); g.strokePath() }
      else { g.move(to:hp); g.addLine(to:CGPoint(x:hp.x,y:hp.y+r)); g.strokePath(); g.addArc(center:hp,radius:r,startAngle:0,endAngle:.pi/2,clockwise:false); g.strokePath() } } }
  // distractors: furniture outlines, tile hatch, one solid black block
  for r in [CGRect(x:150,y:60,width:200,height:90),CGRect(x:200,y:200,width:100,height:60),CGRect(x:640,y:60,width:160,height:200),CGRect(x:30,y:630,width:300,height:60)] { g.stroke(CGRect(origin:P(r.minX,r.minY),size:CGSize(width:r.width*S,height:r.height*S))) }
  for i in 0..<9 { g.move(to:P(780,420+Double(i)*30)); g.addLine(to:P(885,420+Double(i)*30)); g.strokePath() }
  g.setFillColor(gray:0,alpha:1); g.fill(CGRect(origin:P(420,470),size:CGSize(width:60,height:60)))
  func T(_ s:String,_ x:Double,_ y:Double,_ sz:Double){ let f=CTFontCreateWithName("Helvetica" as CFString,sz,nil)
    let l=CTLineCreateWithAttributedString(NSAttributedString(string:s,attributes:[.init(kCTFontAttributeName as String):f])); g.saveGState(); g.textMatrix = .identity
    let p=P(x,y); g.translateBy(x:p.x,y:p.y); g.scaleBy(x:1,y:-1); g.textPosition = .zero; CTLineDraw(l,g); g.restoreGState() }
  let labels = ["LIVING":(60.0,330.0),"KITCHEN":(60,560),"BEDROOM":(600,320),"BATH":(590,520)]
  for (n,a,b) in gtRooms { let p=labels[n]!; T(n,p.0,p.1,26); T(String(format:"%.2f x %.2f m",a/100,b/100),p.0,p.1+24,24) }
  T("9.00 m",400,-50,26); g.move(to:P(0,-40)); g.addLine(to:P(900,-40)); g.strokePath()
  return g.makeImage()!
}
let ci = CIContext()
func degrade(_ im: CGImage, mild: Bool) -> CGImage { let ci = mild ? CIContext(options:[.workingColorSpace:NSNull()]) : ci  // phone-photo-like: 1.5 deg skew, blur, uneven light, noise, JPEG q0.3
  let e = CGRect(x:0,y:0,width:im.width,height:im.height)
  var x = CIImage(cgImage:im).transformed(by:CGAffineTransform(translationX:e.midX,y:e.midY).rotated(by:1.5 * .pi/180).translatedBy(x:-e.midX,y:-e.midY)).composited(over:CIImage(color:.white)).cropped(to:e)
  x = x.applyingGaussianBlur(sigma:1.6).cropped(to:e)
  let grad = CIFilter(name:"CILinearGradient",parameters:["inputPoint0":CIVector(x:0,y:0),"inputPoint1":CIVector(x:e.width,y:e.height),"inputColor0":CIColor(red:0.45,green:0.45,blue:0.45),"inputColor1":CIColor.white])!.outputImage!.cropped(to:e)
  x = x.applyingFilter("CIMultiplyCompositing",parameters:["inputBackgroundImage":grad])
  let n = CIFilter(name:"CIRandomGenerator")!.outputImage!.applyingFilter("CIColorMatrix",parameters:["inputRVector":CIVector(x:0.1,y:0,z:0,w:0),"inputGVector":CIVector(x:0.1,y:0,z:0,w:0),"inputBVector":CIVector(x:0.1,y:0,z:0,w:0),"inputAVector":CIVector(x:0,y:0,z:0,w:0),"inputBiasVector":CIVector(x:mild ? -0.05:0,y:mild ? -0.05:0,z:mild ? -0.05:0,w:1)]).cropped(to:e)
  x = x.applyingFilter("CIAdditionCompositing",parameters:["inputBackgroundImage":n]).cropped(to:e)
  let j = ci.jpegRepresentation(of:x,colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!,options:[CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String):0.3])!
  return CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(j as CFData,nil)!,0,nil)!
}
func save(_ im:CGImage,_ n:String){ let d=CGImageDestinationCreateWithURL(URL(fileURLWithPath:n) as CFURL,UTType.png.identifier as CFString,1,nil)!; CGImageDestinationAddImage(d,im,nil); CGImageDestinationFinalize(d) }

// ---------- pipeline ----------
struct Bin { let w,h:Int; var p:[UInt8]
  subscript(x:Int,y:Int)->UInt8 { p[y*w+x] } }
func gray(_ im:CGImage, rot:Double=0)->[UInt8]{ let w=im.width,h=im.height; var b=[UInt8](repeating:255,count:w*h)
  b.withUnsafeMutableBytes{ let g=CGContext(data:$0.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!
    g.setFillColor(gray:1,alpha:1); g.fill(CGRect(x:0,y:0,width:w,height:h)); g.translateBy(x:Double(w)/2,y:Double(h)/2); g.rotate(by:rot * .pi/180); g.translateBy(x:-Double(w)/2,y:-Double(h)/2)
    g.interpolationQuality = .high; g.draw(im,in:CGRect(x:0,y:0,width:w,height:h)) }; return b }
func binarise(_ g0:[UInt8],_ w:Int,_ h:Int,smooth:Bool=false,soft:Double=0)->Bin { var g=g0
  if smooth { for _ in 0..<2 { let s=g; for y in 1..<h-1 { for x in 1..<w-1 { var t=0; for j in -1...1 { let q=(y+j)*w+x; t+=Int(s[q-1])+Int(s[q])+Int(s[q+1]) }; g[y*w+x]=UInt8(t/9) } } } }
  // background = blockwise 95th pct, dilated; normalise; Otsu
  let B=48, bw=(w+B-1)/B, bh=(h+B-1)/B; var bg=[Double](repeating:0,count:bw*bh)
  for by in 0..<bh { for bx in 0..<bw { var hist=[Int](repeating:0,count:256),n=0
    for y in by*B..<min(h,by*B+B){ for x in bx*B..<min(w,bx*B+B){ hist[Int(g[y*w+x])]+=1; n+=1 } }
    var a=0,v=255; while v>0 { a+=hist[v]; if a>n/20 {break}; v-=1 }; bg[by*bw+bx]=Double(v) } }
  var d=bg; for y in 0..<bh { for x in 0..<bw { var m=0.0; for j in max(0,y-1)...min(bh-1,y+1){ for i in max(0,x-1)...min(bw-1,x+1){ m=max(m,bg[j*bw+i]) } }; d[y*bw+x]=m } }
  var nrm=[UInt8](repeating:0,count:w*h), hist=[Double](repeating:0,count:256)
  for y in 0..<h { let fy=min(max(Double(y)/Double(B)-0.5,0),Double(bh-1)), y0=Int(fy),y1=min(bh-1,y0+1),ty=fy-Double(y0)
    for x in 0..<w { let fx=min(max(Double(x)/Double(B)-0.5,0),Double(bw-1)),x0=Int(fx),x1=min(bw-1,x0+1),tx=fx-Double(x0)
      let b=(d[y0*bw+x0]*(1-tx)+d[y0*bw+x1]*tx)*(1-ty)+(d[y1*bw+x0]*(1-tx)+d[y1*bw+x1]*tx)*ty
      let v=UInt8(min(255,Double(g[y*w+x])/max(b,1)*255)); nrm[y*w+x]=v; hist[Int(v)]+=1 } }
  let tot=Double(w*h), sum=hist.enumerated().reduce(0){$0+Double($1.offset)*$1.element}; var wb=0.0,sb=0.0,best=0.0,thr=128
  for t in 0..<256 { wb+=hist[t]; if wb==0||wb==tot {continue}; sb+=Double(t)*hist[t]; let mb=sb/wb,mf=(sum-sb)/(tot-wb),v=wb*(tot-wb)*(mb-mf)*(mb-mf); if v>best {best=v;thr=t} }
  let paper=(sum-hist[0...thr].enumerated().reduce(0){$0+Double($1.offset)*$1.element})/max(1,tot-hist[0...thr].reduce(0,+)); let th2=Double(thr)+(paper-Double(thr))*soft
  return Bin(w:w,h:h,p:nrm.map{ Double($0)<=th2 ? 1:0 }) }
func skew(_ im:CGImage)->Double { // maximise projection-profile energy on a 1/3 image
  let s=3, sm=CGContext(data:nil,width:im.width/s,height:im.height/s,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!
  sm.draw(im,in:CGRect(x:0,y:0,width:im.width/s,height:im.height/s)); let t=sm.makeImage()!; let w=t.width,h=t.height
  func sc(_ a:Double)->Double{ let b=binarise(gray(t,rot:a),w,h); var r=[Double](repeating:0,count:h),c=[Double](repeating:0,count:w)
    for y in 0..<h { for x in 0..<w where b[x,y]==1 { r[y]+=1;c[x]+=1 } }
    var e=0.0; for i in 1..<h {e+=(r[i]-r[i-1])*(r[i]-r[i-1])}; for i in 1..<w {e+=(c[i]-c[i-1])*(c[i]-c[i-1])}; return e }
  let c=stride(from:-4.0,through:4,by:0.5).max{sc($0)<sc($1)}!; return stride(from:c-0.4,through:c+0.4,by:0.1).max{sc($0)<sc($1)}! }
// 1-D opening along an axis: keep only runs >= k
func runs(_ b:Bin,_ k:Int,vertical:Bool)->Bin { var o=Bin(w:b.w,h:b.h,p:[UInt8](repeating:0,count:b.p.count)); let n=vertical ? b.h:b.w, m=vertical ? b.w:b.h, st=vertical ? b.w:1
  for l in 0..<m { let base=vertical ? l : l*b.w; var i=0; while i<n { if b.p[base+i*st]==0 {i+=1;continue}; var j=i; while j<n && b.p[base+j*st]==1 {j+=1}
    if j-i>=k { for q in i..<j {o.p[base+q*st]=1} }; i=j } }; return o }
struct Seg { var v:Bool; var c,a,b,t:Double }
func comps(_ b:Bin,v:Bool,minLen:Int)->[Seg] { var seen=[Bool](repeating:false,count:b.p.count),out=[Seg](),st=[Int]()
  for s in 0..<b.p.count where b.p[s]==1 && !seen[s] { st=[s];seen[s]=true; var x0=Int.max,x1=0,y0=Int.max,y1=0,n=0,sc=0
    while let q=st.popLast(){ let x=q%b.w,y=q/b.w; n+=1; sc += v ? x:y; x0=min(x0,x);x1=max(x1,x);y0=min(y0,y);y1=max(y1,y)
      for (dx,dy) in [(1,0),(-1,0),(0,1),(0,-1)] { let i=x+dx,j=y+dy; if i>=0&&j>=0&&i<b.w&&j<b.h { let r=j*b.w+i; if b.p[r]==1 && !seen[r]{seen[r]=true;st.append(r)} } } }
    let len=v ? y1-y0+1:x1-x0+1, th=Double(n)/Double(len); if len>=minLen && Double(len)>2*th { out.append(Seg(v:v,c:Double(sc)/Double(n)+0.5,a:Double(v ? y0:x0),b:Double((v ? y1:x1)+1),t:th)) } }
  return out }
struct Result { var segs:[Seg]; var ops:[(O,Double)]; var rooms:[(area:Double,x0:Int,y0:Int,x1:Int,y1:Int,id:Int)]; var lab:[Int32]; var bin:Bin; var rot:Double; var img:CGImage }
func extract(_ im0:CGImage, hollow:Bool)->Result {
  let rot=skew(im0); let ex=CGRect(x:0,y:0,width:im0.width,height:im0.height); let nc=CIContext(options:[.workingColorSpace:NSNull()])
  let rim = rot==0 ? im0 : nc.createCGImage(CIImage(cgImage:im0).clampedToExtent().transformed(by:CGAffineTransform(translationX:ex.midX,y:ex.midY).rotated(by:rot * .pi/180).translatedBy(x:-ex.midX,y:-ex.midY)),from:ex)!
  let g=gray(rim), w=im0.width,h=im0.height; var gg=g
  let img=gg.withUnsafeMutableBytes{ CGContext(data:$0.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!.makeImage()! }
  let noise=stride(from:w*5+5,to:w*h-w*5,by:97).map{abs(Int(g[$0])-Int(g[$0+1]))}.sorted(); let smooth=noise[noise.count/2]>=1; let bin=binarise(g,w,h,smooth:smooth); var ink=bin; let softBin=binarise(g,w,h,smooth:smooth,soft:smooth ? 0.45:0)
  if hollow { // closed white regions that are long and thin = wall cavities
    var seen=[Bool](repeating:false,count:w*h)
    for s0 in 0..<w*h where bin.p[s0]==0 && !seen[s0] { var reg=[s0],i=0,per=0; seen[s0]=true; var edge=false
      while i<reg.count { let q=reg[i],x=q%w,y=q/w; i+=1; if x==0||y==0||x==w-1||y==h-1 {edge=true;continue}
        for r in [q-1,q+1,q-w,q+w] { if bin.p[r]==1 {per+=1} else if !seen[r] {seen[r]=true;reg.append(r)} } }
      let th=2*Double(reg.count)/Double(max(per,1)); if !edge && reg.count>600 && th>5 && th<Double(min(w,h))*0.03 && Double(per)/2>6*th { for q in reg {ink.p[q]=1} } } }
  // wall mask: opening by k x k removes strokes thinner than k
  var rl=[Int:Int](); for y in stride(from:0,to:h,by:3){ var x=0; while x<w { if bin[x,y]==0 {x+=1;continue}; var j=x; while j<w&&bin[j,y]==1{j+=1}; if j-x<=12 {rl[j-x,default:0]+=1}; x=j } }
  let thin=rl.max{$0.value<$1.value}?.key ?? 2; let k=max(7,thin*2+2)
  func open(_ b:Bin)->Bin { // true k x k opening through erosion/dilation with integral image
    func sumT(_ p:[UInt8])->[Int32]{ var s=[Int32](repeating:0,count:(w+1)*(h+1)); for y in 0..<h { var r:Int32=0; for x in 0..<w { r+=Int32(p[y*w+x]); s[(y+1)*(w+1)+x+1]=s[y*(w+1)+x+1]+r } }; return s }
    func box(_ s:[Int32],_ x0:Int,_ y0:Int,_ x1:Int,_ y1:Int)->Int32 { s[y1*(w+1)+x1]-s[y0*(w+1)+x1]-s[y1*(w+1)+x0]+s[y0*(w+1)+x0] }
    let s=sumT(b.p); var e=[UInt8](repeating:0,count:w*h); for y in 0...(h-k) { for x in 0...(w-k) { if box(s,x,y,x+k,y+k)==Int32(k*k) {e[y*w+x]=1} } }
    let t=sumT(e); var o=b; for y in 0..<h { for x in 0..<w { o.p[y*w+x] = box(t,max(0,x-k+1),max(0,y-k+1),x+1,y+1)>0 ? 1:0 } }; return o }
  let mask=open(ink); do { var c=bin.p.indices.map{ mask.p[$0]==1 ? UInt8(90) : (bin.p[$0]==1 ? 0:255) }; let gi=c.withUnsafeMutableBytes{ CGContext(data:$0.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!.makeImage()! }; dbg+=1; save(gi,"out/dbg\(dbg).png") }
  let minRun=50
  var segs=comps(runs(mask,minRun,vertical:false),v:false,minLen:minRun)+comps(runs(mask,minRun,vertical:true),v:true,minLen:minRun)
  // drop solid blocks & isolated pieces: a wall must touch/approach a perpendicular or be collinear with another
  FileHandle.standardError.write("segs \(segs.count) thin \(thin) k \(k) ink \(bin.p.reduce(0){$0+Int($1)}) mask \(mask.p.reduce(0){$0+Int($1)}) rot \(rot)\n".data(using:.utf8)!)
  if segs.isEmpty { return Result(segs:[],ops:[],rooms:[],lab:[Int32](repeating:0,count:w*h),bin:bin,rot:rot,img:img) }
  let T=segs.map(\.t).sorted()[segs.count/2]; segs=segs.filter{$0.t<4*T && $0.t>0.3*T}
  // gaps: collinear neighbours -> opening
  var ops=[(O,Double)](); var merged=[Seg]()
  for v in [false,true] { var L=segs.filter{$0.v==v}.sorted{$0.a<$1.a}
    while !L.isEmpty { var cur=L.removeFirst(); while let i=L.firstIndex(where:{abs($0.c-cur.c)<max(4,0.35*T) && $0.a-cur.b<18*T && $0.a>=cur.b-2}) { let n=L.remove(at:i); let gap=n.a-cur.b
        if gap>2*T { var cov=0; let g0=Int(cur.b)+4,g1=Int(n.a)-4; for q in g0..<g1 { for z in Int(cur.c-cur.t/2)-1...Int(cur.c+cur.t/2)+1 { if (v ? softBin[z,q]:softBin[q,z])==1 {cov+=1;break} } }
          var kind="opening"; if Double(cov)/Double(g1-g0)>0.8 {kind="window"} else { var best=0.0 // quarter-arc template: 2 hinges x 2 sides
            for hinge in [cur.b,n.a] { for side in [-1.0,1.0] { let dir=hinge==cur.b ? 1.0 : -1.0; var hit=0; for a in stride(from:10.0,through:80,by:2){ let al=hinge+dir*gap*cos(a * .pi/180),ac=cur.c+side*gap*sin(a * .pi/180); var on=false
                  for r in -4...4 { let X=Int((v ? ac:al))+(v ? r:0),Y=Int((v ? al:ac))+(v ? 0:r); if X>=0&&Y>=0&&X<w&&Y<h&&softBin[X,Y]==1 {on=true;break} ; let X2=Int((v ? ac:al))+(v ? 0:r),Y2=Int((v ? al:ac))+(v ? r:0); if X2>=0&&Y2>=0&&X2<w&&Y2<h&&softBin[X2,Y2]==1 {on=true;break} }; if on {hit+=1} }; best=max(best,Double(hit)/36) } }
            if best>0.75 {kind="door"} }
          ops.append((O(v:v,c:cur.c,a:cur.b,b:n.a,kind:kind),gap)) }
        cur.c=(cur.c*(cur.b-cur.a)+n.c*(n.b-n.a))/((cur.b-cur.a)+(n.b-n.a)); cur.b=n.b }
      merged.append(cur) } }
  // snap ends to perpendicular centrelines; reject walls with no junction
  var out=[Seg](); for var s in merged { var j=0; for p in merged where p.v != s.v && s.c>p.a-2*T && s.c<p.b+2*T { if abs(p.c-s.a)<2*T {s.a=p.c;j+=1}; if abs(p.c-s.b)<2*T {s.b=p.c;j+=1} }; if j>0 {out.append(s)} }
  // rooms: rasterise closed walls, label free space, drop components touching the border
  var wm=[UInt8](repeating:0,count:w*h); for s in out { let r=s.t/2; for q in max(0,Int(s.a-r))..<min(s.v ? h:w,Int(s.b+r)) { for z in max(0,Int(s.c-r))..<min(s.v ? w:h,Int(s.c+r)) { wm[s.v ? q*w+z : z*w+q]=1 } } }
  var lab=[Int32](repeating:0,count:w*h),id:Int32=0; var rooms=[(area:Double,x0:Int,y0:Int,x1:Int,y1:Int,id:Int)]()
  for s in 0..<w*h where wm[s]==0&&lab[s]==0 { id+=1; var st=[s]; lab[s]=id; var n=0,x0=w,x1=0,y0=h,y1=0; while let q=st.popLast(){ let x=q%w,y=q/w;n+=1;x0=min(x0,x);x1=max(x1,x);y0=min(y0,y);y1=max(y1,y); if x>0&&wm[q-1]==0&&lab[q-1]==0{lab[q-1]=id;st.append(q-1)}; if x<w-1&&wm[q+1]==0&&lab[q+1]==0{lab[q+1]=id;st.append(q+1)}; if y>0&&wm[q-w]==0&&lab[q-w]==0{lab[q-w]=id;st.append(q-w)}; if y<h-1&&wm[q+w]==0&&lab[q+w]==0{lab[q+w]=id;st.append(q+w)} }
    if x0>0&&y0>0&&x1<w-1&&y1<h-1&&Double(n)>100*T { rooms.append((Double(n),x0,y0,x1+1,y1+1,Int(id))) } }
  return Result(segs:out,ops:ops,rooms:rooms,lab:lab,bin:bin,rot:rot,img:img) }
func ocr(_ im:CGImage)->[(String,CGRect)] { let r=VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection=false; try! VNImageRequestHandler(cgImage:im).perform([r])
  let w=Double(im.width),h=Double(im.height); return (r.results ?? []).map{ let b=$0.boundingBox; return ($0.topCandidates(1)[0].string,CGRect(x:b.minX*w,y:(1-b.maxY)*h,width:b.width*w,height:b.height*h)) } }

setvbuf(stdout,nil,_IONBF,0)
var dbg=0
let base=draw(hollow:false), clk=ContinuousClock()
for (name,im,hol) in [("clean",base,false),("photo_moderate",degrade(base,mild:true),false),("photo_severe",degrade(base,mild:false),false),("hollow",draw(hollow:true),true),("hollow_as_solid",draw(hollow:true),false)] {
  save(im,"out/plan_\(name).png"); var r:Result!; let t=clk.measure{ r=extract(im,hollow:hol) }; var tx=[(String,CGRect)](); let to=clk.measure{ tx=ocr(r.img) }
  // score against truth at known px/cm
  func f(_ x:Double)->Double{(x-M)/S}
  let mw=gtW.filter{g in r.segs.contains{ $0.v==g.v && abs(f($0.c)-g.c)<5 && abs(f($0.a)-g.a)<12 && abs(f($0.b)-g.b)<12 }}.count
  let mo=gtO.filter{g in r.ops.contains{ $0.0.v==g.v && abs(f($0.0.c)-g.c)<8 && abs(f($0.0.a)-g.a)<8 && abs(f($0.0.b)-g.b)<8 && $0.0.kind==g.kind }}.count
  print("== \(name): extract \(t) ocr \(to) deskew \(String(format:"%.1f",r.rot))")
  print("   walls \(mw)/\(gtW.count) matched, \(r.segs.count) reported; openings \(mo)/\(gtO.count) matched, \(r.ops.count) reported; rooms \(r.rooms.count)/4")
  if mo<gtO.count { for q in r.ops { print(String(format:"     op %@ %@ c=%.0f a=%.0f b=%.0f",q.0.kind,q.0.v ? "V":"H",f(q.0.c),f(q.0.a),f(q.0.b))) } }
  var cand=[Double](); let re=try! Regex("([0-9]+[.,][0-9]+) ?[xX×] ?([0-9]+[.,][0-9]+)")
  for (s,b) in tx { if let m=s.firstMatch(of:re), let a=Double(m.output[1].substring!.replacingOccurrences(of:",",with:".")),let c=Double(m.output[2].substring!.replacingOccurrences(of:",",with:".")) { let id=Int(r.lab[Int(b.midY)*im.width+Int(b.midX)]); if let q=r.rooms.first(where:{$0.id==id}) { let W=Double(q.x1-q.x0),H=Double(q.y1-q.y0); let o1=(W/a,H/c),o2=(W/c,H/a); let p=abs(log(o1.0/o1.1))<abs(log(o2.0/o2.1)) ? o1:o2; cand+=[p.0/100,p.1/100] } } }
  cand.sort(); if !cand.isEmpty { print(String(format:"   scale from labels: median %.3f px/cm (truth %.3f), range %.3f-%.3f, n=%d",cand[cand.count/2],S,cand[0],cand.last!,cand.count)) } else {print("   no scale")}
  print("   text:",tx.map(\.0))
}
