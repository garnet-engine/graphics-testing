require "spec"
require "../src/garnet-graphics-testing"
{% if flag?(:composition_metal) %}
  require "garnet-renderer-metal"
{% elsif flag?(:composition_vulkan) %}
  require "garnet-renderer-vulkan"
{% elsif flag?(:gles) %}
  require "garnet-renderer-gl"
  require "egl"
{% else %}
  require "garnet-renderer-gl"
  require "garnet-platform-glfw"
{% end %}

private alias T = Garnet::Graphics::Testing
private alias Gfx = Garnet::Graphics

private def with_texture_renderer(&)
  {% if flag?(:composition_metal) %}
    renderer = Garnet::Metal::Renderer.new
    begin
      yield renderer
    ensure
      renderer.close
    end
  {% elsif flag?(:composition_vulkan) %}
    renderer = Garnet::Vulkan::Renderer.new
    begin
      yield renderer
    ensure
      renderer.close
    end
  {% elsif flag?(:gles) %}
    EGL::Context.open(64, 64) do
      GL::Context.open do
        renderer = Garnet::OpenGL::Renderer.new
        begin
          yield renderer
        ensure
          renderer.close
        end
      end
    end
  {% else %}
    Garnet::Platform::GLFWHost.open(64, 64, "Texture format spec", visible: false) do
      renderer = Garnet::OpenGL::Renderer.new
      begin
        yield renderer
      ensure
        renderer.close
      end
    end
  {% end %}
end

describe "precomputed texture formats" do
  it "draws every compressed and half-float level like its CPU decoding, natively or decoded" do
    with_texture_renderer do |renderer|
      T::PRECOMPUTED_FORMATS.each do |name, format|
        texture = T.precomputed_texture(name)
        texture.format.should eq(format)
        renderer.prepare(texture).levels.should eq(texture.resource.mip_levels)
        texture.resource.mip_levels.should be >= 6
        {0, 1}.each do |level|
          target = Gfx::RenderTarget.new(texture.width >> level, texture.height >> level)
          drawn = renderer.readback(renderer.render([T.texture_draw(texture)], target))
          expected = renderer.readback(renderer.render([T.texture_draw(T.decoded_level(texture, level))], target))
          largest, mean = T.difference(drawn, expected)
          # GPUs decode sRGB blocks straight to linear light, the reference
          # first to 8-bit sRGB, so bright texels may differ by a few levels.
          unless largest <= 4 && mean <= 0.5
            fail "#{name} level #{level} (#{renderer.supports?(format) ? "native" : "decoded"}): largest difference #{largest}, mean #{mean}"
          end
        end
      end
    end
  end

  it "reports native support for its uncompressed formats and samples half floats beyond 1" do
    with_texture_renderer do |renderer|
      renderer.supports?(Gfx::TextureFormat::RGBA8).should be_true
      renderer.supports?(Gfx::TextureFormat::RGBA16F).should be_true
      {% if flag?(:composition_metal) %}
        # Every Metal GPU on macOS samples BCn; Apple silicon also ASTC.
        renderer.supports?(Gfx::TextureFormat::BC7).should be_true
      {% end %}
      bright = Gfx::TextureData.new(Gfx::TextureFormat::RGBA16F, 1, 1, [Gfx::HalfFloat.pack([4_f32, 0.6_f32, 0.25_f32, 1_f32])],
        color_space: Gfx::ColorSpace::Linear)
      io = IO::Memory.new
      Gfx::KTX2.write(io, bright)
      texture = Gfx::Texture.load(Garnet::Content::MemorySource.new(io.to_slice), Gfx::KTX2Decoder.new)
      output = renderer.render([T.texture_draw(texture)], Gfx::RenderTarget.new(2, 2, format: Gfx::ColorFormat::RGBA16F))
      # The HDR target keeps 4.0; tone mapping, not the texture, decides
      # how it displays. An RGBA8 target clamps it.
      clamped = renderer.readback(renderer.render([T.texture_draw(texture)], Gfx::RenderTarget.new(2, 2)))
      clamped.bytes[0, 4].should eq(Bytes[255, 153, 64, 255])
      output.width.should eq(2)
    end
  end
end
