# Streams new textures and meshes through a real renderer and reports GC heap
# and renderer cache size over time, with bdwgc collecting automatically and
# the renderer's `collect` running every 100 frames (as `auto_collect` would).
#
# Metal: build with -Dcomposition_metal; otherwise OpenGL in a hidden GLFW
# window. FRAMES (3000) and SIZE (texture edge, 64) are environment knobs.
#
# Regression check for renderer caches keyed by raw `object_id`, which kept
# every streamed resource alive (see `Garnet::Graphics.cache_key`).
require "garnet-graphics"
{% if flag?(:composition_metal) %}
  require "garnet-renderer-metal"
{% else %}
  require "garnet-renderer-gl"
  require "garnet-platform-glfw"
{% end %}

alias G = Garnet::Graphics

FRAMES = ENV.fetch("FRAMES", "3000").to_i
SIZE   = ENV.fetch("SIZE", "64").to_i

def frame(renderer, index : Int32) : Nil
  image = G::Image.new(SIZE, SIZE, Bytes.new(SIZE * SIZE * 4, (index % 251).to_u8))
  texture = G::Texture.new(image)
  points = G::Stream(Float32).new([0_f32, 0_f32, 1_f32, 0_f32, 0_f32, 1_f32, index.to_f32 * 0_f32 + 1_f32, 1_f32])
  mesh = G::Mesh.new(points, points, G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 1_u32, 3_u32, 2_u32]))
  drawing = G::Drawing.record do |canvas|
    canvas.draw_image(G::TextureRegion.new(texture), 16_f32, 16_f32)
    canvas.scale(16_f32, 16_f32)
    canvas.draw_mesh(mesh, G::Material.new(G::TextureRegion.new(texture)))
  end
  renderer.render(drawing, G::RenderTarget.new(16, 16), samples: 1)
end

def run(renderer) : Nil
  renderer.auto_collect_interval = nil
  puts "frame,heap_mb,cached_mb,cached_textures,cached_streams"
  step = ->(index : Int32) { frame(renderer, index); nil }
  FRAMES.times do |index|
    step.call(index)
    if (index + 1) % 100 == 0
      renderer.collect
      puts "#{index + 1},#{(GC.stats.heap_size / 1_048_576.0).round(1)},#{(renderer.cached_resource_bytes / 1_048_576.0).round(1)},#{renderer.cached_texture_count},#{renderer.cached_stream_count}"
    end
  end
end

{% if flag?(:composition_metal) %}
  renderer = Garnet::Metal::Renderer.new
  begin
    run(renderer)
  ensure
    renderer.close
  end
{% else %}
  Garnet::Platform::GLFWHost.open(64, 64, "cache growth", visible: false) do
    renderer = Garnet::OpenGL::Renderer.new
    begin
      run(renderer)
    ensure
      renderer.close
    end
  end
{% end %}
