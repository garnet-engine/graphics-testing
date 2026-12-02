require "garnet-graphics"

module Garnet::Graphics::Testing
  alias G = Garnet::Graphics

  # Builds an indexed, textured quad spanning coordinates from −1 to 1 on both axes.
  def self.quad
    G::Mesh.new(
      G::Stream(Float32).new([-1_f32, 1_f32, -1_f32, -1_f32, 1_f32, 1_f32, 1_f32, -1_f32]),
      G::Stream(Float32).new([0_f32, 0_f32, 0_f32, 1_f32, 1_f32, 0_f32, 1_f32, 1_f32]),
      G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 2_u32, 1_u32, 3_u32]))
  end

  # Asymmetric colors/alpha, rotated atlas mapping, transform, order and linear filtering.
  def self.draws
    source = G::Texture.new(G::Image.new(2, 2,
      Bytes[128, 20, 50, 128, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 64]))
    first = G::Draw.new(quad, G::Material.new(G::TextureRegion.new(source, rotated: true)))
    second = G::Draw.new(quad,
      G::Material.new(G::TextureRegion.new(source), G::Sampler.new(G::Filter::Linear),
        Garnet::Color.new(0.8_f32, 1_f32, 0.6_f32, 0.5_f32)),
      Garnet::Math::Mat4.identity.translate(0.15_f32, -0.1_f32).scale(0.5_f32, 0.5_f32))
    [first, second]
  end

  def self.bytes(image)
    image.pixels.to_a
  end

  # KTX2 textures in each precomputed format renderers upload, imported
  # from one 64×32 image (color gradients, a disc and an alpha ramp) with
  # full mip chains: the BCn and ASTC formats by Basis Universal, RGBA16F
  # from a small OpenEXR environment map.
  TEXTURE_FIXTURES = File.expand_path("../fixtures/textures", __DIR__)

  # The fixtures in `TEXTURE_FIXTURES` and their formats.
  PRECOMPUTED_FORMATS = {
    "bc1"      => G::TextureFormat::BC1,
    "bc3"      => G::TextureFormat::BC3,
    "bc4"      => G::TextureFormat::BC4,
    "bc5"      => G::TextureFormat::BC5,
    "bc7"      => G::TextureFormat::BC7,
    "astc_4x4" => G::TextureFormat::ASTC4x4,
    "astc_6x6" => G::TextureFormat::ASTC6x6,
    "astc_8x8" => G::TextureFormat::ASTC8x8,
    "rgba16f"  => G::TextureFormat::RGBA16F,
  }

  # Loads the precomputed texture fixture *name* (a `PRECOMPUTED_FORMATS` key).
  def self.precomputed_texture(name : String) : G::Texture
    G::Texture.load(Garnet::Content::FileSource.new(File.join(TEXTURE_FIXTURES, "#{name}.ktx2")), G::KTX2Decoder.new)
  end

  # Mip level *level* of *texture* (a precomputed texture) decoded to RGBA8
  # on the CPU, as a plain RGBA8 texture in the same color space: what a
  # renderer must draw for *texture* at that level.
  def self.decoded_level(texture : G::Texture, level : Int32 = 0) : G::Texture
    source = texture.resource.source.as?(Garnet::Content::Source) || raise ArgumentError.new("Expected a precomputed texture")
    data = source.open { |io| G::KTX2.read(io) }.decoded
    G::Texture.new(G::Image.new(data.level_width(level), data.level_height(level), data.levels[level], nil, data.color_space, data.alpha_mode))
  end

  # A draw covering the whole target with *texture*, nearest-sampled with
  # nearest mip selection, so a target of half the texture's size samples
  # mip level 1.
  def self.texture_draw(texture : G::Texture) : G::Draw
    G::Draw.new(quad, G::Material.new(G::TextureRegion.new(texture), G::Sampler.new(G::Filter::Nearest, mip: G::MipFilter::Nearest)))
  end

  # The largest and mean per-channel difference between two RGBA8 images
  # of the same size.
  def self.difference(a : G::Image, b : G::Image) : Tuple(Int32, Float64)
    raise ArgumentError.new("Image sizes differ") unless a.width == b.width && a.height == b.height
    x, y = a.bytes, b.bytes
    largest = 0
    total = 0_i64
    a.height.times do |row|
      (a.width * 4).times do |column|
        delta = (x[row * a.row_stride + column].to_i32 - y[row * b.row_stride + column]).abs
        largest = delta if delta > largest
        total += delta
      end
    end
    {largest, total / (a.width * a.height * 4)}
  end
end
