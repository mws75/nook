import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
// metres; y down; item local: back edge at -d/2 in y, front faces +y for rot 0. rot k = k*90 deg clockwise
struct RNG { var s:UInt64; mutating func u()->UInt64{ s &+= 0x9E3779B97F4A7C15; var z=s; z=(z^(z>>30))&*0xBF58476D1CE4E5B9; z=(z^(z>>27))&*0x94D049BB133111EB; return z^(z>>31) }
  mutating func d()->Double{ Double(u()>>11)*0x1p-53 }; mutating func n(_ k:Int)->Int{ Int(u()%UInt64(k)) }; mutating func g()->Double{ (-2*log(max(d(),1e-12))).squareRoot()*cos(2 * .pi*d()) } }
struct R { var x0,y0,x1,y1:Double; @inline(__always) func ov(_ o:R)->Double{ max(0,min(x1,o.x1)-max(x0,o.x0))*max(0,min(y1,o.y1)-max(y0,o.y0)) }; var area:Double{(x1-x0)*(y1-y0)} }
enum K:Int { case sofa,arm,coffee,tv,shelf,lamp,bed,night,wardrobe,desk }
struct Item { var k:K; var w,d:Double; var front,side:Double; var wall:Bool; var h:Double }   // clearances, wall-hugging, height
struct Pose { var x,y:Double; var r:Int }
struct Room { var w,h:Double; var doors:[(R,SIMD2<Double>)]; var windows:[(R)] } // door swing/landing keep-clear + entry point; window strip
let D=[SIMD2<Double>(0,1),SIMD2(-1,0),SIMD2(0,-1),SIMD2(1,0)]
@inline(__always) func rect(_ i:Item,_ p:Pose)->R{ let (a,b)=p.r%2==0 ? (i.w/2,i.d/2):(i.d/2,i.w/2); return R(x0:p.x-a,y0:p.y-b,x1:p.x+a,y1:p.y+b) }
@inline(__always) func frontZone(_ i:Item,_ p:Pose)->R{ var r=rect(i,p); switch p.r { case 0:r.y0=r.y1;r.y1+=i.front; case 1:r.x1=r.x0;r.x0-=i.front; case 2:r.y1=r.y0;r.y0-=i.front; default:r.x0=r.x1;r.x1+=i.front }; return r }
func reach(_ room:Room,_ rs:[R],_ its:[Item])->(Int,Int) { // bit-parallel flood on 10 cm grid, person radius 0.25; returns (unreachable items, unreachable doors)
  let W=min(64,Int(room.w*10)),H=Int(room.h*10); var free=[UInt64](repeating:W==64 ? .max:(1<<UInt64(W))-1,count:H)
  func block(_ r:R,_ m:Double){ let a=max(0,Int(((r.x0-m)*10).rounded(.up))),b=min(W-1,Int(((r.x1+m)*10).rounded(.down))-1),c=max(0,Int(((r.y0-m)*10).rounded(.up))),e=min(H-1,Int(((r.y1+m)*10).rounded(.down))-1); if a>b||c>e {return}; let k=(b-a+1==64 ? UInt64.max:((1<<UInt64(b-a+1))-1))<<UInt64(a); for y in c...e {free[y] &= ~k} }
  for i in rs.indices { block(rs[i],0.2) }
  var f=[UInt64](repeating:0,count:H); let s=room.doors[0].1; let sx=min(W-1,max(0,Int(s.x*10))),sy=min(H-1,max(0,Int(s.y*10))); f[sy]=1<<UInt64(sx); f[sy] &= free[sy]
  var ch=true; while ch { ch=false
    func step(_ y:Int){ var v=f[y]; if y>0 {v|=f[y-1]}; if y<H-1 {v|=f[y+1]}; v &= free[y]; var o:UInt64=0; while o != v { o=v; v |= ((v<<1)|(v>>1)) & free[y] }; if v != f[y] {f[y]=v;ch=true} }
    for y in 0..<H {step(y)}; for y in stride(from:H-1,through:0,by:-1) {step(y)} }
  func hit(_ r:R)->Bool{ let a=max(0,Int(r.x0*10)),b=min(W-1,Int(r.x1*10)),c=max(0,Int(r.y0*10)),e=min(H-1,Int(r.y1*10)); if a>b||c>e {return false}; let k=(b-a+1>=64 ? UInt64.max:((1<<UInt64(b-a+1))-1))<<UInt64(a); for y in c...e where f[y]&k != 0 {return true}; return false }
  var bad=0; for i in rs.indices { let r=rs[i]; if !hit(R(x0:r.x0-0.35,y0:r.y0-0.35,x1:r.x1+0.35,y1:r.y1+0.35)) {bad+=1} }
  var bd=0; for d in room.doors.dropFirst() where !hit(R(x0:d.1.x-0.15,y0:d.1.y-0.15,x1:d.1.x+0.15,y1:d.1.y+0.15)) {bd+=1}; return (bad,bd) }
func band(_ d:Double,_ m:Double,_ M:Double)->Double{ d<m ? 1-(d/m)*(d/m) : d>M ? 1-(M/d)*(M/d) : 0 }  // 0 in range, ->1 outside (1 - Merrell t, alpha 2)
func cost(_ room:Room,_ I:[Item],_ P:[Pose],_ T:inout [Double])->Double { let n=I.count; var rs=[R](); rs.reserveCapacity(n); for i in 0..<n {rs.append(rect(I[i],P[i]))}; for k in T.indices {T[k]=0}
  for i in 0..<n { let r=rs[i]; let inside=r.ov(R(x0:0,y0:0,x1:room.w,y1:room.h)); T[0]+=(r.area-inside)                           // 0 outside
    for j in i+1..<max(n,i+1) { T[1]+=r.ov(rs[j]); if I[i].k != .lamp && I[j].k != .lamp { let o=rs[j],gx=max(0,o.x0-r.x1,r.x0-o.x1),gy=max(0,o.y0-r.y1,r.y0-o.y1),q=(gx*gx+gy*gy).squareRoot(); if q<0.3 {T[11]+=1-q/0.3} } }                                                                          // 1 overlap
    for d in room.doors {T[2]+=r.ov(d.0)}                                                                                   // 2 door keep-clear
    if I[i].h>0.9 { for w in room.windows {T[3]+=r.ov(w)} }                                                                  // 3 tall in front of window
    if I[i].front>0 { let z=frontZone(I[i],P[i]); T[4]+=(z.area-z.ov(R(x0:0,y0:0,x1:room.w,y1:room.h)))/z.area; for j in 0..<n where j != i { let pr=(I[i].k == .sofa||I[i].k == .arm)&&I[j].k == .coffee; if !pr {T[4]+=z.ov(rs[j])/z.area} } } // 4 clearance
    if I[i].wall { let b:Double; switch P[i].r { case 0:b=r.y0; case 1:b=room.w-r.x1; case 2:b=room.h-r.y1; default:b=r.x0 }; T[5]+=(I[i].k == .tv||I[i].k == .shelf ? 4:1)*min(1,abs(b)/0.5) }; if I[i].k == .lamp { T[5]+=min(1,max(0,min(r.x0,r.y0,room.w-r.x1,room.h-r.y1)-0.15)/0.5) } }          // 5 back to wall
  func first(_ k:K)->Int?{ I.firstIndex{$0.k==k} }
  func faces(_ a:Int,_ b:Int)->(Double,Double,Double){ let v=SIMD2(P[b].x-P[a].x,P[b].y-P[a].y),l=max(1e-6,(v*v).sum().squareRoot()); let f=D[P[a].r]; return (l,(v*f).sum()/l,abs(v.x*f.y-v.y*f.x)) }
  if let s=first(.sofa) {
    if let c=first(.coffee) { let (_,co,lat)=faces(s,c); let a=rs[s],b=rs[c]; let gx=max(0,max(a.x0-b.x1,b.x0-a.x1)),gy=max(0,max(a.y0-b.y1,b.y0-a.y1)); T[6]+=band(max(0.01,(gx*gx+gy*gy).squareRoot()),0.40,0.46)+(1-co)+min(1,lat/0.5)+(P[c].r%2==P[s].r%2 ? 0:0.5) }
    if let t=first(.tv) { let (l,co,lat)=faces(s,t),(_,co2,_)=faces(t,s); T[7]+=(1-co)+(1-co2)+min(1,lat/0.6)+band(l,2.0,3.5); let sr=rs[s],tr=rs[t]; let cor = P[s].r%2==0 ? R(x0:max(sr.x0,tr.x0),y0:min(sr.y1,tr.y1),x1:min(sr.x1,tr.x1),y1:max(sr.y0,tr.y0)):R(x0:min(sr.x1,tr.x1),y0:max(sr.y0,tr.y0),x1:max(sr.x0,tr.x0),y1:min(sr.y1,tr.y1)); if cor.x1>cor.x0&&cor.y1>cor.y0 { for q in 0..<n where q != s&&q != t&&I[q].h>0.6 { T[12]+=min(1,rs[q].ov(cor)/0.2) } } }                   // 7 focal
    for a in 0..<n where I[a].k == .arm { let (l,co,_)=faces(a,s); let (_,cs,_)=faces(s,a); T[8]+=band(l,1.2,2.4)+0.5*(1-co)+0.5*(1-max(0,cs)); if let t=first(.tv) {T[7]+=0.35*(1-faces(a,t).1)} }   // 8 conversation
    let ar=(0..<n).filter{I[$0].k == .arm}; if ar.count==2 { let f=D[P[s].r],t=SIMD2(-f.y,f.x); func lo(_ i:Int)->(Double,Double){ let v=SIMD2(P[i].x-P[s].x,P[i].y-P[s].y); return ((v*f).sum(),(v*t).sum()) }; let a=lo(ar[0]),b=lo(ar[1]); let opp=abs(a.0-b.0)+abs(a.1+b.1), side=abs(a.1-b.1)+abs(abs(a.0-b.0)-1.0); T[13]+=min(1,min(opp,side)/1.0)+(min(opp,side)==side&&P[ar[0]].r != P[ar[1]].r ? 0.5:0) }
    if let l=first(.lamp) { var m=9.0; for q in 0..<n where I[q].k == .sofa||I[q].k == .arm { let a=rs[q],b=rs[l]; let gx=max(0,max(a.x0-b.x1,b.x0-a.x1)),gy=max(0,max(a.y0-b.y1,b.y0-a.y1)); m=min(m,(gx*gx+gy*gy).squareRoot()) }; T[6]+=m<0.3 ? 0:1-(0.3/m)*(0.3/m) } }
  var sx=0.0,sy=0.0,sa=0.0; for r in rs { sx+=(r.x0+r.x1)/2*r.area; sy+=(r.y0+r.y1)/2*r.area; sa+=r.area }; let bx=sx/sa/room.w-0.5,by=sy/sa/room.h-0.5; T[9]=2*(bx*bx+by*by).squareRoot()     // 9 balance
  let (u,ud)=reach(room,rs,I); T[10]=Double(u)+2*Double(ud)                                                                                  // 10 circulation
  return zip(T,Wt).reduce(0){$0+$1.0*$1.1} }
let names=["outside","overlap","door","window","clear","wall","pair","focal","convo","balance","circ","gap","sight","symm"], Wt:[Double]=[40,40,25,10,4,3,4,4,2.5,1.5,6,2,4,1.5]
func solve(_ room:Room,_ I:[Item],seed:UInt64,iters:Int)->([Pose],Double,[Double]) { var g=RNG(s:seed); var T=[Double](repeating:0,count:14)
  func snap(_ i:Int,_ g:inout RNG)->Pose { let r=g.n(4); let d=I[i].d/2,w=I[i].w/2; let m=0.02; switch r { case 0:return Pose(x:w+g.d()*max(0,room.w-2*w),y:d+m,r:0); case 1:return Pose(x:room.w-d-m,y:w+g.d()*max(0,room.h-2*w),r:1); case 2:return Pose(x:w+g.d()*max(0,room.w-2*w),y:room.h-d-m,r:2); default:return Pose(x:d+m,y:w+g.d()*max(0,room.h-2*w),r:3) } }
  var P=I.indices.map{ I[$0].wall ? snap($0,&g):Pose(x:g.d()*room.w,y:g.d()*room.h,r:g.n(4)) }; var c=cost(room,I,P,&T),best=P,bc=c
  for it in 0..<iters { let f=Double(it)/Double(iters),temp=3.0*pow(0.02/3.0,f),sg=0.8*pow(0.03/0.8,f); var Q=P; let i=g.n(I.count)
    switch g.n(20) { case 0..<10: Q[i].x+=g.g()*sg; Q[i].y+=g.g()*sg
      case 10..<12: Q[i].r=g.n(4)
      case 12..<16: Q[i]=snap(i,&g)
      case 16..<17: let j=g.n(I.count); (Q[i],Q[j])=(Q[j],Q[i])
      default: // relational move: place coffee/arm/tv relative to sofa
        if let s=I.firstIndex(where:{$0.k == .sofa}), i != s { let f=D[P[s].r],t=SIMD2(-f.y,f.x); let dist = I[i].k == .coffee ? I[s].d/2+0.43+I[i].d/2 : 1.4+g.d()*1.8; let side = I[i].k == .coffee||I[i].k == .tv ? 0 : (g.d()<0.5 ? -1.0:1.0)*(0.9+g.d()*0.8); Q[i]=Pose(x:P[s].x+f.x*dist+t.x*side,y:P[s].y+f.y*dist+t.y*side,r:I[i].k == .coffee ? P[s].r : (P[s].r+(I[i].k == .tv ? 2:1+2*g.n(2)))%4) } else { Q[i].x+=g.g()*sg } }
    let n=cost(room,I,Q,&T); if n<=c || g.d()<exp((c-n)/temp) { P=Q;c=n; if c<bc {bc=c;best=P} } }
  _=cost(room,I,best,&T); return (best,bc,T) }
func diff(_ I:[Item],_ a:[Pose],_ b:[Pose])->Double{ var s=0.0; for i in I.indices { s+=I[i].w*I[i].d*(min(2,((a[i].x-b[i].x)*(a[i].x-b[i].x)+(a[i].y-b[i].y)*(a[i].y-b[i].y)).squareRoot())+(a[i].r==b[i].r ? 0:0.5)) }; return s/I.reduce(0){$0+$1.w*$1.d} }
let items=[Item(k:.sofa,w:2.1,d:0.9,front:0.76,side:0,wall:true,h:0.85),Item(k:.coffee,w:1.1,d:0.6,front:0,side:0,wall:false,h:0.4),Item(k:.tv,w:1.6,d:0.4,front:0.6,side:0,wall:true,h:0.5),Item(k:.arm,w:0.8,d:0.8,front:0.5,side:0,wall:false,h:0.85),Item(k:.arm,w:0.8,d:0.8,front:0.5,side:0,wall:false,h:0.85),Item(k:.shelf,w:0.9,d:0.35,front:0.6,side:0,wall:true,h:1.9),Item(k:.lamp,w:0.35,d:0.35,front:0,side:0,wall:false,h:1.6)]
let room=Room(w:4.85,h:4.35,doors:[(R(x0:0,y0:0.9,x1:0.95,y1:1.9),SIMD2(0.45,1.4)),(R(x0:3.95,y0:2.9,x1:4.85,y1:3.8),SIMD2(4.5,3.35)),(R(x0:1.9,y0:3.4,x1:2.8,y1:4.35),SIMD2(2.35,4.0))],windows:[R(x0:1.4,y0:0,x1:3.2,y1:0.4)])
func board(chains:Int,iters:Int,base:UInt64)->[([Pose],Double,[Double])] { let out=UnsafeMutableBufferPointer<([Pose],Double,[Double])?>.allocate(capacity:chains); out.initialize(repeating:nil); nonisolated(unsafe) let o=out
  DispatchQueue.concurrentPerform(iterations:chains){ o[$0]=solve(room,items,seed:base &+ UInt64($0)&*0x9E37,iters:iters) }
  let all=out.map{$0!}.enumerated().sorted{ ($0.element.1,$0.offset)<($1.element.1,$1.offset) }.map(\.element); out.deallocate()
  var pick=[all[0]]; while pick.count<4 { let c=all.filter{a in a.1<all[0].1+4 && !pick.contains{diff(items,$0.0,a.0)<0.25}}; guard let b=c.min(by:{a,b in a.1-3*pick.map{diff(items,$0.0,a.0)}.min()! < b.1-3*pick.map{diff(items,$0.0,b.0)}.min()!}) else {break}; pick.append(b) }; return pick } // MMR-style diversity
let clk=ContinuousClock(); print("cores",ProcessInfo.processInfo.activeProcessorCount)
for (ch,it) in [(16,5000),(16,10000),(32,10000),(32,20000)] { var r=[([Pose],Double,[Double])](); let t=clk.measure{ r=board(chains:ch,iters:it,base:42) }; print("chains \(ch) iters \(it)",t,"variants",r.count,r.map{String(format:"%.2f",$0.1)}) }
let a=board(chains:32,iters:10000,base:42),b=board(chains:32,iters:10000,base:42); print("deterministic",zip(a,b).allSatisfy{ zip($0.0,$1.0).allSatisfy{$0.x==$1.x&&$0.y==$1.y&&$0.r==$1.r} })
for v in a { print(String(format:"%.2f",v.1),zip(names,v.2).map{"\($0.0)=\(String(format:"%.2f",$0.1))"}.joined(separator:" ")) }
var feas=0; for s in 0..<50 { let r=board(chains:32,iters:10000,base:UInt64(1000+s*77)); if r[0].2[0]+r[0].2[1]+r[0].2[2]+r[0].2[3]<0.02 && r[0].2[10]==0 {feas+=1} }; print("best feasible in \(feas)/50 seeds")
let sc=90.0,gw=Int((room.w+0.4)*sc)*a.count,gh=Int((room.h+0.4)*sc); let g=CGContext(data:nil,width:gw,height:gh,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
g.setFillColor(gray:1,alpha:1); g.fill(CGRect(x:0,y:0,width:gw,height:gh)); g.translateBy(x:0,y:Double(gh)); g.scaleBy(x:sc,y:-sc); g.setLineWidth(0.03)
let col:[K:CGColor]=[.sofa:CGColor(red:0.4,green:0.6,blue:0.5,alpha:1),.arm:CGColor(red:0.8,green:0.6,blue:0.4,alpha:1),.coffee:CGColor(red:0.6,green:0.45,blue:0.3,alpha:1),.tv:CGColor(gray:0.25,alpha:1),.shelf:CGColor(red:0.6,green:0.3,blue:0.3,alpha:1),.lamp:CGColor(red:0.95,green:0.8,blue:0.2,alpha:1)]
for (n,v) in a.enumerated() { g.saveGState(); g.translateBy(x:0.2+Double(n)*(room.w+0.4),y:0.2); func rr(_ r:R)->CGRect{CGRect(x:r.x0,y:r.y0,width:r.x1-r.x0,height:r.y1-r.y0)}
  for d in room.doors {g.setFillColor(CGColor(red:1,green:0.85,blue:0.85,alpha:1));g.fill(rr(d.0))}; for w in room.windows {g.setFillColor(CGColor(red:0.8,green:0.9,blue:1,alpha:1));g.fill(rr(w))}; g.setStrokeColor(gray:0,alpha:1); g.stroke(CGRect(x:0,y:0,width:room.w,height:room.h))
  for i in items.indices { let r=rect(items[i],v.0[i]); g.setFillColor(col[items[i].k]!); g.fill(rr(r)); let f=D[v.0[i].r]; g.setStrokeColor(CGColor(red:0.9,green:0,blue:0,alpha:1)); g.move(to:CGPoint(x:v.0[i].x,y:v.0[i].y)); g.addLine(to:CGPoint(x:v.0[i].x+f.x*items[i].d/2,y:v.0[i].y+f.y*items[i].d/2)); g.strokePath() }; g.restoreGState() }
let dst=CGImageDestinationCreateWithURL(URL(fileURLWithPath:"out/layout.png") as CFURL,UTType.png.identifier as CFString,1,nil)!; CGImageDestinationAddImage(dst,g.makeImage()!,nil); CGImageDestinationFinalize(dst)
