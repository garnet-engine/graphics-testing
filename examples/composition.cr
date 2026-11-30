require "garnet-vector"
require "garnet-scene"
require "garnet-svg"
require "garnet-text-harfbuzz"
require "garnet-text-layout"
require "harfbuzz/testing"
{% if flag?(:composition_metal) %}
  require "garnet-renderer-metal"
  require "appkit"
{% elsif flag?(:composition_vulkan) %}
  require "garnet-platform-glfw-vulkan"
{% else %}
  require "garnet-renderer-gl"
  require "garnet-platform-glfw"
{% end %}

alias G = Garnet::Graphics
alias C = G::Components
alias V = Garnet::Vector
alias S = Garnet::Scene::Components

# One scene definition for every renderer. All values are in top-left pixel units.
root = Garnet::Entity.new
panel = Garnet::Entity.new
panel << S::Transform.new(x: 80_f32, y: 70_f32)
panel << C::Layer.new(0.85_f32)
root << panel
background = Garnet::Entity.new
panel_paint = G::LinearGradient.new(0, 0, 480, 300, [
  G::GradientStop.new(0, Garnet::Color.new(0.03_f32, 0.06_f32, 0.14_f32, 1_f32)),
  G::GradientStop.new(1, Garnet::Color.new(0.18_f32, 0.12_f32, 0.35_f32, 1_f32)),
])
background << C::Drawable.new(V::Shape.new(V::Path.round_rect(0, 0, 480, 300, 30), panel_paint))
panel << background

font = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
label = Garnet::Entity.new
arabic_font = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::ARABIC))
family = Garnet::Text::FontFamily.new([font.as(Garnet::Text::Font), arabic_font.as(Garnet::Text::Font)])
heading = Garnet::Text::Paragraph.layout("Garnet · مرحبا · vector text", family,
  Garnet::Text::ParagraphStyle.new(size: 20_f32, width: 420_f32, language: "ar"))
label << S::Transform.new(x: 30_f32, y: 18_f32)
label << C::Drawable.new(heading.primitive)
panel << label

orbit = Garnet::Entity.new
orbit << S::Transform.new(x: 140_f32, y: 150_f32)
orbit_paint = G::TwoCircleGradient.new(-25, -25, 0, 0, 0, 115, [
  G::GradientStop.new(0, Garnet::Color.new(0.8_f32, 1_f32, 0.8_f32, 1_f32)),
  G::GradientStop.new(0.55, Garnet::Color.new(0.2_f32, 0.8_f32, 0.7_f32, 1_f32)),
  G::GradientStop.new(1, Garnet::Color.new(0.02_f32, 0.2_f32, 0.3_f32, 1_f32)),
])
orbit << C::Drawable.new(V::Shape.new(V::Path.circle(0, 0, 90), orbit_paint))
panel << orbit
ring = Garnet::Entity.new
ring_path = V::Path.build { |p| p.ellipse(140, 150, 108, 46, -0.35, 0, 2*::Math::PI); p.close }
ring << C::Drawable.new(V::StrokedShape.new(ring_path, Garnet::Color.new(0.8_f32, 0.95_f32, 1_f32, 0.75_f32),
  V::Stroke.new(width: 2.0, dashes: [8.0, 5.0], non_scaling: true)))
panel << ring
halo = Garnet::Entity.new
halo << C::Drawable.new(V::StrokedShape.new(ring_path, Garnet::Color.new(0.2_f32, 0.8_f32, 1_f32, 0.6_f32),
  V::Stroke.new(width: 4.0, cap: :round, dashes: [0.0, 12.0])))
halo << C::Effects.new(G::EffectChain.new([G::GaussianBlur.new(3).as(G::ImageEffect)]))
halo << C::Blend.new(:screen)
panel << halo
icon = Garnet::Entity.new
icon << S::Transform.new(x: 400_f32, y: 220_f32, scale_x: 1.5_f32, scale_y: 1.5_f32)
icon_document = Garnet::SVG::Document.parse(<<-SVG)
  <svg width="32" height="36" viewBox="0 -4 32 36">
    <defs>
      <linearGradient id="warm" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#ffe5aa"/><stop offset="1" stop-color="#f06080"/></linearGradient>
      <linearGradient id="fade" x2="0" y2="1"><stop stop-color="white"/><stop offset="1" stop-color="white" stop-opacity=".4"/></linearGradient>
      <pattern id="stripe" patternUnits="userSpaceOnUse" width="4" height="4"><rect width="2" height="4" fill="white"/></pattern>
      <filter id="soften"><feGaussianBlur stdDeviation=".5"/></filter>
      <mask id="soft" maskContentUnits="objectBoundingBox" mask-type="alpha"><rect width="1" height="1" fill="url(#fade)"/></mask>
      <symbol id="spark" viewBox="0 0 4 4"><path d="M2 0L2.6 1.4L4 2L2.6 2.6L2 4L1.4 2.6L0 2L1.4 1.4Z"/></symbol>
    </defs>
    <g filter="url(#soften)" mask="url(#soft)" fill="url(#warm)" stroke="url(#stripe)" stroke-width="1">
      <path d="M0 8C0-4 16-4 16 8S32 20 32 8L16 32Z"/>
      <svg x="20" y="1" width="10" height="8" viewBox="0 0 5 4"><circle cx="2" cy="2" r="3"/></svg>
      <use href="#spark" x="3" y="18" width="8" height="8"/>
    </g>
  </svg>
  SVG
icon << C::Picture.new(icon_document.drawing)
panel << icon
curve = V::Path.build { |p| p.move_to(30, 240); p.curve_to(130, 20, 350, 320, 450, 60) }
line = Garnet::Entity.new
line << C::Drawable.new(V::StrokedShape.new(curve, Garnet::Color::WHITE, V::Stroke.new(width: 7.0, cap: V::LineCap::Round, join: V::LineJoin::Round, dashes: [18.0, 9.0])))
panel << line
curve_measure = curve.measure(tolerance: 0.05)
traveller = Garnet::Entity.new
traveller << C::Drawable.new(V::Shape.new(V::Path.circle(0, 0, 6), Garnet::Color::WHITE))
panel << traveller

texture = G::Texture.new(G::Image.new(2, 2, Bytes[255, 100, 40, 255, 245, 205, 60, 255, 80, 130, 255, 255, 210, 80, 190, 255]))
mesh = G::Mesh.new(G::Stream(Float32).new([0_f32, 0_f32, 120_f32, 30_f32, 95_f32, 140_f32, -25_f32, 100_f32]), G::Stream(Float32).new([0_f32, 0_f32, 1_f32, 0_f32, 1_f32, 1_f32, 0_f32, 1_f32]), G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32]))
mesh_entity = Garnet::Entity.new
mesh_entity << S::Transform.new(x: 295_f32, y: 65_f32)
mesh_entity << C::MeshDrawable.new(mesh, G::Material.new(G::TextureRegion.new(texture)))
panel << mesh_entity
strip = Garnet::Entity.new
pattern_source = Garnet::Entity.new
pattern_source << C::Viewport.new(32, 16)
pattern_source << C::Sprite.new(G::TextureRegion.new(texture), width: 32_f32, height: 16_f32)
pattern_dot = Garnet::Entity.new
pattern_dot << C::Drawable.new(V::Shape.new(V::Path.circle(0, 0, 3), Garnet::Color::WHITE))
pattern_source << pattern_dot
strip << C::Pattern.new(pattern_source, V::Shape.new(V::Path.round_rect(30, 272, 420, 12, 6), Garnet::Color::WHITE),
  G::PatternMapping.new(32, 12, transform: G::PaintTransform.new(e: -30_f32, f: -272_f32), sampler: G::Sampler.new(:linear)))
panel << strip
mask = Garnet::Entity.new
mask << C::Drawable.new(V::Shape.new(V::Path.round_rect(0, 0, 480, 300, 30), Garnet::Color::WHITE))
panel << mask
panel << C::Mask.new(mask)

def run_gallery(host, renderer, root, mesh_entity, pattern_dot, line, traveller, curve_measure)
  scene = Garnet::Scene.new
  frames = 0
  limit = ENV["GARNET_EXAMPLE_FRAMES"]?.try(&.to_i)
  begin
    loop do
      {% if flag?(:composition_metal) || flag?(:composition_vulkan) %}
        break unless host.poll_events
      {% else %}
        host.poll_events
        break if host.closed?
      {% end %}
      width, height = host.framebuffer_size
      if width > 0 && height > 0
        mesh_entity << S::Transform.new(x: 295_f32, y: 65_f32, angle: ::Math.sin(frames*0.02).to_f32*0.15_f32)
        pattern_dot << S::Transform.new(x: 16_f32 + ::Math.sin(frames*0.04).to_f32*8_f32, y: 8_f32)
        distance = curve_measure.length*(0.5 + 0.5*::Math.sin(frames*0.02))
        point = curve_measure.sample(distance).not_nil!
        traveller << S::Transform.new(x: point.point[0].to_f32, y: point.point[1].to_f32)
        line << C::Drawable.new(V::StrokedShape.new(curve_measure.trim(0, distance), Garnet::Color::WHITE, V::Stroke.new(width: 7.0, cap: V::LineCap::Round, join: V::LineJoin::Round)))
        texture = renderer.render(scene.extract(root), G::RenderTarget.new(width, height))
        {% if flag?(:composition_metal) %}
          host.present(texture.to_gpu(renderer).handle.handle)
        {% elsif flag?(:composition_vulkan) %}
          host.present(texture)
        {% else %}
          renderer.present(texture, width, height)
          host.swap_buffers
        {% end %}
        renderer.collect
        frames += 1
      end
      break if limit && frames >= limit
      sleep (1.0/60).seconds
    end
  ensure
    renderer.close
  end
  puts "Presented #{frames} mixed-composition frames"
end

{% if flag?(:composition_metal) %}
  AppKit::MetalWindow.open(640, 440, "Garnet • mixed composition") do |host|
    run_gallery(host, Garnet::Metal::Renderer.new, root, mesh_entity, pattern_dot, line, traveller, curve_measure)
  end
{% elsif flag?(:composition_vulkan) %}
  Garnet::Platform::VulkanGLFWHost.open(640, 440, "Garnet • mixed composition") do |host|
    run_gallery(host, host.renderer, root, mesh_entity, pattern_dot, line, traveller, curve_measure)
  end
{% else %}
  Garnet::Platform::GLFWHost.open(640, 440, "Garnet • mixed composition") do |host|
    run_gallery(host, Garnet::OpenGL::Renderer.new, root, mesh_entity, pattern_dot, line, traveller, curve_measure)
  end
{% end %}
