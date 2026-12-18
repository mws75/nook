import CoreGraphics
import Foundation
import Metal
import RealityKit

/// Tileable detail maps, painted once on the GPU. Colour maps are neutral, so one set serves every finish colour.
enum Surface: UInt32, CaseIterable, Sendable {
  case fabric, velvet, leather, grain, planks, stone, carpet, tile, foliage, plaster
  /// Real width of one repeat, in metres.
  var metres: Float {
    switch self {
    case .fabric: 0.16; case .velvet: 0.5; case .leather: 0.3; case .grain: 0.9; case .planks: 2.4; case .stone: 1.4
    case .carpet: 0.5; case .tile: 1.2; case .foliage: 0.25; case .plaster: 1.0
    }
  }
  var pixels: Int { switch self { case .planks, .stone: 2048; case .tile, .grain: 1024; default: 512 } }
}

struct SurfaceMaps {
  var color: TextureResource, normal: TextureResource
  /// Average of the colour map in linear light, divided out so a finish looks like its swatch.
  var mean: Float
}

@MainActor final class SurfaceTextures {
  static let shared = SurfaceTextures()
  private(set) var maps: [Surface: SurfaceMaps] = [:]
  private var loading: Task<Void, Never>?

  /// Finishes at once when already loaded. If the GPU work fails, surfaces stay plain.
  func load() async {
    if loading == nil {
      loading = Task {
        guard let images = await Task.detached(operation: { try? SurfacePainter().paintAll() }).value else { return }
        for (s, i) in images {
          if let c = try? await TextureResource(image: i.color, options: .init(semantic: .color)),
             let n = try? await TextureResource(image: i.normal, options: .init(semantic: .normal)) { maps[s] = SurfaceMaps(color: c, normal: n, mean: i.mean) }
        }
      }
    }
    await loading?.value
  }
}

struct Painted: Sendable { var color: CGImage, normal: CGImage, mean: Float }

struct SurfacePainter {
  let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLComputePipelineState
  init() throws {
    guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue(),
          let f = try d.makeLibrary(source: Self.source, options: nil).makeFunction(name: "paint") else { throw CocoaError(.featureUnsupported) }
    device = d; queue = q; pipeline = try d.makeComputePipelineState(function: f)
  }
  func paintAll() throws -> [(Surface, Painted)] {
    try Surface.allCases.map { ($0, try paint($0)) }
  }
  func paint(_ s: Surface) throws -> Painted {
    let n = s.pixels
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: false)
    d.usage = .shaderWrite; d.storageMode = .shared
    guard let c = device.makeTexture(descriptor: d), let m = device.makeTexture(descriptor: d),
          let b = queue.makeCommandBuffer(), let e = b.makeComputeCommandEncoder() else { throw CocoaError(.featureUnsupported) }
    var kind = s.rawValue
    e.setComputePipelineState(pipeline); e.setTexture(c, index: 0); e.setTexture(m, index: 1); e.setBytes(&kind, length: 4, index: 0)
    e.dispatchThreads(MTLSize(width: n, height: n, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    e.endEncoding(); b.commit(); b.waitUntilCompleted()
    guard let ci = c.image(), let mi = m.image() else { throw CocoaError(.featureUnsupported) }
    return Painted(color: ci, normal: mi, mean: average(c))
  }

  /// Samples the green channel.
  private func average(_ t: MTLTexture) -> Float {
    var row = [UInt8](repeating: 0, count: t.width * 4), sum = 0.0, n = 0.0
    for y in stride(from: 0, to: t.height, by: 16) {
      t.getBytes(&row, bytesPerRow: row.count, from: MTLRegionMake2D(0, y, t.width, 1), mipmapLevel: 0)
      for x in stride(from: 1, to: row.count, by: 64) { sum += pow(Double(row[x]) / 255, 2.2); n += 1 }
    }
    return Float(sum / max(1, n))
  }

  // h() returns (height, shade, warmth) at a point of the unit square. Every noise has an integer period, so edges meet.
  static let source = """
  #include <metal_stdlib>
  using namespace metal;
  float hash(int2 p, uint s) { uint n = uint(p.x) * 374761393u + uint(p.y) * 668265263u + s * 2246822519u; n = (n ^ (n >> 13)) * 1274126177u; return float((n ^ (n >> 16)) & 0xffffff) / 16777215.0; }
  float noise(float2 p, int2 per, uint s) {
    int2 i = int2(floor(p)); float2 f = fract(p); f = f * f * (3 - 2 * f);
    int2 a = ((i % per) + per) % per, b = (a + 1) % per;
    return mix(mix(hash(a, s), hash(int2(b.x, a.y), s), f.x), mix(hash(int2(a.x, b.y), s), hash(b, s), f.x), f.y);
  }
  float fbm(float2 u, int2 per, int oct, uint s) { float v = 0, a = 0.5, t = 0; for (int i = 0; i < oct; i++) { v += a * noise(u * float2(per), per, s + i); t += a; a *= 0.5; per *= 2; } return v / t; }
  // Distance to the nearest and second nearest cell centre.
  float2 cells(float2 u, int per, uint s) {
    float2 p = u * per; int2 i = int2(floor(p)); float2 f = fract(p), d = 9;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
      int2 g = ((i + int2(x, y)) % per + per) % per; float2 o = float2(x, y) + float2(hash(g, s), hash(g, s + 7)) - f; float l = length(o);
      if (l < d.x) { d.y = d.x; d.x = l; } else if (l < d.y) d.y = l; }
    return d;
  }
  // Wood figure running along x.
  float3 wood(float2 u, float seed) {
    uint s = uint(seed * 977) + 3; float2 w = float2(u.x, u.y);
    float bend = fbm(w, int2(2, 4), 3, s) - 0.5;
    float rings = 0.5 + 0.5 * sin((w.y * 9 + bend * 3.2) * 6.2831853);
    float fine = fbm(w, int2(5, 130), 3, s + 20), pore = smoothstep(0.66, 0.8, fbm(w, int2(14, 260), 2, s + 40));
    float shade = 0.93 - 0.075 * rings * (0.4 + fine) - 0.16 * (fine - 0.5) - 0.16 * pore;
    return float3(0.5 - 0.35 * pore + 0.12 * fine, shade, 0.35 * (1 - shade));
  }
  float3 h(float2 u, uint kind) {
    u = fract(u);
    switch (kind) {
    case 0: { // plain weave
      float2 t = u * 48; int2 c = int2(floor(t)); float2 f = fract(t) - 0.5; bool over = (c.x + c.y) & 1;
      float a = over ? f.y : f.x, b = over ? f.x : f.y; float ridge = sqrt(max(0.0, 1 - 4 * a * a)) * (1 - 1.1 * b * b);
      float slub = hash(int2(over ? c.y : c.x, over), 5); float n = fbm(u, int2(6, 6), 4, 1);
      return float3(ridge * 0.8, 0.70 + 0.22 * ridge + 0.07 * (slub - 0.5) + 0.03 * (n - 0.5), 0); }
    case 1: { float n = fbm(u, int2(5, 5), 5, 2), m = fbm(u, int2(120, 120), 2, 9); return float3(m * 0.25, 0.94 + 0.16 * (n - 0.5), 0); }
    case 2: { float2 c = cells(u, 60, 3); float e = smoothstep(0.0, 0.35, c.y - c.x), n = fbm(u, int2(4, 4), 5, 4); return float3(e, 0.90 + 0.05 * e + 0.14 * (n - 0.5), 0); }
    case 3: return wood(u, 0.31);
    case 4: { // floorboards, 13 cm wide, staggered
      float rows = 18; float r = floor(u.y * rows), off = hash(int2(int(r), 1), 11); float x = fract(u.x + off);
      float two = floor(x * 2), id = hash(int2(int(r), int(two) + 3), 17); float2 f = float2(fract(x * 2), fract(u.y * rows));
      float3 w = wood(fract(float2(x * 0.5 + id, (f.y * 0.055 + id * 7.3))), floor(id * 5) / 5);
      float gap = min(min(f.y, 1 - f.y) * 0.133, min(f.x, 1 - f.x) * 1.2); float g = smoothstep(0.0005, 0.0026, gap);
      float tone = 0.93 + 0.13 * (id - 0.5);
      return float3(mix(0.0, 0.8 + w.x * 0.2, g), mix(0.93, w.y, 0.75) * tone * mix(0.55, 1.0, g), 0.6 * w.z + 0.04 * (id - 0.5)); }
    case 5: { // soft marble
      float2 q = float2(fbm(u, int2(3, 3), 5, 6), fbm(u, int2(3, 3), 5, 12)); float n = fbm(u + 0.35 * q, int2(3, 3), 6, 18);
      float v = pow(1 - smoothstep(0.0, 0.07, abs(n - 0.5)), 2.0), cloud = fbm(u, int2(2, 2), 5, 30);
      return float3(0.5, 0.97 - 0.22 * v * smoothstep(0.35, 0.7, cloud) - 0.07 * cloud, -0.03 * v); }
    case 6: { float n = fbm(u, int2(90, 90), 2, 8), c = cells(u, 70, 4).x, big = fbm(u, int2(4, 4), 4, 21); return float3(1 - c, 0.97 - 0.35 * c - 0.18 * (n - 0.5) + 0.03 * (big - 0.5), 0); }
    case 7: { // 30 cm tiles
      float2 t = u * 4, f = fract(t); int2 c = int2(floor(t)); float e = min(min(f.x, 1 - f.x), min(f.y, 1 - f.y)); float g = smoothstep(0.004, 0.012, e);
      float n = fbm(u, int2(6, 6), 5, 14);
      return float3(g, mix(0.72, 0.96 + 0.05 * (hash(c, 2) - 0.5) + 0.07 * (n - 0.5), g), 0); }
    case 8: { float n = fbm(u, int2(5, 5), 4, 5), v = fbm(u, int2(3, 40), 2, 15); return float3(v, 0.93 + 0.2 * (n - 0.5) - 0.06 * v, 0.14 * (n - 0.5)); }
    default: { float n = fbm(u, int2(40, 40), 3, 25); return float3(n, 0.985 + 0.02 * (n - 0.5), 0); }
    }
  }
  constant float bump[] = { 0.0035, 0.0012, 0.0022, 0.0007, 0.0011, 0.0, 0.010, 0.0030, 0.002, 0.0011 };
  kernel void paint(texture2d<float, access::write> color [[texture(0)]], texture2d<float, access::write> normal [[texture(1)]], constant uint& kind [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float n = color.get_width(); float2 u = (float2(g) + 0.5) / n; float e = 1 / n;
    // Four samples a texel keep fine threads from shimmering.
    float3 c = (h(u + float2(-e, -e) / 4, kind) + h(u + float2(e, -e) / 4, kind) + h(u + float2(-e, e) / 4, kind) + h(u + float2(e, e) / 4, kind)) / 4;
    color.write(float4(saturate(float3(c.y + c.z * 0.5, c.y, c.y - c.z)), 1), g);
    float dx = h(u + float2(e, 0), kind).x - h(u - float2(e, 0), kind).x, dy = h(u + float2(0, e), kind).x - h(u - float2(0, e), kind).x;
    float3 m = normalize(float3(-dx * bump[kind] / (2 * e), dy * bump[kind] / (2 * e), 1));
    normal.write(float4(m * 0.5 + 0.5, 1), g);
  }
  """
}

extension MTLTexture {
  /// For `.rgba8Unorm` and `.bgra8Unorm_srgb` textures the CPU can read. Alpha is taken as premultiplied.
  func image() -> CGImage? {
    let row = width * 4
    var bytes = Data(count: row * height)
    bytes.withUnsafeMutableBytes { b in
      if let p = b.baseAddress { getBytes(p, bytesPerRow: row, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0) }
    }
    let order = pixelFormat == .rgba8Unorm ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard let space = CGColorSpace(name: CGColorSpace.sRGB), let p = CGDataProvider(data: bytes as CFData) else { return nil }
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space, bitmapInfo: .init(rawValue: order), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
