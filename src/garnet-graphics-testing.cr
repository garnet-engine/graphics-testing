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
end
