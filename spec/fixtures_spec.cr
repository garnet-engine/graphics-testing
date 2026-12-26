require "spec"
require "../src/garnet-graphics-testing"
require "../src/garnet-graphics-testing/vertex_shift"

# CPU-only checks of the exported fixtures. Unlike the composition and
# texture-format specs, these need no renderer or window, so they also run
# headless (for example on Windows CI).

private alias T = Garnet::Graphics::Testing
private alias Gfx = Garnet::Graphics

private def image_of(texture : Gfx::Texture) : Gfx::Image
  resource = texture.resource
  source = resource.source.as(Garnet::Content::Source)
  decoder = resource.decoder.as(Gfx::ImageDecoder)
  source.open { |io| decoder.decode(io) }
end

describe Garnet::Graphics::Testing do
  it "builds an indexed quad spanning -1 to 1" do
    quad = T.quad
    quad.vertex_count.should eq(4)
    quad.index_count.should eq(6)
    quad.positions.to_a.minmax.should eq({-1_f32, 1_f32})
  end

  it "builds a rotated draw and a tinted, transformed linear draw" do
    first, second = T.draws
    first.material.region.rotated.should be_true
    second.material.region.rotated.should be_false
    second.material.sampler.filter.should eq(Gfx::Filter::Linear)
  end

  it "loads every precomputed fixture with its format and a mip chain" do
    T::PRECOMPUTED_FORMATS.each do |name, format|
      texture = T.precomputed_texture(name)
      texture.format.should eq(format)
      texture.width.should be > 1
      texture.height.should be > 1
      texture.resource.mip_levels.should be >= 6
    end
  end

  it "decodes each precomputed fixture level to RGBA8 on the CPU" do
    T::PRECOMPUTED_FORMATS.each_key do |name|
      texture = T.precomputed_texture(name)
      2.times do |level|
        decoded = T.decoded_level(texture, level)
        decoded.format.should eq(Gfx::TextureFormat::RGBA8)
        {decoded.width, decoded.height}.should eq({Math.max(1, texture.width >> level), Math.max(1, texture.height >> level)})
        image = image_of(decoded)
        T.difference(image, image).should eq({0, 0.0})
      end
    end
  end

  it "decodes block-compressed fixtures close to the BC7 reference" do
    reference = image_of(T.decoded_level(T.precomputed_texture("bc7")))
    {"bc3", "astc_4x4"}.each do |name|
      largest, mean = T.difference(image_of(T.decoded_level(T.precomputed_texture(name))), reference)
      largest.should be < 64
      mean.should be < 4.0
    end
  end

  it "measures the largest and mean channel difference" do
    a = Gfx::Image.new(1, 1, Bytes[10, 20, 30, 40])
    b = Gfx::Image.new(1, 1, Bytes[13, 20, 30, 35])
    T.difference(a, b).should eq({5, 2.0})
    expect_raises(ArgumentError, "Image sizes differ") do
      T.difference(a, Gfx::Image.new(2, 1, Bytes.new(8)))
    end
  end
end

describe "vertex shift fixture" do
  it "uses one vertex stage with distinct per-draw shifts in every pass" do
    T.vertex_shift_frames.each_value do |frame|
      left, right = frame.draws.map(&.material)
      left.vertex.should_not be_nil
      left.vertex.should be(right.vertex)
      left.parameters.should_not be_nil
      right.parameters.should_not be_nil
      left.parameters.try(&.bytes).should_not eq(right.parameters.try(&.bytes))
    end
  end
end
