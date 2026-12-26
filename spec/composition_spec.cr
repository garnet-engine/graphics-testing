require "spec"
require "file_utils"
require "random/secure"
require "garnet-vector"
require "garnet-vector-clipper"
require "garnet-scene"
require "garnet-svg"
require "garnet-text-harfbuzz"
require "garnet-text-layout"
require "garnet-animation"
require "garnet-lottie"
require "garnet-ui"
require "garnet-spine-scene"
require "garnet-effekseer"
require "harfbuzz/testing"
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

alias G = Garnet::Graphics
# Fragment programs generated from shaders/*.slang by `garnet shaders build`.
require "../src/garnet-graphics-testing/shaders/*"

private def sibling_fixture(shard : String, repo : String, relative : String) : String
  installed = File.join(__DIR__, "..", "lib", shard, relative)
  File.exists?(installed) ? installed : File.join(__DIR__, "..", "..", repo, relative)
end

alias V = Garnet::Vector
alias C = Garnet::Graphics::Components
alias S = Garnet::Scene::Components

alias StagedRenderAsset = G::Texture | G::Mesh3D

it "prepares and releases textured 2D and geometry-heavy 3D scenes within upload and cache budgets" do
  folder = File.join(Dir.tempdir, "garnet-gpu-assets-#{Random::Secure.hex(8)}")
  Dir.mkdir(folder)
  File.write(File.join(folder, "content"), "fixture")
  manifest = Garnet::Content::Manifest.new(["tile", "ground"].map { |id| Garnet::Content::Asset.new(id, "content") })
  loader = Garnet::Content::Loader.new(manifest, folder)
  with_renderer do |renderer|
    renderer.resident_cache_budget = 1_048_576_i64
    resources = Garnet::Content::ResidentSet(StagedRenderAsset).new(loader, upload_budget: 300_000_i64) do |id, sources|
      sources[id].open(&.gets_to_end).should eq("fixture")
      if id == "tile"
        texture = G::Texture.new(G::Image.new(256, 256, Bytes.new(256 * 256 * 4, 255_u8), color_space: :linear))
        Garnet::Content::Staged(StagedRenderAsset).new(262_144_i64, -> { renderer.prepare(texture); texture.as(StagedRenderAsset) })
      else
        points = [] of Float32
        triangles = [] of UInt32
        40.times do |y|
          40.times do |x|
            i = (points.size // 3).to_u32
            left, top = x / 40_f32, -y / 40_f32
            right, bottom = (x + 1) / 40_f32, -(y + 1) / 40_f32
            points.concat([left, top, 0_f32, left, bottom, 0_f32, right, top, 0_f32, right, bottom, 0_f32])
            triangles.concat([i, i + 1, i + 2, i + 2, i + 1, i + 3])
          end
        end
        mesh = G::Mesh3D.new(G::Stream(Float32).new(points), G::Stream(UInt32).new(triangles))
        Garnet::Content::Staged(StagedRenderAsset).new(mesh.upload_bytes, -> { renderer.prepare(mesh); mesh.as(StagedRenderAsset) })
      end
    end
    worst = 0.0
    begin
      4.times do
        leases = ["tile", "ground"].map { |id| resources.acquire(id) }
        deadline = Time.instant + 5.seconds
        until leases.all?(&.state.ready?)
          start = Time.instant
          resources.pump.should be <= 300_000_i64
          worst = {worst, (Time.instant - start).total_milliseconds}.max
          leases.each { |lease| lease.value if lease.state.failed? }
          raise "Asset preparation timed out" if Time.instant > deadline
          sleep 1.millisecond
        end
        texture = leases[0].value.as(G::Texture)
        mesh = leases[1].value.as(G::Mesh3D)
        target = G::RenderTarget.new(24, 24)
        drawing = G::Drawing.record { |canvas| canvas.draw_image(G::TextureRegion.new(texture), 24_f32, 24_f32) }
        pixel(renderer.readback(renderer.render(drawing, target, samples: 1)), 12, 12)[0].should eq(255_u8)
        matrix = Garnet::Math::Mat4
        ground = G::Draw3D.new(mesh, matrix.identity.translate(-1_f32, 1_f32, -2_f32).scale(2_f32, 2_f32, 1_f32),
          material: G::Material3D.new(unlit: true))
        frame = G::Frame3D.new([ground], matrix.orthographic(2_f32, 2_f32, 0.1_f32, 3_f32), target)
        pixel(renderer.readback(renderer.render(frame)), 12, 12)[0].should eq(255_u8)
        leases.each &.close
        resources.resident_bytes.should eq(0_i64)
        renderer.collect
        renderer.cached_resource_bytes.should be <= renderer.resident_cache_budget
      end
      puts "ASSET_PREPARE_4_CYCLES max_upload_ms=#{worst.round(2)} cache_bytes=#{renderer.cached_resource_bytes}" if ENV["GARNET_ASSET_PROFILE"]? == "1"
    ensure
      resources.close
    end
  end
ensure
  loader.try &.close
  FileUtils.rm_r(folder) if folder
end

it "keeps a scene animating through an atomic atlas reimport and an invalid replacement" do
  folder = File.join(Dir.tempdir, "garnet-atlas-reimport-#{Random::Secure.hex(8)}")
  Dir.mkdir(folder)
  page = File.join(folder, "page.rgba")
  old = Bytes[255, 0, 0, 255, 255, 255, 0, 255]
  revised = Bytes[0, 255, 0, 255, 0, 0, 255, 255]
  File.write(page, old)
  File.write(File.join(folder, "atlas"), "atlas metadata")
  manifest = Garnet::Content::Manifest.new([
    Garnet::Content::Asset.new("page", "page.rgba"),
    Garnet::Content::Asset.new("walk", "atlas", ["page"]),
    Garnet::Content::Asset.new("idle", "atlas", ["page"]),
  ])
  loader = Garnet::Content::Loader.new(manifest, folder)

  with_renderer do |renderer|
    resources = Garnet::Content::ResidentSet(G::SpriteAtlas).new(loader, upload_budget: 8_i64, resident_limit: 32_i64) do |_id, sources|
      pixels = Bytes.new(8)
      sources["page"].open { |io| io.read_fully(pixels) }
      atlas = G::SpriteAtlas.pack({
        "0" => G::Image.new(1, 1, pixels[0, 4], color_space: :linear),
        "1" => G::Image.new(1, 1, pixels[4, 4], color_space: :linear),
      }, width: 2, max_height: 1, padding: 0)
      Garnet::Content::Staged(G::SpriteAtlas).new(8_i64, -> { renderer.prepare(atlas.texture); atlas })
    end
    leases = [resources.acquire("walk"), resources.acquire("idle")]
    deadline = Time.instant + 5.seconds
    until leases.all?(&.state.ready?)
      resources.pump
      leases.each { |lease| lease.value if lease.state.failed? }
      raise "Initial atlas upload timed out" if Time.instant > deadline
      sleep 1.millisecond
    end

    root = Garnet::Entity.new
    sprites = [Garnet::Entity.new, Garnet::Entity.new]
    sprites.each_with_index do |sprite, index|
      sprite << S::Transform.new(x: index * 4_f32)
      root << sprite
    end
    scene = Garnet::Scene.new
    target = G::RenderTarget.new(8, 4)
    timeline = Garnet::Animation::Timeline.new(1.second, :loop)
    timeline.play
    timeline.seek(375.milliseconds)
    frame = ->(colors : Bytes) do
      next_time = timeline.time + 125.milliseconds
      timeline.advance(125.milliseconds)
      timeline.time.should eq(next_time == 1.second ? Time::Span.zero : next_time)
      timeline.playing?.should be_true
      cell = (timeline.time.total_milliseconds.to_i // 125) % 2
      sprites.zip(leases).each do |sprite, lease|
        sprite << C::Sprite.new(lease.value[cell.to_s], width: 4_f32, height: 4_f32)
      end
      image = renderer.readback(renderer.render(scene.extract(root), target, samples: 1))
      expected = colors[cell * 4, 4].to_a
      pixel(image, 1, 1).should eq(expected)
      pixel(image, 5, 1).should eq(expected)
    end
    frame.call(old)

    File.write("#{page}.new", revised)
    File.rename("#{page}.new", page)
    reimport = resources.reimport("page")
    partial_upload_frames = 0
    deadline = Time.instant + 5.seconds
    while reimport.state.pending?
      resources.pump.should be <= 8_i64
      frame.call(reimport.state.ready? ? revised : old)
      partial_upload_frames += 1 if resources.resident_bytes == 24_i64
      raise "Atlas reimport timed out" if Time.instant > deadline
      sleep 1.millisecond
    end
    raise reimport.error.not_nil! if reimport.state.failed?
    reimport.state.ready?.should be_true
    partial_upload_frames.should eq(1)
    frame.call(revised)

    File.write("#{page}.new", "bad")
    File.rename("#{page}.new", page)
    invalid = resources.reimport("page")
    deadline = Time.instant + 5.seconds
    while invalid.state.pending?
      resources.pump
      frame.call(revised)
      raise "Invalid atlas reimport timed out" if Time.instant > deadline
      sleep 1.millisecond
    end
    invalid.state.failed?.should be_true
    invalid.error.not_nil!.asset_id.should eq("walk")
    frame.call(revised)
  ensure
    resources.try &.close
  end
ensure
  loader.try &.close
  FileUtils.rm_r(folder) if folder
end

it "shades independent lights using distinct shadow maps in the same frame" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3.new(0_f32, 0_f32, 1_f32)
  mesh = G::Mesh3D::PLANE
  shadow_target = G::RenderTarget.new(31, 31)
  projection = m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32)
  plane = G::Draw3D.new(mesh, m.identity.translate(-1_f32, 1_f32, -3_f32).scale(2_f32, 2_f32, 1_f32))
  lights = [G::Light3D.directional(v, Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)),
            G::Light3D.directional(v, Garnet::Color.new(0_f32, 1_f32, 0_f32, 1_f32))]
  shadows = [-1_f32, 0_f32].map_with_index do |x, index|
    caster = G::Draw3D.new(mesh, m.identity.translate(x, 1_f32, -2_f32).scale(1_f32, 2_f32, 1_f32))
    G::BoundShadow3D.new(index, G::Shadow3D.new(projection, shadow_target, [caster], filtered: true))
  end
  frame = G::Frame3D.new([plane], projection, G::RenderTarget.new(32, 32),
    environment: G::Environment3D.new(Garnet::Color::BLACK, lights), shadows: shadows)
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(frame))
    pixel(image, 8, 16).should eq([0_u8, 255_u8, 0_u8, 255_u8])
    pixel(image, 24, 16).should eq([255_u8, 0_u8, 0_u8, 255_u8])
  end
end

it "samples a roughness-aware equirectangular reflection for metallic materials" do
  m = Garnet::Math::Mat4
  bytes = Bytes.new(32 * 16 * 4) do |index|
    pixel, channel = index.divmod(4)
    x, y = pixel % 32, pixel // 32
    channel == 3 || (channel == 0 && (6..9).includes?(x) && (6..9).includes?(y)) ? 255_u8 : 0_u8
  end
  map = G::Texture.new(G::Image.new(32, 16, bytes, color_space: :linear))
  environment = G::Environment3D.new(Garnet::Color::BLACK, specular_environment: G::SpecularEnvironment3D.new(map))
  target = G::RenderTarget.new(24, 24)
  values = [0.05_f32, 1_f32].map do |roughness|
    material = G::Material3D.new(physical: G::PhysicalMaterial3D.new(metallic: 1_f32, roughness: roughness))
    draw = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(-1_f32, 1_f32, -2_f32).scale(2_f32, 2_f32, 1_f32), material: material)
    frame = G::Frame3D.new([draw], m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32), target, environment: environment)
    value = 0_u8
    with_renderer { |renderer| value = pixel(renderer.readback(renderer.render(frame)), 12, 12)[0] }
    value
  end
  values[0].should be > 200_u8
  values[1].should be < 125_u8
end

it "preserves HDR through translucent 3D blending and tone maps before the HUD" do
  m = Garnet::Math::Mat4
  target = G::RenderTarget.new(24, 24, format: G::ColorFormat::RGBA16F)
  mesh = G::Mesh3D::PLANE
  back = G::Draw3D.new(mesh, m.identity.translate(-1_f32, 1_f32, -2_f32).scale(2_f32, 2_f32, 1_f32),
    material: G::Material3D.new(tint: Garnet::Color.new(4_f32, 1_f32, 0_f32, 1_f32), unlit: true))
  front = G::Draw3D.new(mesh, m.identity.translate(0_f32, 1_f32, -1_f32).scale(1_f32, 2_f32, 1_f32),
    material: G::Material3D.new(tint: Garnet::Color.new(0_f32, 0_f32, 0_f32, 0.5_f32), alpha: :blend, unlit: true))
  frame = G::Frame3D.new([back, front], m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32), target)
  with_renderer do |renderer|
    hdr = renderer.render(frame)
    hdr.resource.info.format.hdr?.should be_true
    hud = G::Drawing.record { |canvas| canvas.draw_image(G::TextureRegion.new(G::Drawing.white), 4_f32, 4_f32) }
    display = renderer.render(G::ToneMap.new(exposure: 0.25_f32).drawing(hdr, overlay: hud), G::RenderTarget.new(24, 24), samples: 1)
    image = renderer.readback(display)
    pixel(image, 6, 12)[0].to_i.should be_close(128, 1)
    pixel(image, 18, 12)[0].to_i.should be_close(85, 1)
    pixel(image, 1, 1)[0].should eq(255)
  end
end

it "extracts bright HDR regions into multi-mip bloom halos without bleeding dim regions" do
  m = Garnet::Math::Mat4
  target = G::RenderTarget.new(64, 64, format: G::ColorFormat::RGBA16F)
  sdr = G::RenderTarget.new(64, 64)
  mesh = G::Mesh3D::PLANE
  # Bright HDR patch on the left (luminance ~8.0, well above threshold 1.0)
  bright = G::Draw3D.new(mesh, m.identity.translate(-0.75_f32, 0.25_f32, -2_f32).scale(0.35_f32, 0.5_f32, 1_f32),
    material: G::Material3D.new(tint: Garnet::Color.new(8_f32, 8_f32, 8_f32, 1_f32), unlit: true))
  # Dim patch on the right (luminance ~0.35, below threshold - knee)
  dim = G::Draw3D.new(mesh, m.identity.translate(0.4_f32, 0.25_f32, -2_f32).scale(0.35_f32, 0.5_f32, 1_f32),
    material: G::Material3D.new(tint: Garnet::Color.new(0.35_f32, 0.35_f32, 0.35_f32, 1_f32), unlit: true))
  ortho = m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32)
  frame = G::Frame3D.new([bright, dim], ortho, target, Garnet::Color::BLACK)
  dim_only_frame = G::Frame3D.new([dim], ortho, target, Garnet::Color::BLACK)
  bloom = G::Bloom.new(threshold: 1_f32, knee: 0.2_f32, intensity: 1_f32, levels: 4, radius: 1.5_f32)
  tonemap = G::ToneMap.new(exposure: 1_f32)
  with_renderer do |renderer|
    hdr = renderer.render(frame)
    # 1) HDR -> HDR bloom -> ToneMap
    bloomed_hdr = renderer.render(bloom.drawing(hdr), target, samples: 1)
    bloomed_hdr.resource.info.format.hdr?.should be_true
    display = renderer.render(tonemap.drawing(bloomed_hdr), sdr, samples: 1)
    image = renderer.readback(display)
    # Just outside the bright patch (patch spans ~x=8..19): strong near halo at x=22, softer wide halo at x=41
    pixel(image, 22, 32)[0].should be > 40_u8
    pixel(image, 22, 32)[0].should be > pixel(image, 41, 32)[0]
    # Multi-mip bloom (levels: 4) reaches further than single-mip bloom (levels: 1)
    tight = G::Bloom.new(threshold: 1_f32, knee: 0.2_f32, intensity: 1_f32, levels: 1, radius: 1.5_f32)
    tight_img = renderer.readback(renderer.render(tight.drawing(hdr, tone_map: tonemap), sdr, samples: 1))
    pixel(image, 41, 32)[0].should be > pixel(tight_img, 41, 32)[0]

    # 2) Dim-only scene below threshold produces zero bloom bleed
    dim_hdr = renderer.render(dim_only_frame)
    dim_bloomed = renderer.readback(renderer.render(bloom.drawing(dim_hdr, tone_map: tonemap), sdr, samples: 1))
    pixel(dim_bloomed, 41, 32)[0].should eq(0_u8)

    # 3) Direct HDR -> bloom + tone_map -> SDR target in one EffectChain matches HDR->HDR->ToneMap
    combined = renderer.render(bloom.drawing(hdr, tone_map: tonemap), sdr, samples: 1)
    combined_img = renderer.readback(combined)
    pixel(combined_img, 22, 32)[0].to_i.should be_close(pixel(image, 22, 32)[0].to_i, 2)
    pixel(combined_img, 41, 32)[0].to_i.should be_close(pixel(image, 41, 32)[0].to_i, 2)

    # 4) Zero intensity produces no halo
    no_bloom = G::Bloom.new(threshold: 1_f32, knee: 0.2_f32, intensity: 0_f32, levels: 4)
    plain = renderer.readback(renderer.render(no_bloom.drawing(hdr, tone_map: tonemap), sdr, samples: 1))
    pixel(plain, 22, 32)[0].should eq(0_u8)

    # 5) SDR Bloom inside EffectChain on a 2D Drawing
    sdr_drawing = G::Drawing.record do |canvas|
      canvas.effects(G::EffectChain.new([G::Bloom.new(threshold: 0.5_f32, knee: 0.1_f32, intensity: 1_f32, levels: 3).as(G::ImageEffect)])) do
        canvas.save do
          canvas.scale(64_f32, 64_f32)
          canvas.draw_mesh(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(G::Drawing.white), tint: Garnet::Color::BLACK))
        end
        canvas.save do
          canvas.translate(28_f32, 28_f32)
          canvas.scale(8_f32, 8_f32)
          canvas.draw_mesh(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(G::Drawing.white), tint: Garnet::Color::WHITE))
        end
      end
    end
    sdr_out = renderer.readback(renderer.render(sdr_drawing, sdr, samples: 1))
    pixel(sdr_out, 32, 32)[0].should eq(255_u8)
    pixel(sdr_out, 37, 32)[0].should be > 15_u8
    pixel(sdr_out, 39, 32)[0].should be > 5_u8
    pixel(sdr_out, 37, 32)[0].should be > pixel(sdr_out, 39, 32)[0]
  end
end

it "applies depth-buffer bokeh DepthOfField without foreground bleed" do
  m = Garnet::Math::Mat4
  target = G::RenderTarget.new(64, 64)
  camera = m.perspective((Math::PI / 2).to_f32, 1_f32, 0.5_f32, 50_f32)
  # Far background wall at z = -20: blue up to x=44 (world x=+7.5), black to the right
  far_left = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(-22_f32, 22_f32, -20_f32).scale(29.5_f32, 44_f32, 1_f32),
    material: G::Material3D.new(tint: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32), unlit: true))
  far_right = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(7.5_f32, 22_f32, -20_f32).scale(22_f32, 44_f32, 1_f32),
    material: G::Material3D.new(tint: Garnet::Color::BLACK, unlit: true))
  # In-focus tall red pillar at z = -5 (at z=-5, fov=90, screen x in [-5, 5]; pillar x in [-3.125, -0.625] -> pixels ~12..28)
  pillar = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(-3.125_f32, 5_f32, -5_f32).scale(2.5_f32, 10_f32, 1_f32),
    material: G::Material3D.new(tint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), unlit: true))
  frame = G::Frame3D.new([far_left, far_right, pillar], camera, target, Garnet::Color::BLACK)
  with_renderer do |renderer|
    color = renderer.render(frame)
    depth = renderer.render(frame.depth_frame)
    sharp = renderer.readback(color)
    # Sanity check sharp geometry positions
    pixel(sharp, 26, 32)[0].should eq(255_u8) # inside red pillar
    pixel(sharp, 29, 32)[2].should eq(255_u8) # blue far wall right of pillar
    pixel(sharp, 46, 32)[2].should eq(0_u8)   # black far wall right of seam

    dof = G::DepthOfField.new(depth, focus_distance: 5_f32, focus_range: 3_f32, near: 0.5_f32, far: 50_f32,
      near_radius: 6_f32, far_radius: 6_f32)
    blurred = renderer.readback(renderer.render(dof.drawing(color), target, samples: 1))
    # 1) Far background edge at x=44 blurs into x=46
    pixel(blurred, 46, 32)[2].should be > 35_u8
    # 2) Sharp in-focus pillar stays crisp right up to its edge (no far-background bleed)
    pixel(blurred, 27, 32)[0].should be > 245_u8
    pixel(blurred, 27, 32)[2].should be < 5_u8
    # 3) Far background just outside the sharp pillar has zero red foreground bleed
    pixel(blurred, 29, 32)[0].should be < 10_u8
    pixel(blurred, 29, 32)[2].should be > 240_u8

    # 4) Near-field defocused green foreground (z = -1.5) softly bleeds over in-focus black midground (z = -5)
    mid_wall = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(-6_f32, 6_f32, -5_f32).scale(12_f32, 12_f32, 1_f32),
      material: G::Material3D.new(tint: Garnet::Color::BLACK, unlit: true))
    # At z=-1.5, fov=90, screen x in [-1.5, 1.5]; left half x in [-1.5, 0.0] -> pixels 0..32
    near_fg = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(-1.5_f32, 1.5_f32, -1.5_f32).scale(1.5_f32, 3_f32, 1_f32),
      material: G::Material3D.new(tint: Garnet::Color.new(0_f32, 1_f32, 0_f32, 1_f32), unlit: true))
    near_frame = G::Frame3D.new([mid_wall, near_fg], camera, target, Garnet::Color::BLACK)
    near_color = renderer.render(near_frame)
    near_depth = renderer.render(near_frame.depth_frame)
    near_dof = G::DepthOfField.new(near_depth, focus_distance: 5_f32, focus_range: 2_f32, near: 0.5_f32, far: 50_f32,
      near_radius: 6_f32, far_radius: 6_f32)
    near_out = renderer.readback(renderer.render(near_dof.drawing(near_color), target, samples: 1))
    # 2px onto the sharp black midground right of the blurry near green edge: green bokeh bleeds over
    pixel(near_out, 34, 32)[1].should be > 25_u8
  end
end

it "darkens concave 3D corners with depth-driven SSAO without darkening open planes" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  stream = G::Stream(Float32)
  quad = ->(points : Array(Float32)) { G::Mesh3D.new(stream.new(points), G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32])) }
  white = G::Material3D.new(unlit: true)
  target = G::RenderTarget.new(96, 96)
  eye = v.new(0_f32, 1.5_f32, 1_f32)
  camera = m.perspective((Math::PI / 3).to_f32, 1_f32, 0.2_f32, 30_f32) *
           m.look_at(eye, v.new(0_f32, -0.5_f32, -4_f32), v.new(0_f32, 1_f32, 0_f32))
  # Horizontal floor at y = -1, z in [-4, 2]
  floor_mesh = quad.call([-8_f32, -1_f32, -4_f32, 8_f32, -1_f32, -4_f32, 8_f32, -1_f32, 2_f32, -8_f32, -1_f32, 2_f32])
  # Vertical back wall at z = -4, y in [-1, 5]
  wall_mesh = quad.call([-8_f32, -1_f32, -4_f32, 8_f32, -1_f32, -4_f32, 8_f32, 5_f32, -4_f32, -8_f32, 5_f32, -4_f32])
  draws = [G::Draw3D.new(floor_mesh, material: white), G::Draw3D.new(wall_mesh, material: white)]
  ssao = G::SSAO3D.new(radius: 1.5_f32, intensity: 1.1_f32, bias: 0.03_f32, samples: 12)
  with_renderer do |renderer|
    # Without SSAO: uniform pure white across floor and wall
    plain = renderer.readback(renderer.render(G::Frame3D.new(draws, camera, target, Garnet::Color::BLACK, eye: eye)))
    # With SSAO: concave crease between floor and wall darkens while open flat regions stay bright
    occluded = renderer.readback(renderer.render(G::Frame3D.new(draws, camera, target, Garnet::Color::BLACK, eye: eye, ssao: ssao)))
    # Sample along center column x=48: find minimum brightness near the crease vs high on the open wall (y=12)
    min_crease = (35..70).min_of { |y| pixel(occluded, 48, y)[0] }
    open_wall = pixel(occluded, 48, 12)[0]
    pixel(plain, 48, 52)[0].should eq(255_u8)
    min_crease.should be < 210_u8
    open_wall.should be > 245_u8
    (open_wall.to_i - min_crease.to_i).should be > 35

    # Open flat wall alone has no false self-occlusion
    flat_only = renderer.readback(renderer.render(G::Frame3D.new([G::Draw3D.new(wall_mesh, material: white)],
      camera, target, Garnet::Color::BLACK, eye: eye, ssao: ssao)))
    pixel(flat_only, 48, 30)[0].should be >= 250_u8

    # Works combined with Edges3D and on HDR targets
    hdr_target = G::RenderTarget.new(96, 96, format: G::ColorFormat::RGBA16F)
    edges = G::Edges3D.new(contour_pixels: 1, crease_pixels: 1, crease_angle: 45)
    hdr_frame = G::Frame3D.new(draws, camera, hdr_target, Garnet::Color::BLACK, eye: eye, ssao: ssao, edges: edges)
    hdr_tex = renderer.render(hdr_frame)
    hdr_tex.resource.info.format.hdr?.should be_true
    mapped = renderer.readback(renderer.render(G::ToneMap.new(exposure: 1_f32).drawing(hdr_tex), target, samples: 1))
    mapped_crease = (35..70).min_of { |y| pixel(mapped, 48, y)[0] }
    mapped_open = pixel(mapped, 48, 12)[0]
    mapped_crease.should be < mapped_open
  end
end

it "clips 3D geometry against ClipPlane3D and renders mirrored planar reflections" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  target = G::RenderTarget.new(64, 64)
  camera = m.orthographic(4_f32, 4_f32, 0.1_f32, 20_f32)
  # Single-sided (CCW) red quad above y=0 (y in [0, 2]) and blue quad below y=0 (y in [-2, 0])
  stream = G::Stream(Float32)
  ccw_quad = ->(y0 : Float32, y1 : Float32) do
    G::Mesh3D.new(
      stream.new([-1_f32, y0, -4_f32, 1_f32, y0, -4_f32, 1_f32, y1, -4_f32, -1_f32, y1, -4_f32]),
      G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32]),
      uvs: stream.new([0_f32, 1_f32, 1_f32, 1_f32, 1_f32, 0_f32, 0_f32, 0_f32]))
  end
  red_mat = G::Material3D.new(tint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), unlit: true, double_sided: false)
  blue_mat = G::Material3D.new(tint: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32), unlit: true, double_sided: false)
  pillar = G::Draw3D.new(ccw_quad.call(-2_f32, 2_f32), material: red_mat)
  above_draw = G::Draw3D.new(ccw_quad.call(0.1_f32, 1.8_f32), material: red_mat)
  below_draw = G::Draw3D.new(ccw_quad.call(-1.8_f32, -0.1_f32), material: blue_mat)
  plane = G::ClipPlane3D.above_y(0_f32)

  with_renderer do |renderer|
    # 1) Clip plane discards fragments with y < 0
    clipped_frame = G::Frame3D.new([pillar], camera, target, Garnet::Color::BLACK, clip_plane: plane)
    clipped = renderer.readback(renderer.render(clipped_frame))
    pixel(clipped, 32, 16)[0].should eq(255_u8) # top half (y > 0) kept
    pixel(clipped, 32, 48)[0].should eq(0_u8)   # bottom half (y < 0) clipped

    # 2) Frame3D#reflection mirrors y >= 0, clips y < 0, and preserves single-sided front faces
    scene_frame = G::Frame3D.new([above_draw, below_draw], camera, target, Garnet::Color::BLACK, eye: v.new(0_f32, 1_f32, 0_f32))
    refl_tex = renderer.render(scene_frame.reflection(plane))
    refl = renderer.readback(refl_tex)
    # Red quad (originally y > 0) appears mirrored into the bottom half (y = 48)
    pixel(refl, 32, 48)[0].should eq(255_u8)
    pixel(refl, 32, 48)[2].should eq(0_u8)
    # Underwater blue quad (y < 0) is clipped and does not appear in the top half (y = 16)
    pixel(refl, 32, 16)[0].should eq(0_u8)
    pixel(refl, 32, 16)[2].should eq(0_u8)

    # 3) Reflection texture can be sampled on a 3D water quad
    water = G::Draw3D.new(ccw_quad.call(-2_f32, 2_f32),
      material: G::Material3D.new(texture: refl_tex, unlit: true))
    water_img = renderer.readback(renderer.render(G::Frame3D.new([water], camera, target, Garnet::Color::BLACK)))
    pixel(water_img, 32, 48)[0].should eq(255_u8)
    pixel(water_img, 32, 16)[2].should eq(0_u8)
  end
end

it "binds opaque scene depth for soft-feathered blended draws and custom Fragment3D shaders" do
  m = Garnet::Math::Mat4
  stream = G::Stream(Float32)
  target = G::RenderTarget.new(64, 64)
  camera = m.orthographic(4_f32, 4_f32, 0.1_f32, 20_f32)
  # Sloped opaque blue ramp: left (x=-2) at z=-2, right (x=+2) at z=-8
  ramp_mesh = G::Mesh3D.new(
    stream.new([-2_f32, -2_f32, -2_f32, 2_f32, -2_f32, -8_f32, 2_f32, 2_f32, -8_f32, -2_f32, 2_f32, -2_f32]),
    G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32]))
  ramp = G::Draw3D.new(ramp_mesh, material: G::Material3D.new(tint: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32), unlit: true))
  # Flat blended red quad at z=-3: intersects the ramp at x=-1.333 (pixel x ~= 11); depth delta grows rightward
  quad_mesh = G::Mesh3D.new(
    stream.new([-2_f32, -2_f32, -3_f32, 2_f32, -2_f32, -3_f32, 2_f32, 2_f32, -3_f32, -2_f32, 2_f32, -3_f32]),
    G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32]))

  hard_mat = G::Material3D.new(tint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), alpha: :blend, unlit: true)
  soft_mat = G::Material3D.new(tint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), alpha: :blend, unlit: true, soft_depth: 2_f32)

  custom_program = G::Fragment3D.new(CompositionShaders::SoftFade::SOFT_FADE_FRAGMENT, CompositionShaders::SoftFade::SoftFadeParameters)
  fade = CompositionShaders::SoftFade::SoftFadeParameters.new
  fade.color = StaticArray[0_f32, 1_f32, 0_f32]
  fade.fade_distance = 2_f32
  custom_mat = G::Material3D.new(alpha: :blend, program: custom_program,
    parameters: G::ShaderParameters.new(fade), reads_scene_depth: true)

  with_renderer do |renderer|
    # 1) Built-in soft_depth feathers smoothly near intersection (x=13) vs hard seam
    hard_img = renderer.readback(renderer.render(G::Frame3D.new([ramp, G::Draw3D.new(quad_mesh, material: hard_mat)], camera, target, Garnet::Color::BLACK)))
    soft_img = renderer.readback(renderer.render(G::Frame3D.new([ramp, G::Draw3D.new(quad_mesh, material: soft_mat)], camera, target, Garnet::Color::BLACK)))
    # At x=13 (just past intersection x=11, depth delta ~0.28): hard is full red (255), soft is heavily feathered (< 60)
    pixel(hard_img, 13, 32)[0].should eq(255_u8)
    pixel(soft_img, 13, 32)[0].should be < 60_u8
    pixel(soft_img, 13, 32)[2].should be > 190_u8
    # At x=24 (depth delta ~1.3): partial feathering
    pixel(soft_img, 24, 32)[0].should be > pixel(soft_img, 13, 32)[0]
    pixel(soft_img, 24, 32)[0].should be < 245_u8
    # At x=54 (depth delta ~4.1 > 2.0): full opacity
    pixel(soft_img, 54, 32)[0].should eq(255_u8)

    # 2) Custom Fragment3D shader sampling scene depth via reads_scene_depth: true
    custom_img = renderer.readback(renderer.render(G::Frame3D.new([ramp, G::Draw3D.new(quad_mesh, material: custom_mat)], camera, target, Garnet::Color::BLACK)))
    pixel(custom_img, 13, 32)[1].should be < 60_u8
    pixel(custom_img, 24, 32)[1].should be > pixel(custom_img, 13, 32)[1]
    pixel(custom_img, 54, 32)[1].should eq(255_u8)
  end
end

it "lights only the cone of a spot source in a perspective view" do
  matrix = Garnet::Math::Mat4
  vector = Garnet::Math::Vec3
  mesh = G::Mesh3D::PLANE
  material = G::Material3D.new(physical: G::PhysicalMaterial3D.new(roughness: 0.9_f32))
  draw = G::Draw3D.new(mesh, matrix.identity.translate(-2_f32, 2_f32, -3_f32).scale(4_f32, 4_f32, 1_f32), material: material)
  light = G::Light3D.spot(vector.new(0_f32, 0_f32, -1_f32), vector.new(0_f32, 0_f32, -1_f32),
    7_f32, inner: 0.2_f32, outer: 0.42_f32, intensity: 1.8_f32)
  view = matrix.perspective(1.0_f32, 1_f32, 0.1_f32, 30_f32)
  frame = G::Frame3D.new([draw], view, G::RenderTarget.new(32, 32),
    environment: G::Environment3D.new(Garnet::Color::BLACK, [light]))
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(frame))
    pixel(image, 16, 16)[0].should be > 55
    pixel(image, 2, 16)[0].should eq(0)
  end
end

it "renders a depth-tested textured cutout with a translucent draw above it" do
  matrix = Garnet::Math::Mat4
  stream = G::Stream(Float32)
  mesh = G::Mesh3D.new(stream.new([-1_f32, -1_f32, 0_f32, 1_f32, -1_f32, 0_f32, 1_f32, 1_f32, 0_f32, -1_f32, 1_f32, 0_f32]),
    G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32]),
    uvs: stream.new([0_f32, 1_f32, 1_f32, 1_f32, 1_f32, 0_f32, 0_f32, 0_f32]))
  texture = G::Texture.new(G::Image.new(2, 1, Bytes[255, 0, 0, 0, 255, 0, 0, 255], color_space: G::ColorSpace::Linear))
  materials = [
    G::Material3D.new(texture: texture, unlit: true, alpha: :cutout, double_sided: false),
    G::Material3D.new(tint: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32), unlit: true),
    G::Material3D.new(tint: Garnet::Color.new(0_f32, 1_f32, 0_f32, 0.5_f32), unlit: true, alpha: :blend),
  ]
  draws = materials.zip([-2_f32, -3_f32, -1_f32]).map do |material, z|
    G::Draw3D.new(mesh, matrix.identity.translate(0_f32, 0_f32, z), material: material)
  end
  target = G::RenderTarget.new(32, 32)
  frame = G::Frame3D.new(draws, matrix.orthographic(4_f32, 4_f32, 0.1_f32, 10_f32), target)
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(frame))
    [{12, [0, 128, 128, 255]}, {20, [128, 128, 0, 255]}].each do |x, expected|
      pixel(image, x, 16).zip(expected).each { |actual, channel| actual.to_i.should be_close(channel, 1) }
    end
  end
end

it "draws screen-space outline shells a constant pixel width at any distance, instanced and skinned" do
  matrix = Garnet::Math::Mat4
  stream = G::Stream(Float32)
  # A camera-facing square whose corner normals point out along its
  # diagonals. Their length (sqrt 2) scales the width, so each edge moves out
  # by exactly the outline width.
  corners = [-1_f32, -1_f32, 0_f32, 1_f32, -1_f32, 0_f32, 1_f32, 1_f32, 0_f32, -1_f32, 1_f32, 0_f32]
  square = G::Mesh3D.new(stream.new(corners), G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32]),
    normals: stream.new(corners))
  red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
  plain = G::Material3D.new(tint: red, unlit: true)
  shell = G::Material3D.new(tint: red, unlit: true, outline_pixels: 2)
  binding = G::SkinBinding3D.new(Array(UInt32).new(16, 0_u32), Array(Float32).new(16) { |i| i % 4 == 0 ? 1_f32 : 0_f32 })
  target = G::RenderTarget.new(160, 80)
  camera = matrix.perspective((Math::PI / 2).to_f32, 2_f32, 0.1_f32, 50_f32)
  width = ->(image : G::Image, x0 : Int32, x1 : Int32) { (x0...x1).count { |x| pixel(image, x, 40)[0] > 128 } }
  with_renderer do |renderer|
    # Near, far, an instanced pair (left and right) and a skinned square.
    cases = [{-3_f32, false}, {-12_f32, false}, {-6_f32, true}]
    cases.each do |z, pair|
      offsets = pair ? [-4_f32, 4_f32] : [0_f32]
      images = {plain, shell}.map do |material|
        draws = offsets.map { |x| G::Draw3D.new(square, matrix.identity.translate(x * -z / 6, 0_f32, z), material: material) }
        frame = G::Frame3D.new(draws, camera, target, outline_scale: 1.5)
        renderer.readback(renderer.render(frame))
      end
      spans = pair ? [{0, 80}, {80, 160}] : [{0, 160}]
      spans.each do |x0, x1|
        grown = width.call(images[1], x0, x1) - width.call(images[0], x0, x1)
        grown.should be_close(6, 1) # 2 pixels times the frame's outline scale, on each side
      end
    end
    pose = G::SkinPose3D.new(binding, [matrix.identity])
    images = {plain, shell}.map do |material|
      draw = G::Draw3D.new(square, matrix.identity.translate(0_f32, 0_f32, -5_f32), material: material, skin: pose)
      renderer.readback(renderer.render(G::Frame3D.new([draw], camera, target)))
    end
    (width.call(images[1], 0, 160) - width.call(images[0], 0, 160)).should be_close(4, 1)
    # Past its fade distance a shell thins like a world-space line: half as
    # wide at twice the distance.
    fading = G::Material3D.new(tint: red, unlit: true, outline_pixels: 4, outline_distance: 6)
    images = {plain, fading}.map do |material|
      draw = G::Draw3D.new(square, matrix.identity.translate(0_f32, 0_f32, -12_f32), material: material)
      renderer.readback(renderer.render(G::Frame3D.new([draw], camera, target)))
    end
    (width.call(images[1], 0, 160) - width.call(images[0], 0, 160)).should be_close(4, 1)
  end
end

it "draws constant-width crease and far-side contour lines from depth, under outline shells" do
  matrix = Garnet::Math::Mat4
  stream = G::Stream(Float32)
  quad = ->(points : Array(Float32)) { G::Mesh3D.new(stream.new(points), G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32])) }
  white = G::Material3D.new(unlit: true)
  target = G::RenderTarget.new(160, 80)
  camera = matrix.perspective((Math::PI / 2).to_f32, 2_f32, 0.1_f32, 50_f32)
  edges = G::Edges3D.new(contour_pixels: 2, crease_pixels: 2, crease_angle: 40)
  grey = Garnet::Color.new(0.5_f32, 0.5_f32, 0.5_f32, 1_f32)
  dark = ->(image : G::Image, x0 : Int32, x1 : Int32) { (x0...x1).count { |x| pixel(image, x, 40)[0] < 60 } }
  with_renderer do |renderer|
    render = ->(draws : Array(G::Draw3D)) do
      renderer.readback(renderer.render(G::Frame3D.new(draws, camera, target, grey, edges: edges)))
    end
    # A ridge folded 90 degrees toward the camera: one line down the fold,
    # none across either flat face.
    ridge = [quad.call([-3_f32, -2_f32, -6_f32, 0_f32, -2_f32, -3_f32, 0_f32, 2_f32, -3_f32, -3_f32, 2_f32, -6_f32]),
             quad.call([0_f32, -2_f32, -3_f32, 3_f32, -2_f32, -6_f32, 3_f32, 2_f32, -6_f32, 0_f32, 2_f32, -3_f32])]
    image = render.call(ridge.map { |mesh| G::Draw3D.new(mesh, material: white) })
    dark.call(image, 74, 86).should be_close(2, 1)
    dark.call(image, 64, 74).should eq(0)
    dark.call(image, 86, 96).should eq(0)
    # A square over a far wall, near and far: a contour on the wall side only,
    # the same width at both distances.
    wall = G::Draw3D.new(quad.call([-60_f32, -30_f32, -20_f32, 60_f32, -30_f32, -20_f32, 60_f32, 30_f32, -20_f32, -60_f32, 30_f32, -20_f32]), material: white)
    square = quad.call([-1_f32, -1_f32, 0_f32, 1_f32, -1_f32, 0_f32, 1_f32, 1_f32, 0_f32, -1_f32, 1_f32, 0_f32])
    {-3_f32, -10_f32}.each do |z|
      image = render.call([wall, G::Draw3D.new(square, matrix.identity.translate(0_f32, 0_f32, z), material: white)])
      half = (80 / (-z * 2)).to_i
      dark.call(image, 0, 160).should be_close(4, 1)
      dark.call(image, 80 - half + 2, 80 + half - 2).should eq(0)
    end
    # Outline shells draw after the lines, so a shell over a line keeps its own colour.
    red = G::Material3D.new(tint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), unlit: true, outline_pixels: 3)
    corners = [-1_f32, -1_f32, 0_f32, -1_f32, 1_f32, 0_f32, 1_f32, 1_f32, 0_f32, 1_f32, -1_f32, 0_f32]
    shell = G::Mesh3D.new(stream.new(corners), G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32]), normals: stream.new(corners))
    at = matrix.identity.translate(0_f32, 0_f32, -3_f32)
    behind = matrix.identity.translate(0_f32, 0_f32, -3.02_f32)
    image = render.call([wall, G::Draw3D.new(square, at, material: white), G::Draw3D.new(shell, behind, material: red)])
    edge = 80 + 80 // 6
    pixel(image, edge + 1, 40)[0].should be > 200
    pixel(image, edge + 1, 40)[1].should be < 60
  end
end

it "renders a 2D canvas onto a 3D plane and composites the camera view back into 2D" do
  matrix = Garnet::Math::Mat4
  target = G::RenderTarget.new(24, 24)
  painted = G::Drawing.record do |canvas|
    canvas.save do
      canvas.scale(24_f32, 12_f32)
      canvas.draw_mesh(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(G::Drawing.white),
        tint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)))
    end
  end
  plane = G::Draw3D.new(G::Mesh3D::PLANE, matrix.identity.translate(-1_f32, 1_f32, -1_f32).scale(2_f32, 2_f32, 1_f32),
    material: G::Material3D.new(unlit: true, alpha: :cutout), surface: G::Surface3D.new(painted, target))
  frame = G::Frame3D.new([plane], matrix.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32), target)
  placement = matrix.identity.translate(2_f32, 4_f32).scale(24_f32, 24_f32)
  outer = G::Drawing.new([G::View3DOp.new(frame, G::Drawing::QUAD, placement).as(G::DrawingOp)])
  with_renderer do |renderer|
    renderer.render(frame)
    renderer.transient_active_bytes.should eq(0)
    image = renderer.readback(renderer.render(outer, G::RenderTarget.new(32, 32), samples: 1))
    pixel(image, 12, 9).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 12, 22).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(image, 1, 1).should eq([0_u8, 0_u8, 0_u8, 0_u8])
  end
end

it "uses explicit frame lighting for a lit material while preserving unlit color" do
  matrix = Garnet::Math::Mat4
  mesh = G::Mesh3D::PLANE
  half = matrix.identity.translate(-1_f32, 1_f32, -1_f32).scale(1_f32, 2_f32, 1_f32)
  draws = [
    G::Draw3D.new(mesh, half, material: G::Material3D.new),
    G::Draw3D.new(mesh, half.translate(1_f32, 0_f32, 0_f32), material: G::Material3D.new(unlit: true)),
  ]
  target = G::RenderTarget.new(24, 24)
  projection = matrix.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32)
  environment = G::Environment3D.new(ambient: Garnet::Color.new(0.25_f32, 0_f32, 0.5_f32, 1_f32), lights: [] of G::Light3D)
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(G::Frame3D.new(draws, projection, target, environment: environment)))
    pixel(image, 6, 12).should eq([64_u8, 0_u8, 128_u8, 255_u8])
    pixel(image, 18, 12).should eq([255_u8, 255_u8, 255_u8, 255_u8])
  end
end

it "casts a directional shadow from geometry that is outside the camera crop" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  mesh = G::Mesh3D::PLANE
  floor = G::Draw3D.new(mesh, m.identity.translate(-1_f32, 1_f32, -3_f32).scale(2_f32, 2_f32, 1_f32))
  caster = G::Draw3D.new(mesh, m.identity.translate(0.8_f32, 0.25_f32, -2_f32).scale(0.4_f32, 0.5_f32, 1_f32))
  depth = m.orthographic(6_f32, 6_f32, 0.1_f32, 20_f32) * m.look_at(v.new(4_f32, 0_f32, 1_f32), v.new(0_f32, 0_f32, -3_f32))
  settings = G::Shadow3D.new(depth, G::RenderTarget.new(128, 128), [caster])
  environment = G::Environment3D.new(ambient: Garnet::Color.new(0.1_f32, 0.1_f32, 0.1_f32, 1_f32),
    lights: [G::Light3D.directional(v.new(1_f32, 0_f32, 1_f32))])
  frame = G::Frame3D.new([floor], m.orthographic(1.4_f32, 1.4_f32, 0.1_f32, 10_f32), G::RenderTarget.new(64, 64),
    environment: environment, shadow: settings)
  softened = G::Shadow3D.new(depth, settings.target, [caster], filtered: true)
  soft_frame = G::Frame3D.new([floor], frame.view_projection, frame.target, environment: environment, shadow: softened)
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(frame))
    pixel(image, 32, 32)[0].should be < 80
    pixel(image, 32, 8)[0].should be > 160
    soft_image = renderer.readback(renderer.render(soft_frame))
    low, high = pixel(image, 32, 32)[0], pixel(image, 32, 8)[0]
    (8..32).any? { |y| low < pixel(soft_image, 32, y)[0] < high }.should be_true
  end
end

it "casts a point-light shadow using the face that contains the receiver" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  floor = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(-1_f32, 1_f32, -3_f32).scale(2_f32, 2_f32, 1_f32))
  caster = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(0.8_f32, 0.25_f32, -2_f32).scale(0.4_f32, 0.5_f32, 1_f32))
  position = v.new(3_f32, 0_f32, 0_f32)
  shadow = G::Shadow3D.point(position, 15_f32, 64, [caster])
  light = G::Light3D.point(position, 15_f32, intensity: 2_f32)
  env = G::Environment3D.new(ambient: Garnet::Color.new(0.1_f32, 0.1_f32, 0.1_f32, 1_f32), lights: [light])
  frame = G::Frame3D.new([floor], m.orthographic(1.4_f32, 1.4_f32, 0.1_f32, 10_f32), G::RenderTarget.new(64, 64),
    environment: env, shadow: shadow)
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(frame))
    pixel(image, 32, 32)[0].should be < 80
    pixel(image, 32, 8)[0].should be > 160
  end
end

it "deforms shared mesh geometry with a pose matrix on the GPU" do
  target = G::RenderTarget.new(24, 24)
  m = Garnet::Math::Mat4
  mesh = G::Mesh3D::PLANE
  binding = G::SkinBinding3D.new([0_u32, 0_u32, 0_u32, 0_u32] * 4, [1_f32, 0_f32, 0_f32, 0_f32] * 4)
  skin = G::SkinPose3D.new(binding, [m.identity.translate(1_f32, 0_f32, 0_f32)])
  placement = m.identity.translate(-1_f32, 0.5_f32, -2_f32)
  draw = G::Draw3D.new(mesh, placement, material: G::Material3D.new(unlit: true), skin: skin)
  frame = G::Frame3D.new([draw], m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32), target)
  with_renderer do |renderer|
    colors = renderer.readback(renderer.render(frame))
    pixel(colors, 5, 12).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(colors, 18, 12).should eq([255_u8, 255_u8, 255_u8, 255_u8])
  end
end

it "outlines the visible silhouette of a selected 3D draw" do
  m = Garnet::Math::Mat4
  target = G::RenderTarget.new(64, 64)
  model = m.identity.translate(-0.25_f32, 0.25_f32, -1_f32).scale(0.5_f32, 0.5_f32, 1_f32)
  mesh = G::Draw3D.new(G::Mesh3D::PLANE, model, material: G::Material3D.new(unlit: true), highlighted: true)
  outline = G::Outline3D.new(Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), 2_f32)
  frame = G::Frame3D.new([mesh], m.orthographic(2_f32, 2_f32, 0.1_f32, 20_f32), target, outline: outline)
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(frame))
    pixel(image, 32, 32).should eq([255_u8, 255_u8, 255_u8, 255_u8])
    edge = pixel(image, 22, 32)
    edge[0].should be > 25
    edge[1].should eq(0_u8)
    pixel(image, 8, 8).should eq([0_u8, 0_u8, 0_u8, 0_u8])
  end
end

it "binds per-draw custom fragment parameters without changing the adjacent material" do
  program = G::Fragment3D.new(CompositionShaders::ParameterTint::PARAMETER_TINT_FRAGMENT,
    CompositionShaders::ParameterTint::ParameterTintParameters)
  magenta = CompositionShaders::ParameterTint::ParameterTintParameters.new
  magenta.color = StaticArray[1_f32, 0_f32, 1_f32, 1_f32]
  m = Garnet::Math::Mat4
  mesh = G::Mesh3D::PLANE
  pose = m.identity.translate(-1_f32, 1_f32, -1_f32).scale(1_f32, 2_f32, 1_f32)
  draws = [
    G::Draw3D.new(mesh, pose, material: G::Material3D.new(program: program, parameters: G::ShaderParameters.new(magenta))),
    G::Draw3D.new(mesh, pose.translate(1_f32, 0_f32, 0_f32), material: G::Material3D.new(unlit: true)),
  ]
  target = G::RenderTarget.new(24, 24)
  frame = G::Frame3D.new(draws, m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32), target)
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(frame))
    pixel(image, 6, 12).should eq([255_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 18, 12).should eq([255_u8, 255_u8, 255_u8, 255_u8])
  end
end

it "draws a retained Effekseer CPU sprite snapshot using Garnet" do
  asset = Garnet::Effekseer::Asset.new(File.read(sibling_fixture("garnet-effekseer", "effekseer", "spec/fixtures/square_r.efkefc")).to_slice)
  player = asset.instantiate(seed: 9)
  begin
    player.advance(0.25_f32)
    frame = player.snapshot
  ensure
    player.close
  end
  particle = frame.particles.first
  x = (particle.positions[0] + particle.positions[6]) / 2
  y = (particle.positions[1] + particle.positions[7]) / 2
  width = particle.positions.to_a.each_slice(2).map(&.first).to_a
  scale = 16_f32 / (width.max - width.min)
  drawing = G::Drawing.record do |canvas|
    canvas.translate(16_f32, 16_f32)
    canvas.scale(scale, scale)
    canvas.translate(-x, -y)
    canvas.draw(frame.drawing)
  end
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 32), samples: 1))
    center = pixel(image, 16, 16)
    center[0].should be > 0
    center[0].should be > center[1]
    center[3].should be > 0
  end
end

it "renders vertex light/dark tint and direct slot blends without isolated passes" do
  with_renderer do |renderer|
    tint = G::VertexTint.new(Array(UInt32).new(4, 0xff000080_u32), Array(UInt32).new(4, 0x0000ffff_u32))
    mesh = G::Mesh.new(G::Drawing::QUAD.positions, G::Drawing::QUAD.uvs, G::Drawing::QUAD.indices, tint)
    tex = G::Texture.new(G::Image.new(1, 1, Bytes[64, 64, 64, 128], color_space: G::ColorSpace::Linear))
    matrix = Garnet::Math::Mat4.identity.translate(-1_f32, -1_f32).scale(2_f32, 2_f32)
    result = renderer.readback(renderer.render([G::Draw.new(mesh, G::Material.new(G::TextureRegion.new(tex)), matrix)], G::RenderTarget.new(8, 8)))
    color = pixel(result, 4, 4)
    color[0].to_i.should be_close(16, 1)
    color[2].to_i.should be_close(48, 1)
    color[3].to_i.should be_close(64, 1)
    expected = {G::DirectBlend::SourceOver => 128, G::DirectBlend::Additive => 159,
                G::DirectBlend::Multiply => 56, G::DirectBlend::Screen => 135}
    expected.each do |mode, value|
      background = G::Draw.new(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(G::Drawing.white), tint: Garnet::Color.new(0.25_f32, 0.25_f32, 0.25_f32, 1_f32)), matrix)
      foreground = G::Draw.new(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(G::Drawing.white), tint: Garnet::Color.new(0.75_f32, 0.75_f32, 0.75_f32, 0.5_f32)), matrix, mode)
      image = renderer.readback(renderer.render([background, foreground], G::RenderTarget.new(8, 8)))
      pixel(image, 4, 4)[0].to_i.should be_close(value, 1)
      pixel(image, 4, 4)[3].should eq(255)
    end
  end
end

it "interpolates a different vertex tint at each vertex" do
  with_renderer do |renderer|
    # QUAD's vertices run (0, 0), (0, 1), (1, 0), (1, 1): red on the left, blue on the right.
    red, blue = 0xff0000ff_u32, 0x0000ffff_u32
    tint = G::VertexTint.new([red, red, blue, blue], Array(UInt32).new(4, 0x000000ff_u32))
    mesh = G::Mesh.new(G::Drawing::QUAD.positions, G::Drawing::QUAD.uvs, G::Drawing::QUAD.indices, tint)
    matrix = Garnet::Math::Mat4.identity.translate(-1_f32, -1_f32).scale(2_f32, 2_f32)
    material = G::Material.new(G::TextureRegion.new(G::Drawing.white))
    image = renderer.readback(renderer.render([G::Draw.new(mesh, material, matrix)], G::RenderTarget.new(8, 8)))
    left = pixel(image, 0, 4)
    right = pixel(image, 7, 4)
    left[0].to_i.should be > 200
    left[2].to_i.should be < 40
    right[2].to_i.should be > 200
    right[0].to_i.should be < 40
    left[3].should eq(255)
    right[3].should eq(255)
    # Rows match too, so the tint follows vertex order rather than screen position.
    pixel(image, 0, 0)[0].should eq(pixel(image, 0, 7)[0])
  end
end

it "bounds renderer residency while retained native texture references survive eviction" do
  with_renderer do |renderer|
    renderer.resident_cache_budget = 1024_i64
    textures = Array(G::Texture).new(20) do |index|
      rgba = Bytes.new(8*8*4) { |i| i % 4 == 0 ? index.to_u8 : (i % 4 == 3 ? 255_u8 : 0_u8) }
      G::Texture.new(G::Image.new(8, 8, rgba, color_space: G::ColorSpace::Linear))
    end
    retained = renderer.prepare(textures.first)
    textures.each do |texture|
      renderer.render([G::Draw.new(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(texture)),
        Garnet::Math::Mat4.identity.translate(-1_f32, -1_f32).scale(2_f32, 2_f32))], G::RenderTarget.new(8, 8))
      renderer.cached_resource_bytes.should be <= 1024
    end
    renderer.resident_cache_budget = 0_i64
    renderer.cached_resource_bytes.should eq(0)
    pixel(renderer.readback(renderer.texture(retained)), 4, 4).should eq([0_u8, 0_u8, 0_u8, 255_u8])
    {% unless flag?(:composition_metal) || flag?(:composition_vulkan) %}
      renderer.present(renderer.texture(retained), 8, 8)
      renderer.cached_resource_bytes.should eq(0)
    {% end %}
  end
end

private class AbortedCompositionPrimitive < G::Primitive
  def each_draw(&block : G::Draw ->)
    raise IO::Error.new("aborted composition")
  end
end

it "bounds scratch fanout when many isolated siblings are composed" do
  with_renderer do |renderer|
    renderer.transient_active_limit = 64_i64*1024
    drawing = G::Drawing.record do |c|
      24.times do
        c.layer(0.1_f32) { c.draw(V::Shape.new(V::Path.rect(0, 0, 32, 32), Garnet::Color::WHITE)) }
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 32)))
    pixel(image, 16, 16)[3].should be > 220
    renderer.transient_peak_active_bytes.should be <= 64_i64*1024
    renderer.transient_active_bytes.should eq(0)
  end
end

it "reuses budgeted composition scratch storage without mutating retained outputs" do
  with_renderer do |renderer|
    target = G::RenderTarget.new(32, 32)
    make = ->(color : Garnet::Color) {
      G::Drawing.record do |c|
        c.layer(0.5_f32) { c.draw(V::Shape.new(V::Path.rect(0, 0, 32, 32), color)) }
      end
    }
    first = renderer.render(make.call(Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)), target)
    baseline = renderer.transient_allocations
    10.times { renderer.render(make.call(Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)), target) }
    renderer.transient_allocations.should eq(baseline)
    renderer.transient_active_bytes.should eq(0)
    renderer.transient_idle_bytes.should be <= renderer.transient_idle_budget
    pixel(renderer.readback(first), 16, 16).should eq([128_u8, 0_u8, 0_u8, 128_u8])
    renderer.transient_active_limit = 0_i64
    expect_raises(G::TransientBudgetExceeded) { renderer.render(make.call(Garnet::Color::WHITE), target) }
    renderer.transient_active_bytes.should eq(0)
    renderer.transient_active_limit = 512_i64*1024*1024
    interrupted = G::Drawing.record do |c|
      c.draw(make.call(Garnet::Color::WHITE))
      c.draw(AbortedCompositionPrimitive.new)
    end
    expect_raises(IO::Error, "aborted composition") { renderer.render(interrupted, target) }
    renderer.transient_active_bytes.should eq(0)
    renderer.transient_idle_budget = 32_i64*1024
    [32, 48, 64, 40, 24].each do |size|
      renderer.render(make.call(Garnet::Color::WHITE), G::RenderTarget.new(size, size))
      renderer.transient_active_bytes.should eq(0)
      renderer.transient_idle_bytes.should be <= 32_i64*1024
    end
    renderer.transient_idle_budget = 0_i64
    renderer.transient_idle_bytes.should eq(0)
    pixel(renderer.readback(first), 16, 16)[0].should eq(128)
  end
end

it "keeps UI panel and clip geometry resident when color and size change" do
  root = Garnet::UI::Widgets.panel(Garnet::UI::Style.new(background: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), clip: true))
  ui = Garnet::UI::Root.new(root)
  with_renderer do |renderer|
    target = G::RenderTarget.new(32, 16)
    first = renderer.render(ui.layout(16_f32, 16_f32).drawing, target, samples: 1)
    streams = renderer.cached_stream_count
    root << Garnet::UI::Style.new(background: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32), clip: true)
    second = renderer.render(ui.layout(32_f32, 16_f32).drawing, target, samples: 1)
    renderer.cached_stream_count.should eq(streams)
    before = renderer.readback(first)
    after = renderer.readback(second)
    pixel(before, 8, 8).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(before, 24, 8)[3].should eq(0)
    pixel(after, 24, 8).should eq([0_u8, 0_u8, 255_u8, 255_u8])
  end
  ui.close
end

{% unless flag?(:composition_metal) || flag?(:composition_vulkan) %}
  it "renders nested rectangular UI clips without allocating composition targets" do
    style = ->(size : Float32, color : Garnet::Color, clip : Bool) {
      Garnet::UI::Style.new(background: color, clip: clip,
        layout: Garnet::Layout::Style.new(width: Garnet::Layout::Length.points(size), height: Garnet::Layout::Length.points(size), shrink: 0_f32))
    }
    root = Garnet::UI::Widgets.panel(style.call(16_f32, Garnet::Color::WHITE, true))
    child = Garnet::UI::Widgets.panel(style.call(12_f32, Garnet::Color::WHITE, true))
    child << S::Transform.new(8_f32, 6_f32)
    child << Garnet::UI::Widgets.panel(style.call(32_f32, Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), false))
    root << child
    view = Garnet::UI::Root.new(root)
    with_renderer do |renderer|
      renderer.transient_active_limit = 0_i64
      target = G::RenderTarget.new(24, 24)
      drawing = view.layout(24_f32, 24_f32).drawing
      image = renderer.readback(renderer.render(drawing, target, samples: 1))
      pixel(image, 7, 7).should eq([255_u8, 255_u8, 255_u8, 255_u8])
      pixel(image, 8, 6).should eq([255_u8, 0_u8, 0_u8, 255_u8])
      pixel(image, 15, 15).should eq([255_u8, 0_u8, 0_u8, 255_u8])
      pixel(image, 16, 15)[3].should eq(0_u8)
      pixel(image, 15, 16)[3].should eq(0_u8)
    end
  ensure
    view.try &.close
  end
{% end %}

it "renders a rounded uniform border and square single-edge border without scratch textures" do
  root = Garnet::UI::Widgets.panel
  red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
  border = Garnet::UI::Border.new(4_f32, red)
  first = Garnet::UI::Widgets.panel(Garnet::UI::Style.new(layout: Garnet::Layout::Style.new(height: Garnet::Layout::Length.points(24_f32))))
  first << Garnet::UI::BoxStyle.new(fill: Garnet::Color::WHITE, radius: 7_f32, border: border)
  root << first
  second = Garnet::UI::Widgets.panel(Garnet::UI::Style.new(layout: Garnet::Layout::Style.new(height: Garnet::Layout::Length.points(24_f32))))
  second << Garnet::UI::BoxStyle.new(bottom: border)
  root << second
  view = Garnet::UI::Root.new(root)
  drawing = view.layout(40_f32, 48_f32).drawing
  with_renderer do |renderer|
    renderer.transient_active_limit = 0_i64
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(40, 48), samples: 1))
    pixel(image, 0, 0)[3].should eq(0_u8)
    pixel(image, 20, 1).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 20, 12).should eq([255_u8, 255_u8, 255_u8, 255_u8])
    pixel(image, 20, 46).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 0, 46)[3].should eq(0_u8)
    pixel(image, 20, 42)[3].should eq(0_u8)
  end
ensure
  view.try &.close
end

it "retains paragraph geometry across repeated frames without growing the GPU stream cache" do
  font = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
  family = Garnet::Text::FontFamily.new([font.as(Garnet::Text::Font)])
  paragraph = Garnet::Text::Paragraph.layout("Retained text", family, Garnet::Text::ParagraphStyle.new(size: 18_f32, width: 180_f32))
  drawing = paragraph.drawing
  with_renderer do |renderer|
    target = G::RenderTarget.new(180, 30)
    first = renderer.render(drawing, target, samples: 1)
    streams = renderer.cached_stream_count
    second = renderer.render(drawing, target, samples: 1)
    renderer.cached_stream_count.should eq(streams)
    renderer.readback(second).pixels.to_a.should eq(renderer.readback(first).pixels.to_a)
  end
end

it "renders immutable Spine region, deformed mesh, and clipped snapshots on the shared backend" do
  with_renderer do |renderer|
    ["rig", "mesh", "clipped"].each do |name|
      asset = Garnet::Spine::Asset.new(File.read(sibling_fixture("garnet-spine", "spine", "spec/fixtures/#{name}.json")),
        File.read(sibling_fixture("garnet-spine", "spine", "spec/fixtures/rig.atlas"))) do |page|
        G::Texture.new(G::Image.new(page.width, page.height, Bytes.new(page.width*page.height*4, 255_u8)))
      end
      instance = asset.instantiate
      begin
        pose = instance.snapshot
        instance.play(name == "rig" ? "move" : "bend", loop: false) unless name == "clipped"
        instance.advance(0.5_f32)
        moved = instance.snapshot
        target = G::RenderTarget.new(40, 40)
        before = renderer.readback(renderer.render(pose.drawing, target, samples: 1))
        after = renderer.readback(renderer.render(moved.drawing, target, samples: 1))
        pixel(before, 12, 20)[3].should eq(255)
        pixel(before, 8, 20)[3].should eq(name == "clipped" ? 0 : 255)
        if name == "rig"
          pixel(after, 8, 20)[3].should eq(0)
          pixel(after, 20, 20)[3].should eq(255)
        end
      ensure
        instance.close; asset.close
      end
    end
  end
end

it "adds overlapping Spine slots independently without isolating a batched command" do
  json = <<-JSON
    {"skeleton":{"spine":"4.2.22"},"bones":[{"name":"root","x":8,"y":8}],
    "slots":[{"name":"a","bone":"root","attachment":"tile","color":"ff000080","blend":"additive"},
             {"name":"b","bone":"root","attachment":"tile","color":"ff000080","blend":"additive"}],
    "skins":[{"name":"default","attachments":{"a":{"tile":{"width":8,"height":8}},"b":{"tile":{"width":8,"height":8}}}}],"animations":{}}
    JSON
  asset = Garnet::Spine::Asset.new(json, File.read(sibling_fixture("garnet-spine", "spine", "spec/fixtures/rig.atlas"))) do |page|
    G::Texture.new(G::Image.new(page.width, page.height, Bytes.new(page.width*page.height*4, 255_u8)))
  end
  instance = asset.instantiate
  begin
    drawing = instance.snapshot.drawing
    with_renderer do |renderer|
      image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(16, 16), samples: 1))
      pixel(image, 7, 9)[0].should eq(255)
      pixel(image, 7, 9)[3].should eq(255)
      pixel(image, 1, 1)[3].should eq(0)
    end
  ensure
    instance.close; asset.close
  end
end

def with_renderer(&)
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
    Garnet::Platform::GLFWHost.open(64, 64, "Mixed composition spec", visible: false) do
      renderer = Garnet::OpenGL::Renderer.new
      begin
        yield renderer
      ensure
        renderer.close
      end
    end
  {% end %}
end

def pixel(image, x, y)
  image.pixels.to_a[y*image.row_stride + x*4, 4]
end

# Indexing an individual byte of a sequential stream reopens it and scans
# from the start. Decode once per readback for whole-image comparisons.
private def channel_values(image : G::Image, channel : Int32) : Array(UInt8)
  bytes = image.pixels.to_a
  Array(UInt8).new(image.width * image.height) do |index|
    bytes[(index // image.width) * image.row_stride + (index % image.width) * 4 + channel]
  end
end

it "compares color and alpha channels without including row padding" do
  image = G::Image.new(1, 2, Bytes[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16], row_stride: 8)
  pixel(image, 0, 1).should eq([9_u8, 10_u8, 11_u8, 12_u8])
  channel_values(image, 0).should eq([1_u8, 9_u8])
  channel_values(image, 3).should eq([4_u8, 12_u8])
end

it "renders flex UI layout and routes input against the same transformed clipped frame" do
  font = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
  family = Garnet::Text::FontFamily.new([font.as(Garnet::Text::Font)])
  root = Garnet::UI::Widgets.panel(Garnet::UI::Style.new(layout: Garnet::Layout::Style.new(padding: 8_f32), clip: true))
  button = Garnet::UI::Widgets.button(Garnet::UI::Label.new("A", family, 10_f32), style: Garnet::UI::Style.new(
    layout: Garnet::Layout::Style.new(width: Garnet::Layout::Length.points(24), height: Garnet::Layout::Length.points(16)),
    background: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)))
  root << button
  button << S::Transform.new(x: 4_f32)
  ui = Garnet::UI::Root.new(root)
  router = Garnet::UI::Router.new
  clicked = 0
  button[Garnet::UI::Interactive].state.on(:click) { |_event| clicked += 1 }
  first = ui.layout(64_f32, 64_f32)
  with_renderer do |renderer|
    texture = renderer.render(first.drawing, G::RenderTarget.new(64, 64), samples: 1)
    image = renderer.readback(texture)
    pixel(image, 14, 22).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixels = image.pixels.to_a
    pixels.each_slice(4).count { |rgba| rgba[1] > 64 && rgba[2] > 64 }.should be > 2
    pixel(image, 10, 10).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    router.present(first)
    router.move(14_f32, 10_f32)
    router.down
    router.up
    clicked.should eq(1)
    button << Garnet::UI::Style.new(layout: Garnet::Layout::Style.new(width: Garnet::Layout::Length.points(24), height: Garnet::Layout::Length.points(16)), background: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32))
    resized = ui.layout(20_f32, 32_f32)
    later = renderer.readback(renderer.render(resized.drawing, G::RenderTarget.new(20, 32), samples: 1))
    pixel(later, 14, 22).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(renderer.readback(texture), 14, 22).should eq([255_u8, 0_u8, 0_u8, 255_u8])
  end
  router.close
  ui.close
end

it "renders Lottie translation with retained geometry and reversible seeking" do
  document = Garnet::Lottie::Document.parse(File.read(sibling_fixture("garnet-lottie", "lottie", "spec/fixtures/translation.json")))
  player = document.instantiate
  with_renderer do |renderer|
    first = player.render(renderer, document.target, samples: 1)
    pixel(renderer.readback(first), 8, 8).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    player.render(renderer, document.target, samples: 1).resource.same?(first.resource).should be_true
    player.timeline.seek(500.milliseconds)
    middle = renderer.readback(player.render(renderer, document.target, samples: 1))
    pixel(middle, 8, 8).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(middle, 24, 8).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    player.timeline.seek(0.seconds)
    restored = renderer.readback(player.render(renderer, document.target, samples: 1))
    pixel(restored, 8, 8).should eq([255_u8, 0_u8, 0_u8, 255_u8])
  end
end

it "matches independently evaluated Lottie reference interiors across shapes and groups" do
  with_renderer do |renderer|
    [{"translation", 15, 64}, {"order", 0, 64}, {"paths", 0, 64}, {"geometry", 15, 64}, {"translation", 7, 128}, {"geometry", 15, 128}, {"morph", 0, 64}, {"morph", 15, 64}, {"morph", 29, 64}, {"morph", 15, 128}, {"split", 0, 64}, {"split", 15, 64}, {"split", 29, 64}, {"split", 15, 128}, {"dashes", 0, 64}, {"dashes", 15, 64}, {"dashes", 15, 128}, {"dash-lengths", 15, 64}].each do |name, frame, size|
      document = Garnet::Lottie::Document.parse(File.read(sibling_fixture("garnet-lottie", "lottie", "spec/fixtures/#{name}.json")))
      reference = File.read(sibling_fixture("garnet-lottie", "lottie", "spec/references/#{name}-#{frame}-#{size}.rgba")).to_slice
      factor = size.to_f32 / document.target.width
      drawing = G::Drawing.new([G::PictureOp.new(document.sample((frame / 30.0).seconds), Garnet::Math::Mat4.identity.scale(factor, factor)).as(G::DrawingOp)])
      image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(size, size), samples: 1))
      pixels = image.pixels.to_a
      checked = 0
      (1...size - 1).each do |y|
        (1...size - 1).each do |x|
          offset = (y * size + x) * 4
          expected = reference[offset, 4]
          # Rasterizers use different edge coverage. Compare only 3x3-flat
          # reference neighborhoods, retaining all opaque/transparent interiors.
          next unless (-1..1).all? { |dy| (-1..1).all? { |dx| reference[((y + dy) * size + x + dx) * 4, 4] == expected } }
          actual = pixels[(y * size + x) * 4, 4]
          4.times { |channel| (actual[channel].to_i - expected[channel].to_i).abs.should be <= 2, "#{name} frame #{frame} at #{x},#{y} channel #{channel}: #{actual} != #{expected.to_a}" }
          checked += 1
        end
      end
      checked.should be > size * size // 2
    end
  end
end

it "publishes morphed Lottie geometry while preserving previously rendered output" do
  document = Garnet::Lottie::Document.parse(File.read(sibling_fixture("garnet-lottie", "lottie", "spec/fixtures/morph.json")))
  player = document.instantiate
  with_renderer do |renderer|
    first = player.render(renderer, document.target, samples: 1)
    pixel(renderer.readback(first), 10, 10).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    player.timeline.seek(500.milliseconds)
    middle = player.render(renderer, document.target, samples: 1)
    image = renderer.readback(middle)
    pixel(image, 10, 10).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(image, 32, 32).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(renderer.readback(first), 10, 10).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    player.render(renderer, document.target, samples: 1).resource.same?(middle.resource).should be_true
    player.timeline.seek(0.seconds)
    pixel(renderer.readback(player.render(renderer, document.target, samples: 1)), 10, 10).should eq([255_u8, 0_u8, 0_u8, 255_u8])
  end
end

it "applies Lottie group opacity atomically after composing overlapping children" do
  document = Garnet::Lottie::Document.parse(File.read(sibling_fixture("garnet-lottie", "lottie", "spec/fixtures/groups.json")))
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(document.sample(0.seconds), document.target, samples: 1))
    pixel(image, 24, 16).should eq([64_u8, 0_u8, 0_u8, 64_u8])
    pixel(image, 36, 16).should eq([0_u8, 0_u8, 64_u8, 64_u8])
  end
end

it "renders timeline-driven retained node transforms through the shared backend path" do
  timeline = Garnet::Animation::Timeline.new(1.second)
  x = Garnet::Animation::Tracks.float32([
    Garnet::Animation::Keyframe.new(0.seconds, 0_f32),
    Garnet::Animation::Keyframe.new(1.second, 4_f32),
  ]).bind(timeline)
  shape = V::Shape.new(V::Path.rect(0, 0, 4, 4), Garnet::Color::WHITE)
  node = -> { G::Drawing.new([G::PrimitiveOp.new(shape, Garnet::Math::Mat4.identity.translate(x.value, 0_f32)).as(G::DrawingOp)]) }
  target = G::RenderTarget.new(8, 4)

  with_renderer do |renderer|
    first = renderer.readback(renderer.render(node.call, target, samples: 1))
    pixel(first, 1, 1)[3].should eq(255)
    pixel(first, 6, 1)[3].should eq(0)

    timeline.seek(1.second)
    second = renderer.readback(renderer.render(node.call, target, samples: 1))
    pixel(second, 1, 1)[3].should eq(0)
    pixel(second, 6, 1)[3].should eq(255)
  end
end

it "composes vector, mesh and raster children before applying group opacity and a mask" do
  with_renderer do |renderer|
    root, shape, mesh, raster, mask = Array(Garnet::Entity).new(5) { Garnet::Entity.new }
    shape << C::Drawable.new(V::Shape.new(V::Path.rect(8, 8, 32, 32), Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)))
    mesh << S::Transform.new(x: 24_f32, y: 8_f32, scale_x: 32_f32, scale_y: 32_f32)
    mesh << C::MeshDrawable.new(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(G::Drawing.white), tint: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)))
    yellow = G::Texture.new(G::Image.new(1, 1, Bytes[255, 255, 0, 255]))
    raster << S::Transform.new(x: 8_f32, y: 44_f32)
    raster << C::Sprite.new(G::TextureRegion.new(yellow), width: 8_f32, height: 8_f32)
    mask << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 40, 64), Garnet::Color::WHITE))
    root << shape; root << mesh; root << raster; root << mask
    root << C::Layer.new(0.5_f32)
    root << C::Mask.new(mask)
    drawing = Garnet::Scene.new.extract(root)
    texture = renderer.render(drawing, G::RenderTarget.new(64, 64))
    image = renderer.readback(texture)
    pixel(image, 12, 12).should eq([128_u8, 0_u8, 0_u8, 128_u8])
    pixel(image, 28, 12).should eq([0_u8, 0_u8, 128_u8, 128_u8])
    pixel(image, 48, 12).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(image, 10, 46).should eq([128_u8, 128_u8, 0_u8, 128_u8])
    root << C::Layer.new(1_f32)
    later = renderer.render(Garnet::Scene.new.extract(root), G::RenderTarget.new(64, 64))
    pixel(renderer.readback(later), 28, 12).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(renderer.readback(texture), 28, 12).should eq([0_u8, 0_u8, 128_u8, 128_u8])
  end
end

it "supports luminance and inverted alpha masks in native composition" do
  with_renderer do |renderer|
    content = G::Drawing.record { |c| c.draw(V::Shape.new(V::Path.rect(0, 0, 16, 16), Garnet::Color::WHITE)) }
    mask = G::Drawing.record { |c| c.draw(V::Shape.new(V::Path.rect(0, 0, 8, 16), Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32))) }
    drawing = G::Drawing.new([G::LayerOp.new(content, 1_f32, mask, G::MaskMode::Luminance).as(G::DrawingOp)])
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(16, 16)))
    pixel(image, 2, 2)[3].to_i.should be_close(18, 1)
    pixel(image, 12, 2)[3].should eq(0)
    inverse = G::Drawing.new([G::LayerOp.new(content, 1_f32, mask, G::MaskMode::Alpha, true).as(G::DrawingOp)])
    image = renderer.readback(renderer.render(inverse, G::RenderTarget.new(16, 16)))
    pixel(image, 2, 2)[3].should eq(0)
    pixel(image, 12, 2)[3].should eq(255)
  end
end

it "rasterizes a viewport and samples its current subtree on a mesh" do
  with_renderer do |renderer|
    source = Garnet::Entity.new
    source << C::Viewport.new(16, 16)
    content = Garnet::Entity.new
    content << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 16, 16), Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)))
    source << content
    consumer = Garnet::Entity.new
    consumer << S::Transform.new(x: 8_f32, y: 8_f32, scale_x: 16_f32, scale_y: 16_f32)
    consumer << C::Surface.new(source)
    scene = Garnet::Scene.new
    retained = scene.render_to_texture(renderer, source)
    image = renderer.readback(renderer.render(scene.extract(consumer), G::RenderTarget.new(32, 32)))
    pixel(image, 12, 12).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 2, 2)[3].should eq(0)
    content << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 16, 16), Garnet::Color.new(0_f32, 1_f32, 0_f32, 1_f32)))
    image = renderer.readback(renderer.render(scene.extract(consumer), G::RenderTarget.new(32, 32)))
    pixel(image, 12, 12).should eq([0_u8, 255_u8, 0_u8, 255_u8])
    pixel(renderer.readback(retained), 4, 4).should eq([255_u8, 0_u8, 0_u8, 255_u8])
  end
end

it "antialiases curved strokes and intersects nested clips" do
  with_renderer do |renderer|
    drawing = G::Drawing.record do |canvas|
      canvas.clip(V::Path.rect(0, 0, 24, 32)) do
        canvas.clip(V::Path.rect(0, 0, 32, 24)) do
          canvas.fill(V::Path.circle(16, 16, 15), paint: Garnet::Color::WHITE)
          canvas.stroke(V::Path.rect(8, 8, 8, 8), paint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 0.5_f32), style: V::Stroke.new(width: 4.0, join: V::LineJoin::Round))
        end
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 32)))
    pixel(image, 28, 16)[3].should eq(0)
    pixel(image, 16, 28)[3].should eq(0)
    pixel(image, 16, 16)[3].should eq(255)
    alpha = alphas(image)
    alpha.any? { |a| a > 0 && a < 255 }.should be_true
  end
end

it "clips a transformed scene subtree using geometry rather than its paint" do
  with_renderer do |renderer|
    root = Garnet::Entity.new
    root << S::Transform.new(x: 4_f32, y: 4_f32)
    root << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 16, 16), Garnet::Color::WHITE))
    root << C::Clip.new(V::Shape.new(V::Path.rect(0, 0, 8, 16), Garnet::Color.new(0_f32, 0_f32, 0_f32, 0_f32)))
    image = renderer.readback(renderer.render(Garnet::Scene.new.extract(root), G::RenderTarget.new(24, 24)))
    pixel(image, 6, 6)[3].should eq(255)
    pixel(image, 16, 6)[3].should eq(0)
  end
end

it "evaluates linear and radial paints in local coordinates for fills, strokes and meshes" do
  with_renderer do |renderer|
    red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
    blue = Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)
    stops = [G::GradientStop.new(0, red), G::GradientStop.new(1, blue)]
    linear = G::LinearGradient.new(0, 0, 16, 0, stops)
    drawing = G::Drawing.record do |d|
      d.save do
        d.translate(8_f32, 0_f32)
        d.fill(V::Path.rect(0, 0, 16, 8), linear)
      end
      d.stroke(V::Path.build { |p| p.move_to(0, 12); p.line_to(16, 12) }, linear, V::Stroke.new(width: 4.0))
      d.fill(V::Path.rect(0, 16, 32, 16), G::RadialGradient.new(8.5, 24.5, 8, stops))
      d.save do
        d.translate(0_f32, 32_f32)
        d.scale(16_f32, 8_f32)
        d.draw_mesh(G::Drawing.quad, G::Material.new(G::TextureRegion.new(G::Drawing.white), gradient: G::LinearGradient.new(0, 0, 1, 0, stops)))
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 40), samples: 1))
    [{8, 4}, {0, 12}, {0, 36}].each do |point|
      pixel(image, *point)[0].should be_close(247, 2)
      pixel(image, *point)[2].should be_close(8, 2)
    end
    pixel(image, 8, 24).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 16, 24).should eq([0_u8, 0_u8, 255_u8, 255_u8])
  end
end

it "supports spread, duplicate stops and affine paint coordinates without changing mesh UVs" do
  with_renderer do |renderer|
    red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
    blue = Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)
    stops = [G::GradientStop.new(0, red), G::GradientStop.new(1, blue)]
    hard = [G::GradientStop.new(0, red), G::GradientStop.new(0.5, red), G::GradientStop.new(0.5, blue), G::GradientStop.new(1, blue)]
    drawing = G::Drawing.record do |d|
      d.fill(V::Path.rect(0, 0, 32, 8), G::LinearGradient.new(8, 0, 16, 0, stops, spread: G::GradientSpread::Repeat))
      d.fill(V::Path.rect(0, 8, 32, 8), G::LinearGradient.new(8, 0, 16, 0, stops, spread: G::GradientSpread::Reflect))
      d.fill(V::Path.rect(0, 16, 32, 8), G::LinearGradient.new(0, 0, 16, 0, hard, transform: G::PaintTransform.new(e: -0.5_f32)))
      d.fill(V::Path.rect(0, 24, 32, 8), G::RadialGradient.new(0.5, 28.5, 8, stops, transform: G::PaintTransform.new(a: 0.5_f32)))
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 32), samples: 1))
    pixel(image, 0, 4).should eq(pixel(image, 8, 4))
    pixel(image, 8, 4).should eq(pixel(image, 16, 4))
    pixel(image, 0, 12)[0].should be_close(16, 2) # negative interval reflects
    pixel(image, 8, 12)[0].should be_close(239, 2)
    pixel(image, 16, 12)[0].should be_close(16, 2)
    pixel(image, 7, 20).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 8, 20).should eq([0_u8, 0_u8, 255_u8, 255_u8]) # exact duplicate offset: last wins
    pixel(image, 16, 28)[2].should be_close(247, 2)
  end
end

it "interpolates premultiplied stops before group opacity and masking" do
  with_renderer do |renderer|
    transparent_red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 0_f32)
    blue = Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)
    stops = [G::GradientStop.new(0, transparent_red), G::GradientStop.new(1, blue)]
    mask = G::Drawing.record { |d| d.fill(V::Path.rect(0, 0, 12, 8), Garnet::Color::WHITE) }
    drawing = G::Drawing.record do |d|
      d.layer(opacity: 0.5_f32, mask: mask) do
        d.fill(V::Path.rect(0, 0, 16, 8), G::LinearGradient.new(0.5, 0, 16.5, 0, stops))
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(16, 8), samples: 1))
    pixel(image, 8, 4)[0].should eq(0)
    pixel(image, 8, 4)[2].should be_close(64, 2)
    pixel(image, 8, 4)[3].should be_close(64, 2)
    pixel(image, 14, 4).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    too_many = Array(G::GradientStop).new(17) { |i| G::GradientStop.new(i/16.0, blue) }
    unsupported = G::Drawing.record { |d| d.fill(V::Path.rect(0, 0, 16, 8), G::LinearGradient.new(0, 0, 16, 0, too_many)) }
    expect_raises(ArgumentError, /at most 16/) { renderer.render(unsupported, G::RenderTarget.new(16, 8)) }
    # A rejected paint must leave the renderer usable.
    renderer.render(drawing, G::RenderTarget.new(16, 8)).should be_a(G::Texture)
  end
end

it "paints repeated images in local coordinates across fills, strokes and meshes" do
  with_renderer do |renderer|
    texture = G::Texture.new(G::Image.new(2, 1, Bytes[255, 0, 0, 255, 0, 0, 255, 255]))
    pattern = G::ImagePattern.new(G::TextureRegion.new(texture), width: 8, height: 8)
    drawing = G::Drawing.record do |d|
      d.save do
        d.translate(3_f32, 0_f32)
        d.fill(V::Path.rect(0, 0, 24, 8), pattern)
      end
      d.stroke(V::Path.build { |p| p.move_to(0, 12); p.line_to(24, 12) }, pattern, V::Stroke.new(width: 4.0))
      d.save do
        d.translate(0_f32, 16_f32)
        d.scale(24_f32, 8_f32)
        d.draw_mesh(G::Drawing.quad, G::Material.new(G::ImagePattern.new(G::TextureRegion.new(texture), width: 1_f32/3, height: 1)))
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 24), samples: 1))
    [{3, 4}, {0, 12}, {0, 20}].each do |x, y|
      pixel(image, x, y).should eq([255_u8, 0_u8, 0_u8, 255_u8])
      pixel(image, x + 4, y).should eq([0_u8, 0_u8, 255_u8, 255_u8])
      pixel(image, x + 8, y).should eq(pixel(image, x, y))
    end
  end
end

it "addresses pattern axes independently and transforms paint coordinates" do
  with_renderer do |renderer|
    texture = G::Texture.new(G::Image.new(2, 1, Bytes[255, 0, 0, 255, 0, 0, 255, 255]))
    region = G::TextureRegion.new(texture)
    drawing = G::Drawing.record do |d|
      d.fill(V::Path.rect(0, 0, 24, 8), G::ImagePattern.new(region, width: 8, height: 4,
        transform: G::PaintTransform.new(e: -8_f32), extend_x: :reflect, extend_y: :transparent))
      d.fill(V::Path.rect(0, 8, 24, 8), G::ImagePattern.new(region, width: 8, height: 4,
        transform: G::PaintTransform.new(e: -8_f32), extend_x: :pad, extend_y: :repeat))
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(24, 16), samples: 1))
    pixel(image, 0, 2).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 7, 2).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 12, 2).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 12, 6).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(image, 0, 10).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 23, 10).should eq([0_u8, 0_u8, 255_u8, 255_u8])
  end
end

it "filters atlas patterns without neighbor bleed and interpolates premultiplied linear color" do
  with_renderer do |renderer|
    # Green atlas neighbors must never contribute. Hidden red in the transparent
    # texel must not bleed into the opaque blue texel during interpolation.
    atlas = G::Texture.new(G::Image.new(4, 1, Bytes[0, 255, 0, 255, 255, 0, 0, 0, 0, 0, 255, 255, 0, 255, 0, 255]))
    pattern = G::ImagePattern.new(G::TextureRegion.new(atlas, x: 1, width: 2, height: 1), width: 8, height: 8,
      transform: G::PaintTransform.new(e: -0.5_f32), sampler: G::Sampler.new(:linear))
    gray = G::Texture.new(G::Image.new(1, 1, Bytes[128, 128, 128, 255]))
    drawing = G::Drawing.record do |d|
      d.fill(V::Path.rect(0, 0, 16, 8), pattern)
      d.fill(V::Path.rect(0, 8, 16, 8), G::ImagePattern.new(G::TextureRegion.new(gray)))
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(16, 16), samples: 1))
    [0, 4, 8].each do |x|
      pixel(image, x, 4)[0].should eq(0)
      pixel(image, x, 4)[1].should eq(0)
      pixel(image, x, 4)[2].should be_close(128, 2)
      pixel(image, x, 4)[3].should be_close(128, 2)
    end
    pixel(image, 4, 12)[0].should be_close(55, 2) # sRGB decode before filtering
  end
end

it "preserves rotated atlas trim and uses retained GPU scene output as pattern content" do
  with_renderer do |renderer|
    atlas = G::Texture.new(G::Image.new(4, 1, Bytes[0, 255, 0, 255, 0, 0, 255, 255, 255, 0, 0, 255, 0, 255, 0, 255]))
    region = G::TextureRegion.new(atlas, x: 1, width: 2, height: 1, rotated: true,
      original_width: 3, original_height: 4, trim_x: 1, trim_y: 1)
    root = Garnet::Entity.new
    root << C::Viewport.new(3, 4)
    root << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 3, 4), G::ImagePattern.new(region)))
    # Render through actual scene extraction, retaining the captured GPU version.
    captured = Garnet::Scene.new.render_to_texture(renderer, root)
    root << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 3, 4), Garnet::Color::WHITE))
    pattern = G::ImagePattern.new(G::TextureRegion.new(captured))
    drawing = G::Drawing.record { |d| d.fill(V::Path.rect(0, 0, 6, 8), pattern) }
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(6, 8), samples: 1))
    pixel(image, 0, 1).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(image, 1, 1).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 1, 2).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 4, 6).should eq(pixel(image, 1, 2))
    pixel(image, 1, 3).should eq([0_u8, 0_u8, 0_u8, 0_u8])
  end
end

it "updates live scene patterns while retained drawings and GPU outputs keep their versions" do
  with_renderer do |renderer|
    red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
    blue = Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)
    source, left, right, consumer = Array(Garnet::Entity).new(4) { Garnet::Entity.new }
    source << C::Viewport.new(8, 8)
    source << S::Transform.new(x: 100_f32) # source placement is outside its local tile
    left << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 4, 8), red))
    right << C::Drawable.new(V::Shape.new(V::Path.rect(4, 0, 4, 8), blue))
    source << left; source << right
    consumer << C::Pattern.new(source, V::Shape.new(V::Path.rect(0, 0, 12, 8), Garnet::Color::WHITE), G::PatternMapping.new(4, 4))
    consumer << S::Transform.new(x: 4_f32, y: 4_f32)
    consumer << C::Layer.new(0.5_f32)
    consumer << C::Clip.new(V::Shape.new(V::Path.rect(0, 0, 10, 8), Garnet::Color::WHITE))
    scene = Garnet::Scene.new
    first = scene.extract(consumer)
    output = renderer.render(first, G::RenderTarget.new(20, 16), samples: 1)
    image = renderer.readback(output)
    pixel(image, 4, 6)[0].should be_close(128, 1)
    pixel(image, 6, 6)[2].should be_close(128, 1)
    pixel(image, 8, 6).should eq(pixel(image, 4, 6))
    pixel(image, 14, 6)[3].should eq(0)
    left << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 4, 8), blue))
    changed = renderer.readback(renderer.render(scene.extract(consumer), G::RenderTarget.new(20, 16), samples: 1))
    pixel(changed, 4, 6)[2].should be_close(128, 1)
    retained = renderer.readback(renderer.render(first, G::RenderTarget.new(20, 16), samples: 1))
    pixel(retained, 4, 6).should eq(pixel(image, 4, 6))
    pixel(renderer.readback(output), 4, 6).should eq(pixel(image, 4, 6))
  end
end

it "records nested drawing patterns without ECS and retains geometry modulation" do
  with_renderer do |renderer|
    red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
    tile = G::Drawing.record { |d| d.fill(V::Path.rect(0, 0, 2, 2), red) }
    geometry = V::StrokedShape.new(V::Path.build { |p| p.move_to(0, 4); p.line_to(16, 4) },
      Garnet::Color.new(1_f32, 1_f32, 1_f32, 0.5_f32), V::Stroke.new(width: 4))
    strip = G::Drawing.record { |d| d.draw_pattern(tile, G::RenderTarget.new(4, 2), geometry, G::PatternMapping.new(4, 2)) }
    drawing = G::Drawing.record do |d|
      d.save do
        d.translate(2_f32, 2_f32)
        d.draw_pattern(strip, G::RenderTarget.new(16, 8), V::Shape.new(V::Path.rect(0, 0, 32, 16), Garnet::Color::WHITE))
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(36, 20), samples: 1))
    pixel(image, 2, 5)[0].should be_close(128, 2)
    pixel(image, 2, 5)[3].should be_close(128, 2)
    pixel(image, 4, 5)[3].should eq(0)
    pixel(image, 18, 13).should eq(pixel(image, 2, 5))
    pixel(image, 2, 2)[3].should eq(0)
  end
end

it "renders elliptical arcs through fills, strokes and clipped pattern paints" do
  with_renderer do |renderer|
    red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
    blue = Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)
    ellipse = V::Path.build { |p| p.ellipse(12, 12, 8, 4, ::Math::PI/2, 0, 2*::Math::PI); p.close }
    half = V::Path.build { |p| p.move_to(24, 12); p.svg_arc_to(8, 4, 0, false, true, 40, 12) }
    image_paint = G::ImagePattern.new(G::TextureRegion.new(G::Texture.new(G::Image.new(1, 1, Bytes[0, 0, 255, 255]))))
    drawing = G::Drawing.record do |d|
      d.clip(ellipse) { d.fill(V::Path.rect(0, 0, 24, 24), image_paint) }
      d.stroke(half, red, V::Stroke.new(width: 2.0))
      d.save do
        d.translate(0_f32, 24_f32)
        d.scale(2_f32, 1_f32)
        d.fill(ellipse, G::LinearGradient.new(8, 0, 16, 0, [G::GradientStop.new(0, red), G::GradientStop.new(1, blue)]))
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(48, 48)))
    pixel(image, 12, 12).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 12, 6)[3].should eq(255)
    pixel(image, 5, 12)[3].should eq(0)
    pixel(image, 32, 8)[0].should be > 200
    pixel(image, 32, 16)[3].should eq(0)
    pixel(image, 20, 36)[0].should be > pixel(image, 20, 36)[2]
    pixel(image, 28, 36)[2].should be > pixel(image, 28, 36)[0]
  end
end

it "renders parsed SVG path geometry through ordinary fills, strokes and clips" do
  with_renderer do |renderer|
    path = Garnet::SVG.parse_path("M8 8h16v16H8z m4 4v8h8v-8z")
    arc = Garnet::SVG.parse_path("M32 16a8 8 0 0116 0")
    drawing = G::Drawing.record do |d|
      d.clip(path, V::FillRule::EvenOdd) do
        d.fill(V::Path.rect(0, 0, 32, 32), Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32))
      end
      d.stroke(arc, Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), V::Stroke.new(width: 2.0))
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(56, 32)))
    pixel(image, 9, 9).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 16, 16)[3].should eq(0)
    pixel(image, 3, 3)[3].should eq(0)
    pixel(image, 40, 8)[0].should be > 200
    pixel(image, 40, 20)[3].should eq(0)
  end
end

it "renders SVG documents with viewBox transforms, inherited styles and isolated group opacity" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg xmlns="http://www.w3.org/2000/svg" width="48" height="24" viewBox="0 0 24 24"><g opacity="0.5" fill="red" transform="translate(2 2)"><rect width="12" height="12"/><rect x="6" width="12" height="12" style="fill:blue"/></g><rect x="2" y="18" width="6" height="4" color="#808080" fill="currentColor"/><path d="M12 20h8" fill="none" stroke="white" stroke-width="2"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 15, 5)[0].should be_close(128, 1)
    pixel(image, 22, 5)[0].should eq(0)
    pixel(image, 22, 5)[2].should be_close(128, 1)
    pixel(image, 22, 5)[3].should be_close(128, 1) # overlapping children composed before opacity
    pixel(image, 2, 5)[3].should eq(0)             # centered meet alignment
    pixel(image, 15, 20)[0].should be_close(55, 1)
    pixel(image, 28, 20)[3].should eq(255)
  end
end

it "honors SVG aspect alignment and viewport clipping" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="16" height="8" viewBox="0 0 8 8" preserveAspectRatio="xMaxYMin slice"><rect width="4" height="8" fill="red"/><rect x="4" width="4" height="8" fill="blue"/><rect x="8" width="4" height="8" fill="white"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, G::RenderTarget.new(24, 16), samples: 1))
    pixel(image, 2, 2).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 12, 2).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 20, 2)[3].should eq(0)
    pixel(image, 2, 12)[3].should eq(0)
    none = Garnet::SVG::Document.parse(%(<svg width="16" height="8" viewBox="0 0 8 8" preserveAspectRatio="none"><circle cx="4" cy="4" r="3" fill="blue"/></svg>))
    image = renderer.readback(renderer.render(none.drawing, none.target, samples: 1))
    pixel(image, 4, 4)[2].should eq(255)
    pixel(image, 8, 0)[3].should eq(0)
  end
end

it "composes loaded SVG pictures inside scene transforms and recorder layers" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="8" height="8"><g opacity="0.5"><rect width="8" height="8" fill="red"/></g></svg>))
    entity = Garnet::Entity.new
    entity << C::Picture.new(document.drawing)
    entity << S::Transform.new(x: 4_f32, y: 2_f32, scale_x: 2_f32, scale_y: 2_f32)
    entity << C::Layer.new(0.5_f32)
    scene = Garnet::Scene.new.extract(entity)
    drawing = G::Drawing.record do |r|
      r.translate(2_f32, 2_f32)
      r.draw(scene)
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 24), samples: 1))
    pixel(image, 8, 6)[0].should be_close(64, 2)
    pixel(image, 8, 6)[3].should be_close(64, 2)
    pixel(image, 3, 3)[3].should eq(0)
    pixel(image, 24, 6)[3].should eq(0)
  end
end

it "renders SVG instances with independent styles, nested placement and group opacity" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="48" height="24"><use href="#tile" transform="scale(2)" x="2" y="2" fill="red" opacity="0.5"/><use href="#nested" x="28" y="4" fill="blue"/><defs fill="yellow"><g id="tile"><rect width="6" height="6"/><rect x="3" width="6" height="6"/></g><use id="nested" href="#tile" x="2"/></defs></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 6, 6)[0].should be_close(128, 1)
    pixel(image, 12, 6)[3].should be_close(128, 1)
    pixel(image, 32, 6).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 1, 1)[3].should eq(0)
    pixel(image, 26, 6)[3].should eq(0)
  end
end

it "renders nested SVG viewports and clipped symbol instances" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="48" height="20"><defs><symbol id="tile" viewBox="0 0 10 10"><rect width="20" height="10" fill="red"/></symbol><clipPath id="half" clipPathUnits="objectBoundingBox"><rect width=".5" height="1"/></clipPath></defs><svg x="2" y="2" width="12" height="8" viewBox="0 0 6 4" preserveAspectRatio="none"><rect width="12" height="4" fill="blue"/></svg><use href="#tile" x="20" y="2" width="20" height="10" clip-path="url(#half)"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 3, 3).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 13, 3).should eq([0_u8, 0_u8, 255_u8, 255_u8])
    pixel(image, 15, 3)[3].should eq(0) # nested viewport clips overflowing geometry
    pixel(image, 26, 4).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 34, 4).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 36, 4)[3].should eq(0) # object-relative clip uses mapped symbol geometry
    pixel(image, 41, 4)[3].should eq(0) # symbol viewport clips overflowing geometry
  end
end

it "renders resolved SVG images with intrinsic aspect mapping and viewport clipping" do
  with_renderer do |renderer|
    texture = G::Texture.new(G::Image.new(2, 1, Bytes[255, 0, 0, 255, 255, 0, 0, 255]))
    resolver = ->(href : String) do
      raise ArgumentError.new("Unexpected fixture image") unless href == "fixture.png"
      texture
    end
    document = Garnet::SVG::Document.parse(%(<svg width="20" height="16"><image href="fixture.png" x="2" y="2" width="12" height="12"/></svg>), image_resolver: resolver)
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 3, 3)[3].should eq(0)
    pixel(image, 3, 6).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 13, 10).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 15, 6)[3].should eq(0)
  end
end

it "renders SVG gradients in their declared color space with straight alpha" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="12" height="8"><defs><linearGradient id="s" gradientUnits="userSpaceOnUse" x1=".5" x2="2.5"><stop stop-color="black"/><stop offset="1" stop-color="white"/></linearGradient><linearGradient id="l" href="#s" color-interpolation="linearRGB"/><linearGradient id="a" gradientUnits="userSpaceOnUse" x1=".5" x2="2.5"><stop stop-color="red"/><stop offset="1" stop-color="blue" stop-opacity="0"/></linearGradient></defs><rect width="4" height="4" fill="url(#s)"/><rect transform="translate(4)" width="4" height="4" fill="url(#l)"/><rect transform="translate(8)" width="4" height="4" fill="url(#a)"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 1, 1)[0].should be_close(55, 1)
    pixel(image, 5, 1)[0].should be_close(128, 1)
    pixel(image, 9, 1)[0].should be_close(27, 1)
    pixel(image, 9, 1)[2].should be_close(27, 1)
    pixel(image, 9, 1)[3].should be_close(128, 1)
  end
end

it "renders SVG object-relative radial paints and transformed repeating strokes" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="40" height="24"><defs><radialGradient id="r" color-interpolation="linearRGB"><stop stop-color="white"/><stop offset="1" stop-color="black"/></radialGradient><linearGradient id="s" gradientUnits="userSpaceOnUse" x2="4" gradientTransform="translate(.5)" spreadMethod="repeat" color-interpolation="linearRGB"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient></defs><rect x="2" y="2" width="20" height="10" fill="url(#r)"/><path d="M2 18H38" fill="none" stroke="url(#s)" stroke-width="4"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 11, 6)[0].should be > 220
    pixel(image, 3, 6)[0].should be < 50
    pixel(image, 1, 6)[3].should eq(0)
    # Avoid the discontinuous repeat seam; interpolated coordinates can round to either side.
    pixel(image, 5, 18)[0].should be_close(191, 1)
    pixel(image, 6, 18)[0].should be_close(128, 1)
    4.times { |channel| pixel(image, 6, 18)[channel].to_i.should be_close(pixel(image, 10, 18)[channel].to_i, 1) }
  end
end

it "renders SVG focal-circle gradients through the generic gradient path" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="48" height="32"><defs><radialGradient id="r" gradientUnits="userSpaceOnUse" fx="8" fy="16" fr="2" cx="32" cy="16" r="2"><stop stop-color="white"/><stop offset="1" stop-color="white"/></radialGradient></defs><rect width="48" height="32" fill="url(#r)"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 20, 16)[3].should eq(255)
    pixel(image, 20, 24)[3].should eq(0)
  end
end

it "renders SVG vector pattern paint servers as retained offscreen tiles" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="16" height="8"><defs><pattern id="p" patternUnits="userSpaceOnUse" width="4" height="4"><rect width="2" height="4" fill="red"/></pattern></defs><rect width="16" height="8" fill="url(#p)"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 0, 2).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 2, 2)[3].should eq(0)
    pixel(image, 4, 2).should eq(pixel(image, 0, 2))
  end
end

it "renders sequential SVG filters and scales drawing-unit blur with its picture" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="16" height="16"><defs><filter id="f" filterUnits="userSpaceOnUse" x="4" y="4" width="8" height="8"><feColorMatrix type="matrix" values="0 0 0 0 0  0 0 0 0 1  0 0 0 0 0  0 0 0 1 0" result="green"/><feGaussianBlur in="green" stdDeviation="1"/></filter></defs><rect x="6" y="6" width="4" height="4" fill="red" filter="url(#f)"/></svg>))
    base = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(base, 8, 8)[1].should be > 220
    pixel(base, 8, 8)[0].should eq(0)
    pixel(base, 3, 8)[3].should eq(0)
    scaled_drawing = G::Drawing.record do |canvas|
      canvas.scale(2_f32, 2_f32)
      canvas.draw(document.drawing)
    end
    scaled = renderer.readback(renderer.render(scaled_drawing, G::RenderTarget.new(32, 32), samples: 1))
    pixel(scaled, 8, 16)[3].to_i.should be_close(pixel(base, 4, 8)[3].to_i, 4)
    pixel(scaled, 16, 16)[1].should be > 220
  end
end

it "renders SVG clip geometry independent of paint, including nested clips and even-odd holes" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="32" height="24"><defs><clipPath id="outer" display="none"><rect x="2" y="2" width="20" height="20"/></clipPath><clipPath id="c" clip-path="url(#outer)"><path d="M0 0H24V24H0Z M6 6H18V18H6Z" clip-rule="evenodd" fill="none" opacity="0"/><rect x="8" y="8" width="4" height="4" fill="transparent"/></clipPath></defs><g clip-path="url(#c)" opacity=".5"><rect width="32" height="24" fill="red"/><rect x="10" width="22" height="24" fill="blue"/></g></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 3, 3)[0].to_i.should be_close(128, 1)
    pixel(image, 1, 3)[3].should eq(0)
    pixel(image, 7, 7)[3].should eq(0)
    pixel(image, 9, 9)[0].to_i.should be_close(128, 1)
    pixel(image, 11, 9)[2].to_i.should be_close(128, 1)
    pixel(image, 11, 9)[3].to_i.should be_close(128, 1)
    pixel(image, 23, 3)[3].should eq(0)
  end
end

it "renders object-relative SVG clips using group geometry before clipping and paint" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="40" height="24"><defs><clipPath id="c" clipPathUnits="objectBoundingBox"><rect width=".5" height="1"/></clipPath><rect id="r" width="10" height="10"/></defs><g transform="translate(2 2)" clip-path="url(#c)"><use href="#r" fill="red"/><rect x="10" width="20" height="10" fill="blue"/><rect x="30" width="6" height="10" fill="none"/></g></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 5, 5)[0].should eq(255)
    pixel(image, 18, 5)[2].should eq(255)
    pixel(image, 21, 5)[3].should eq(0)
  end
end

it "renders SVG alpha, linear luminance and sRGB luminance masks with explicit regions" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="32" height="12"><defs fill="#808080"><mask id="s" maskUnits="userSpaceOnUse" x="0" y="0" width="6" height="8"><rect width="8" height="8"/></mask><mask id="l" color-interpolation="linearRGB"><rect width="8" height="8"/></mask><mask id="a" mask-type="alpha" display="none" opacity="0"><rect width="8" height="8" opacity=".5" fill="black"/></mask></defs><rect width="8" height="8" mask="url(#s)" fill="white"/><rect transform="translate(10)" width="8" height="8" mask="url(#l)" fill="white"/><rect transform="translate(20)" width="8" height="8" mask="url(#a)" fill="white"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 2, 2)[3].to_i.should be_close(128, 1)
    pixel(image, 7, 2)[3].should eq(0)
    pixel(image, 12, 2)[3].to_i.should be_close(55, 1)
    pixel(image, 22, 2)[3].to_i.should be_close(128, 1)
  end
end

it "inverts sRGB luminance coverage after unpremultiplying translucent mask colors" do
  with_renderer do |renderer|
    mask = G::Drawing.record { |r| r.fill(V::Path.rect(0, 0, 8, 8), Garnet::Color.new(0.21586_f32, 0.21586_f32, 0.21586_f32, 0.5_f32)) }
    drawing = G::Drawing.record do |r|
      r.layer(mask: mask, mask_mode: G::MaskMode::LuminanceSRGB, inverted: true) do
        r.fill(V::Path.rect(0, 0, 16, 8), Garnet::Color::WHITE)
      end
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(16, 8), samples: 1))
    pixel(image, 3, 3)[3].to_i.should be_close(191, 2)
    pixel(image, 12, 3)[3].should eq(255)
  end
end

it "combines SVG clip instances, object-relative mask contents and gradient mask paint" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="32" height="20"><defs><rect id="shape" width="12" height="12" fill="none" opacity="0"/><clipPath id="c"><use href="#shape" x="2" y="2"/></clipPath><linearGradient id="fade"><stop stop-color="white"/><stop offset="1" stop-color="white" stop-opacity="0"/></linearGradient><mask id="m" maskContentUnits="objectBoundingBox" mask-type="alpha" x="0" y="0" width=".75" height="1"><rect width="1" height="1" fill="url(#fade)"/></mask></defs><g transform="translate(4 2)" clip-path="url(#c)" mask="url(#m)"><rect width="16" height="16" fill="red"/><rect x="8" width="8" height="16" fill="blue"/></g></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 8, 6)[0].to_i.should be_close(183, 2)
    pixel(image, 14, 6)[2].to_i.should be_close(88, 2)
    pixel(image, 5, 6)[3].should eq(0)
    pixel(image, 17, 6)[3].should eq(0)
    pixel(image, 8, 3)[3].should eq(0)
  end
end

it "uses geometry bounds for object-relative clips on hidden clip resources" do
  with_renderer do |renderer|
    document = Garnet::SVG::Document.parse(%(<svg width="16" height="12"><defs><clipPath id="half" clipPathUnits="objectBoundingBox"><rect width=".5" height="1"/></clipPath><clipPath id="shape" display="none" clip-path="url(#half)"><rect x="2" y="2" width="12" height="8"/></clipPath></defs><rect width="16" height="12" clip-path="url(#shape)" fill="red"/></svg>))
    image = renderer.readback(renderer.render(document.drawing, document.target, samples: 1))
    pixel(image, 4, 4)[0].should eq(255)
    pixel(image, 10, 4)[3].should eq(0)
  end
end

it "renders trimmed disconnected paths without bridges and samples motion along curves" do
  with_renderer do |renderer|
    path = V::Path.build { |p| p.move_to(2, 4); p.line_to(14, 4); p.move_to(20, 4); p.line_to(32, 4) }
    arc = V::Path.build { |p| p.arc(16, 20, 8, ::Math::PI, 2*::Math::PI) }.measure(tolerance: 0.005)
    point = arc.sample(arc.length/2).not_nil!.point
    drawing = G::Drawing.record do |r|
      r.stroke(path.measure.trim(4, 20), Garnet::Color::WHITE, V::Stroke.new(width: 2.0))
      r.stroke(arc.trim(0, arc.length/2), Garnet::Color::WHITE, V::Stroke.new(width: 2.0))
      r.fill(V::Path.circle(point[0], point[1], 2), Garnet::Color::WHITE)
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(36, 32), samples: 1))
    pixel(image, 8, 4)[3].should eq(255)
    pixel(image, 17, 4)[3].should eq(0)
    pixel(image, 24, 4)[3].should eq(255)
    pixel(image, 30, 4)[3].should eq(0)
    pixel(image, 16, 12)[3].should eq(255)
    pixel(image, 24, 20)[3].should eq(0)
  end
end

it "renders native Boolean geometry and triangulated holes through ordinary materials" do
  with_renderer do |renderer|
    ring = V::Clipper.combine(V::Path.rect(4, 4, 48, 48), V::Path.circle(28, 28, 12), :difference)
    drawing = G::Drawing.record do |c|
      c.draw(V::Clipper::Shape.new(ring, Garnet::Color::WHITE))
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(64, 64)))
    pixel(image, 8, 8).should eq([255_u8, 255_u8, 255_u8, 255_u8])
    pixel(image, 28, 28).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    pixel(image, 60, 28)[3].should eq(0)
  end
end

it "renders concentric, focal and shrinking two-circle gradients" do
  with_renderer do |renderer|
    stops = [G::GradientStop.new(0, Garnet::Color::BLACK), G::GradientStop.new(1, Garnet::Color::WHITE)]
    [{16, 16, 4, 16, 16, 12}, {16, 16, 12, 16, 16, 4}, {12, 16, 0, 16, 16, 12}].each do |circle|
      gradient = G::TwoCircleGradient.new(*circle, stops)
      drawing = G::Drawing.record { |c| c.draw(V::Shape.new(V::Path.rect(0, 0, 32, 32), gradient)) }
      image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 32), samples: 1))
      qx, qy = 24.5 - circle[0], 16.5 - circle[1]
      dx, dy, dr = circle[3] - circle[0], circle[4] - circle[1], circle[5] - circle[2]
      a = (dx*dx + dy*dy - dr*dr).to_f64
      b = -2.0*(qx*dx + qy*dy + circle[2]*dr)
      c0 = qx*qx + qy*qy - circle[2]*circle[2]
      roots = [(-b + Math.sqrt(b*b - 4*a*c0))/(2*a), (-b - Math.sqrt(b*b - 4*a*c0))/(2*a)]
      t = roots.select { |v| circle[2] + v*dr >= 0 }.max.clamp(0.0, 1.0)
      pixel(image, 24, 16)[0].to_i.should be_close((255*t).round, 2)
    end
  end
end

it "filters mixed groups in sequence with transparent blur borders" do
  with_renderer do |renderer|
    matrix = G::ColorMatrix.new([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0].map(&.to_f32))
    chain = G::EffectChain.new([matrix.as(G::ImageEffect), G::GaussianBlur.new(2).as(G::ImageEffect)])
    drawing = G::Drawing.record do |c|
      c.effects(chain) do
        c.draw(V::Shape.new(V::Path.rect(12, 12, 8, 8), Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)))
      end
    end
    [1, 2].each do |samples|
      image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 32), samples: samples))
      center = pixel(image, 16, 16)
      center[0].should eq(0)
      center[1].should be > 210
      center[1].should eq(center[3])
      pixel(image, 10, 16)[3].should be > 15
      pixel(image, 0, 0)[3].should eq(0)
    end
  end
end

it "blends isolated groups with the captured backdrop and preserves transparent pixels" do
  with_renderer do |renderer|
    G::BlendMode.values.each do |mode|
      drawing = G::Drawing.record do |c|
        c.draw(V::Shape.new(V::Path.rect(0, 0, 16, 16), Garnet::Color.new(0.25_f32, 0.25_f32, 0.25_f32, 1_f32)))
        c.blend(mode) { c.draw(V::Shape.new(V::Path.rect(8, 0, 16, 16), Garnet::Color.new(0.75_f32, 0.75_f32, 0.75_f32, 1_f32))) }
      end
      image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 16), samples: 1))
      pixel(image, 4, 8)[0].to_i.should be_close(64, 1)
      pixel(image, 20, 8)[0].to_i.should be_close(191, 1)
      pixel(image, 28, 8)[3].should eq(0)
      expected = case mode
                 when .multiply?                   then 48
                 when .screen?                     then 207
                 when .additive?                   then 255
                 when .overlay?                    then 96
                 when .darken?                     then 64
                 when .lighten?                    then 191
                 when .color_dodge?                then 255
                 when .color_burn?                 then 0
                 when .hard_light?                 then 159
                 when .soft_light?                 then 96
                 when .difference?                 then 127
                 when .exclusion?                  then 159
                 when .hue?, .saturation?, .color? then 64
                 else                                   191
                 end
      pixel(image, 12, 8)[0].to_i.should be_close(expected, 2)
    end
  end
end

it "extracts ECS effect and blend components on nested mixed containers" do
  root = Garnet::Entity.new
  child = Garnet::Entity.new
  child << C::Drawable.new(V::Shape.new(V::Path.rect(4, 4, 12, 12), Garnet::Color::WHITE))
  child << C::Effects.new(G::EffectChain.new([G::GaussianBlur.new(1).as(G::ImageEffect)]))
  child << C::Layer.new(0.5_f32)
  child << C::Blend.new(:screen)
  root << child
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(Garnet::Scene.new.extract(root), G::RenderTarget.new(24, 24)))
    pixel(image, 10, 10)[3].to_i.should be_close(128, 1)
    pixel(image, 3, 10)[3].should be > 0
  end
end

it "blends partial alpha and chromatic nonseparable colors in linear space" do
  with_renderer do |renderer|
    [:multiply, :hue, :saturation, :color, :luminosity].each do |symbol|
      mode = G::BlendMode.parse(symbol.to_s)
      alpha = mode.multiply? ? 0.5_f32 : 1_f32
      drawing = G::Drawing.record do |c|
        c.draw(V::Shape.new(V::Path.rect(0, 0, 8, 8), Garnet::Color.new(0_f32, 0_f32, 1_f32, alpha)))
        c.blend(mode) { c.draw(V::Shape.new(V::Path.rect(0, 0, 8, 8), Garnet::Color.new(1_f32, 0_f32, 0_f32, alpha))) }
      end
      value = pixel(renderer.readback(renderer.render(drawing, G::RenderTarget.new(8, 8))), 4, 4)
      expected = if mode.multiply?
                   [64, 0, 64, 192]
                 elsif mode.saturation?
                   [0, 0, 255, 255]
                 elsif mode.luminosity?
                   [54, 54, 255, 255]
                 else
                   [94, 0, 0, 255]
                 end
      value.zip(expected).each { |actual, wanted| actual.to_i.should be_close(wanted, 2) }
    end
  end
end

it "renders zero-length dash caps and excludes points outside a gradient cone" do
  with_renderer do |renderer|
    stops = [G::GradientStop.new(0, Garnet::Color::WHITE), G::GradientStop.new(1, Garnet::Color::WHITE)]
    drawing = G::Drawing.record do |c|
      path = V::Path.build { |p| p.move_to(8, 8); p.line_to(40, 8) }
      c.draw(V::StrokedShape.new(path, Garnet::Color::WHITE, V::Stroke.new(width: 4.0, cap: :round, dashes: [0.0, 16.0])))
      c.draw(V::Shape.new(V::Path.rect(0, 16, 48, 32), G::TwoCircleGradient.new(8, 32, 2, 32, 32, 2, stops)))
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(48, 48)))
    pixel(image, 8, 8)[3].should eq(255)
    pixel(image, 16, 8)[3].should eq(0)
    pixel(image, 40, 8)[3].should eq(255)
    pixel(image, 20, 32)[3].should eq(255)
    pixel(image, 20, 40)[3].should eq(0)
  end
end

it "keeps non-scaling stroke widths in output pixels under nested nonuniform transforms" do
  with_renderer do |renderer|
    path = V::Path.build { |p| p.move_to(2, 10); p.line_to(10, 10) }
    drawing = G::Drawing.record do |c|
      c.scale(3_f32, 2_f32)
      c.draw(V::StrokedShape.new(path, Garnet::Color::WHITE, V::Stroke.new(width: 4.0, non_scaling: true)))
    end
    [1, 2].each do |samples|
      image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(40, 40), samples: samples))
      pixel(image, 10, 20)[3].should eq(255)
      pixel(image, 10, 21)[3].should eq(255)
      pixel(image, 10, 22)[3].should eq(0)
      pixel(image, 10, 17)[3].should eq(0)
    end
  end
end

it "renders shaped glyph outlines with counters through mixed composition" do
  font = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
  run = font.shape("O", 32_f32)
  with_renderer do |renderer|
    drawing = G::Drawing.record do |c|
      c.translate(8_f32, 36_f32)
      c.layer(opacity: 0.5_f32) { c.draw(run.drawing) }
    end
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(48, 48)))
    box = run.bounds.not_nil!
    center_x = ((box[0] + box[2])/2 + 8).to_i
    center_y = ((box[1] + box[3])/2 + 36).to_i
    pixel(image, center_x, center_y)[3].should eq(0)
    row = (8...40).map { |x| pixel(image, x, center_y)[3] }
    row.max.to_i.should be_close(128, 1)
    row.count { |alpha| alpha > 0 }.should be > 3
  end
end

it "paints across a complete glyph run and renders Arabic through scene drawables" do
  font = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
  run = font.shape("OO", 32_f32)
  gradient = G::LinearGradient.new(0, 0, run.advance_x, 0, [G::GradientStop.new(0, Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)), G::GradientStop.new(1, Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32))])
  arabic = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::ARABIC)).shape("سلام", 24_f32, direction: :rtl, script: "Arab", language: "ar")
  root = Garnet::Entity.new
  root << C::Drawable.new(arabic.primitive)
  root << S::Transform.new(x: 4_f32, y: 28_f32)
  with_renderer do |renderer|
    drawing = G::Drawing.record { |c| c.translate(4_f32, 32_f32); c.draw(run.drawing(gradient)) }
    image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(64, 40)))
    row_y = (32 + run.bounds.not_nil![1]/2).to_i
    colored = (0...64).select { |x| pixel(image, x, row_y)[3] > 200 }
    colored.size.should be > 5
    left, right = pixel(image, colored.first, row_y), pixel(image, colored.last, row_y)
    left[0].should be > right[0]
    left[2].should be < right[2]
    arabic_image = renderer.readback(renderer.render(Garnet::Scene.new.extract(root), G::RenderTarget.new(64, 40)))
    alpha = (0...40).sum { |y| (0...64).count { |x| pixel(arabic_image, x, y)[3] > 0 } }
    alpha.should be > 50
  end
end

it "renders wrapped mixed-direction paragraphs through ordinary scene drawables" do
  sans = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
  arabic = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::ARABIC))
  family = Garnet::Text::FontFamily.new([sans.as(Garnet::Text::Font), arabic.as(Garnet::Text::Font)])
  paragraph = Garnet::Text::Paragraph.layout("A سلام line\nsecond line", family,
    Garnet::Text::ParagraphStyle.new(size: 14_f32, width: 56_f32, wrap: :grapheme, language: "ar"))
  paragraph.lines.size.should be >= 3
  root = Garnet::Entity.new
  root << S::Transform.new(x: 3_f32, y: 1_f32)
  root << C::Drawable.new(paragraph.primitive(Garnet::Color::WHITE))
  with_renderer do |renderer|
    image = renderer.readback(renderer.render(Garnet::Scene.new.extract(root), G::RenderTarget.new(64, 64)))
    upper = (0...24).sum { |y| (0...64).count { |x| pixel(image, x, y)[3] > 0 } }
    lower = (24...64).sum { |y| (0...64).count { |x| pixel(image, x, y)[3] > 0 } }
    upper.should be > 10
    lower.should be > 10
  end
end

it "displaces the preceding backdrop in place using alpha coverage and output pixels" do
  drawing = G::Drawing.record do |canvas|
    canvas.draw(V::Shape.new(V::Path.rect(0, 0, 16, 16), Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)))
    canvas.draw(V::Shape.new(V::Path.rect(16, 0, 16, 16), Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)))
    canvas.displace(12_f32, 0_f32) do
      canvas.draw(V::Shape.new(V::Path.rect(7, 2, 5, 5), Garnet::Color.new(1_f32, 0.5_f32, 0_f32, 1_f32)))
      canvas.draw(V::Shape.new(V::Path.rect(7, 9, 5, 5), Garnet::Color.new(1_f32, 0.5_f32, 0_f32, 0.5_f32)))
    end
  end
  with_renderer do |renderer|
    [1, 2].each do |samples|
      image = renderer.readback(renderer.render(drawing, G::RenderTarget.new(32, 16), samples: samples))
      pixel(image, 3, 4).should eq([255_u8, 0_u8, 0_u8, 255_u8])
      pixel(image, 9, 4).should eq([0_u8, 0_u8, 255_u8, 255_u8])
      color = pixel(image, 9, 11)
      color[0].to_i.should be_close(128, 1)
      color[2].to_i.should be_close(128, 1)
      color[3].should eq(255)
      renderer.transient_active_bytes.should eq(0)
    end
  end
end

it "displaces the backdrop with an animated Effekseer sprite on a scaled view" do
  texture = G::Texture.new(G::Image.new(1, 1, Bytes[255, 128, 0, 255], color_space: G::ColorSpace::Linear))
  fixture = sibling_fixture("garnet-effekseer", "effekseer", "spec/fixtures/Benediction_Distortion_Sprite.efk")
  asset = Garnet::Effekseer::Asset.with_textures(File.read(fixture).to_slice) { |_, _| texture }
  instance = asset.instantiate(seed: 17)
  begin
    11.times { instance.advance(1_f32 / 60_f32) }
    frame = instance.snapshot
  ensure
    instance.close
  end
  particle = frame.particles.first
  center_x = (particle.positions[0] + particle.positions[6]) / 2
  center_y = (particle.positions[1] + particle.positions[7]) / 2
  coverage = (particle.colors[0] & 255_u32).to_i
  drawing = G::Drawing.record do |canvas|
    canvas.draw(V::Shape.new(V::Path.rect(0, 0, 128, 66), Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)))
    canvas.draw(V::Shape.new(V::Path.rect(0, 66, 128, 62), Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32)))
    canvas.translate(64_f32, 64_f32)
    canvas.scale(5_f32, 5_f32)
    canvas.translate(-center_x, -center_y)
    canvas.draw(G::Drawing.new([frame.drawing.first]))
  end

  with_renderer do |renderer|
    target = G::RenderTarget.new(128, 128)
    image = renderer.readback(renderer.render(drawing, target, samples: 1))
    outside = pixel(image, 5, 64)
    outside.should eq([255_u8, 0_u8, 0_u8, 255_u8])
    inside = pixel(image, 64, 64)
    inside[0].to_i.should be_close(255 - coverage, 2)
    inside[2].to_i.should be_close(coverage, 2)
    inside[3].should eq(255)
  end
end

it "renders emissive materials in darkness and responds to metallic roughness" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  target = G::RenderTarget.new(33, 33)
  projection = m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32)
  plane = m.identity.translate(-1_f32, 1_f32, -2_f32).scale(2_f32, 2_f32, 1_f32)
  darkness = G::Environment3D.new(ambient: Garnet::Color::BLACK)
  lit = G::Environment3D.new(ambient: Garnet::Color::BLACK,
    lights: [G::Light3D.directional(v.new(0_f32, 0_f32, 1_f32), intensity: 0.3_f32)])
  with_renderer do |renderer|
    sample = ->(physical : G::PhysicalMaterial3D, environment : G::Environment3D) do
      material = G::Material3D.new(tint: Garnet::Color.new(0.5_f32, 0.1_f32, 0.03_f32, 1_f32), physical: physical)
      draw = G::Draw3D.new(G::Mesh3D::PLANE, plane, material: material)
      frame = G::Frame3D.new([draw], projection, target, environment: environment)
      pixel(renderer.readback(renderer.render(frame)), 16, 16)
    end
    emission = Garnet::Color.new(0.2_f32, 0.1_f32, 0_f32, 1_f32)
    sample.call(G::PhysicalMaterial3D.new(emission: emission), darkness)[0].to_i.should be_close(51, 1)
    polished = sample.call(G::PhysicalMaterial3D.new(metallic: 1_f32, roughness: 0.3_f32), lit)
    rough = sample.call(G::PhysicalMaterial3D.new(metallic: 1_f32, roughness: 0.9_f32), lit)
    polished[0].should be > rough[0]
  end
end

it "applies normal, metallic roughness, occlusion and emissive texture maps" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  target = G::RenderTarget.new(33, 33)
  projection = m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32)
  plane = m.identity.translate(-1_f32, 1_f32, -2_f32).scale(2_f32, 2_f32, 1_f32)
  texture = ->(r : UInt8, g : UInt8, b : UInt8) {
    G::MaterialMap3D.new(G::Texture.new(G::Image.new(1, 1, Bytes[r, g, b, 255_u8], color_space: G::ColorSpace::Linear)))
  }
  direct = G::Environment3D.new(ambient: Garnet::Color::BLACK,
    lights: [G::Light3D.directional(v.new(0_f32, 0_f32, 1_f32), intensity: 0.6_f32)])
  ambient = G::Environment3D.new(ambient: Garnet::Color::WHITE)
  with_renderer do |renderer|
    sample = ->(physical : G::PhysicalMaterial3D, environment : G::Environment3D) do
      material = G::Material3D.new(tint: Garnet::Color.new(0.2_f32, 0.2_f32, 0.2_f32, 1_f32), physical: physical)
      draw = G::Draw3D.new(G::Mesh3D::PLANE, plane, material: material)
      pixel(renderer.readback(renderer.render(G::Frame3D.new([draw], projection, target, environment: environment))), 16, 16)
    end
    neutral = G::PhysicalMaterial3D.new(metallic: 0_f32, roughness: 1_f32)
    sample.call(G::PhysicalMaterial3D.new(normal_map: texture.call(255_u8, 128_u8, 128_u8)), direct)[0].should be < sample.call(neutral, direct)[0]
    sample.call(G::PhysicalMaterial3D.new(metallic: 1_f32, metallic_roughness_map: texture.call(0_u8, 255_u8, 0_u8)), ambient)[0].should eq(51_u8)
    sample.call(G::PhysicalMaterial3D.new(occlusion_map: texture.call(0_u8, 255_u8, 255_u8)), ambient)[0].should eq(0_u8)
    emissive = G::PhysicalMaterial3D.new(emission: Garnet::Color::WHITE, emissive_map: texture.call(0_u8, 0_u8, 80_u8))
    sample.call(emissive, G::Environment3D.new(ambient: Garnet::Color::BLACK)).should eq([0_u8, 0_u8, 80_u8, 255_u8])
  end
end

it "lights a physical material with an image-derived diffuse probe" do
  m = Garnet::Math::Mat4
  source = G::Image.new(8, 4, [64_u8, 128_u8, 0_u8, 255_u8] * 32, color_space: G::ColorSpace::Linear)
  probe = G::DiffuseProbe3D.from_equirectangular(source)
  lighting = G::Environment3D.new(ambient: Garnet::Color::BLACK, diffuse_probe: probe)
  plane = m.identity.translate(-1_f32, 1_f32, -2_f32).scale(2_f32, 2_f32, 1_f32)
  material = G::Material3D.new(physical: G::PhysicalMaterial3D.new)
  draw = G::Draw3D.new(G::Mesh3D::PLANE, plane, material: material)
  frame = G::Frame3D.new([draw], m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32),
    G::RenderTarget.new(33, 33), environment: lighting)
  with_renderer do |renderer|
    pixel(renderer.readback(renderer.render(frame)), 16, 16).should eq([64_u8, 128_u8, 0_u8, 255_u8])
  end
end

it "captures nested entity pixels in local coordinates and reuses a live viewport in another scene" do
  with_renderer do |renderer|
    world = Garnet::World.new
    root = world.create
    viewport = world.create(root)
    viewport << C::Viewport.new(16, 16)
    viewport << S::Transform.new(x: 100_f32)
    nested = world.create(viewport)
    nested << C::Viewport.new(8, 8)
    child = world.create(nested)
    child << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 8, 8), Garnet::Color::WHITE))
    scene = Garnet::Scene.new
    capture = scene.capture(renderer, viewport)
    pixel(capture, 4, 4).should eq([255_u8, 255_u8, 255_u8, 255_u8])
    pixel(capture, 14, 14).should eq([0_u8, 0_u8, 0_u8, 0_u8])

    other = Garnet::Entity.new
    other << S::Transform.new(x: 2_f32, y: 2_f32, scale_x: 16_f32, scale_y: 16_f32)
    other << C::Surface.new(viewport)
    target = G::RenderTarget.new(20, 20)
    # Capture the containing scene so the Surface entity's own scale applies.
    composition = Garnet::Entity.new
    composition << other
    pixel(scene.capture(renderer, composition, target), 6, 6).should eq([255_u8, 255_u8, 255_u8, 255_u8])
    child << C::Drawable.new(V::Shape.new(V::Path.rect(0, 0, 8, 8), Garnet::Color::BLACK))
    pixel(scene.capture(renderer, composition, target), 6, 6).should eq([0_u8, 0_u8, 0_u8, 255_u8])
    pixel(scene.capture(renderer, child, G::RenderTarget.new(8, 8)), 4, 4).should eq([0_u8, 0_u8, 0_u8, 255_u8])
  end
end

it "captures a 3D entity through a world camera without including its siblings" do
  with_renderer do |renderer|
    world = Garnet::World.new
    camera = world.create
    camera << S::Camera3D.orthographic(2_f32)
    root = world.create
    object = world.create(root)
    sibling = world.create(root)
    red = Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32)
    object << S::Transform3D.new(Garnet::Math::Mat4.identity.translate(-1_f32, 1_f32, -2_f32))
    object << S::MeshDrawable3D.new(G::Mesh3D::PLANE, G::Material3D.new(tint: red, unlit: true))
    sibling << S::Transform3D.new(Garnet::Math::Mat4.identity.translate(0_f32, 1_f32, -2_f32))
    sibling << S::MeshDrawable3D.new(G::Mesh3D::PLANE, G::Material3D.new(unlit: true))
    scene = Garnet::Scene.new
    image = scene.capture(renderer, object, camera, G::RenderTarget.new(16, 16))
    pixel(image, 4, 4).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 12, 4).should eq([0_u8, 0_u8, 0_u8, 0_u8])
  end
end

it "updates a portable dynamic texture in place using top-down strided rows" do
  with_renderer do |renderer|
    texture = renderer.dynamic_texture(2, 2)
    native = renderer.prepare(texture)
    renderer.update_texture(texture, Bytes[0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255])
    renderer.update_texture(texture, Bytes[255, 0, 0, 255, 17, 0, 255, 0, 255], x: 1, width: 1, height: 2, stride: 5)
    renderer.prepare(texture).should be(native)
    image = renderer.readback(texture)
    pixel(image, 0, 0).should eq([0_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 1, 0).should eq([255_u8, 0_u8, 0_u8, 255_u8])
    pixel(image, 1, 1).should eq([0_u8, 255_u8, 0_u8, 255_u8])
    expect_raises(ArgumentError) { renderer.update_texture(texture, Bytes.new(4), y: 2, width: 1, height: 1) }
  end
end

it "publishes a dynamic revision while scene and manual draws keep sampling the live texture" do
  with_renderer do |renderer|
    texture = renderer.dynamic_texture(1, 2)
    first = Bytes[171, 35, 63, 128, 18, 74, 201, 255]
    renderer.update_texture(texture, first)
    pinned = renderer.pin_texture(texture)
    record = ->(input : G::Texture) { G::Drawing.record { |canvas| canvas.draw_image(G::TextureRegion.new(input), 1_f32, 2_f32) } }
    published = record.call(pinned)
    live = record.call(texture)
    target = G::RenderTarget.new(1, 2)
    render = ->(drawing : G::Drawing) { renderer.readback(renderer.render(drawing, target, samples: 1)).pixels.to_a }
    expected = render.call(live)
    renderer.update_texture(texture, Bytes[0, 255, 0, 255], width: 1, height: 1)
    renderer.readback(pinned).pixels.to_a.should eq(first.to_a)
    pinned.resource.info.should eq(texture.resource.info)
    render.call(published).should eq(expected)
    current = render.call(record.call(texture))
    current.first(4).should eq([0, 255, 0, 255])
    render.call(live).should eq(current)
    root = Garnet::Entity.new
    sprite = Garnet::Entity.new
    sprite << C::Sprite.new(G::TextureRegion.new(texture), width: 1_f32, height: 2_f32)
    root << sprite
    Garnet::Scene.new.capture(renderer, root, target).pixels.to_a.should eq(current)
    expect_raises(ArgumentError) { renderer.update_texture(pinned, first) }
  end
end

# Renders *count* frames, each with its own texture and mesh streams, and
# keeps no reference to any of them.
private def render_throwaway_frames(renderer, count : Int32) : Nil
  count.times do |index|
    image = G::Image.new(8, 8, Bytes.new(8 * 8 * 4, (index % 255).to_u8))
    texture = G::Texture.new(image)
    # draw_image uses Drawing::QUAD. Its streams stay reachable for the
    # process lifetime, so allocate the mesh as well as the image here.
    drawing = G::Drawing.record do |canvas|
      canvas.scale(8_f32, 8_f32)
      canvas.draw_mesh(G::Drawing.quad, G::Material.new(G::TextureRegion.new(texture)))
    end
    renderer.render(drawing, G::RenderTarget.new(8, 8), samples: 1)
  end
end

it "lets the GC reclaim textures and streams its caches hold (cache keys hide addresses)" do
  with_renderer do |renderer|
    renderer.auto_collect_interval = nil
    baseline_textures = renderer.cached_texture_count
    baseline_streams = renderer.cached_stream_count
    baseline_bytes = renderer.cached_resource_bytes
    # A helper proc keeps the throwaway objects out of this frame's stack slots.
    make = -> { render_throwaway_frames(renderer, 200); nil }
    make.call
    renderer.cached_texture_count.should be >= baseline_textures + 150
    renderer.cached_stream_count.should be >= baseline_streams + 3 * 150
    grown = renderer.cached_resource_bytes
    grown.should be > baseline_bytes
    # Conservative scanning may keep a few stragglers alive (stale stack or
    # register words); with address-keyed caches every entry stayed.
    6.times do
      GC.collect
      renderer.collect
    end
    renderer.cached_texture_count.should be < baseline_textures + 20
    renderer.cached_stream_count.should be < baseline_streams + 3 * 20
    renderer.cached_resource_bytes.should be < baseline_bytes + (grown - baseline_bytes) // 10
    renderer.resident_cache_budget = 0_i64
    renderer.cached_resource_bytes.should eq(0_i64)
  end
end

# A 1024² checker of 1-px black and white texels: dozens of texels land on
# each pixel when it is drawn into 24², like a detail atlas on a small
# character. Linear images store the checker as is; sRGB ones too, so their
# correct (linear-light) average is the same grey.
private def mip_checker(color_space : G::ColorSpace, mipmaps : Bool) : G::Texture
  size = 1024
  bytes = Bytes.new(size * size * 4) do |index|
    texel = index // 4
    index % 4 == 3 || (texel % size + texel // size).even? ? 255_u8 : 0_u8
  end
  G::Texture.new(G::Image.new(size, size, bytes, color_space: color_space), mipmaps: mipmaps)
end

private def minified(renderer, texture : G::Texture, sampler : G::Sampler3D) : Array(Int32)
  m = Garnet::Math::Mat4
  draw = G::Draw3D.new(G::Mesh3D::PLANE, m.identity.translate(-1_f32, 1_f32, -2_f32).scale(2_f32, 2_f32, 1_f32),
    material: G::Material3D.new(texture: texture, sampler: sampler, unlit: true))
  frame = G::Frame3D.new([draw], m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32), G::RenderTarget.new(24, 24))
  image = renderer.readback(renderer.render(frame))
  channel_values(image, 0).map(&.to_i)
end

it "averages a minified 1-px checker through generated mipmaps and trilinear filtering" do
  with_renderer do |renderer|
    grey = G::Texture.new(G::Image.new(4, 4, Bytes.new(64) { |i| i % 4 == 3 ? 255_u8 : 128_u8 }, color_space: :linear))
    expected = minified(renderer, grey, G::Sampler3D.new).sum // (24 * 24)
    trilinear = G::Sampler3D.trilinear(anisotropy: 16)
    {G::ColorSpace::Linear, G::ColorSpace::SRGB}.each do |space|
      values = minified(renderer, mip_checker(space, true), trilinear)
      # Every pixel is the averaged grey: linear images average as stored,
      # sRGB ones in linear light (sRGB-space averaging would be far darker).
      values.each { |value| value.should be_close(expected, 4) }
    end
    {mip_checker(G::ColorSpace::Linear, false), mip_checker(G::ColorSpace::Linear, true)}.each_with_index do |texture, index|
      # Without mip levels a mip filter falls back to level 0, and without a
      # mip filter mipmaps are unused: both alias.
      values = minified(renderer, texture, index == 0 ? trilinear : G::Sampler3D.new)
      (values.max - values.min).should be > 60
    end
  end
end

it "allocates a full mip chain, counts it as resident and releases it" do
  with_renderer do |renderer|
    plain = G::Texture.new(G::Image.new(1024, 512, Bytes.new(1024 * 512 * 4), color_space: :linear))
    atlas = G::Texture.new(G::Image.new(1024, 512, Bytes.new(1024 * 512 * 4), color_space: :linear), mipmaps: true)
    before = renderer.cached_resource_bytes
    renderer.prepare(plain).levels.should eq(1)
    renderer.cached_resource_bytes.should eq(before + 1024 * 512 * 4)
    renderer.prepare(atlas).levels.should eq(11)
    renderer.cached_resource_bytes.should eq(before + 1024 * 512 * 4 + G.mip_chain_bytes(1024, 512))
    G.mip_chain_bytes(1024, 512).should eq(1024 * 512 * 4 + 512 * 256 * 4 + 256 * 128 * 4 + 128 * 64 * 4 + 64 * 32 * 4 +
                                           32 * 16 * 4 + 16 * 8 * 4 + 8 * 4 * 4 + 4 * 2 * 4 + 2 * 4 + 4)
    {% if flag?(:composition_metal) || flag?(:composition_vulkan) %}
      renderer.resident_cache_budget = 0_i64
      renderer.cached_resource_bytes.should eq(0)
      renderer.prepare(atlas).levels.should eq(11)
    {% else %}
      renderer.release(atlas)
      2.times { renderer.present(G::Drawing.white, 8, 8) }
      renderer.released_bytes.should eq(G.mip_chain_bytes(1024, 512))
      renderer.prepared?(atlas).should be_false
    {% end %}
  end
end

it "regenerates a streaming texture's mip chain for each published frame" do
  with_renderer do |renderer|
    stream = G::StreamingTexture.new(256, 256, color_space: :linear, mipmaps: true)
    trilinear = G::Sampler3D.trilinear
    [{0_u8, 255_u8}, {255_u8, 255_u8}].each do |(odd, even)|
      stream.write do |pixels|
        pixels.size.times { |index| pixels[index] = index % 4 == 3 ? 255_u8 : ((index // 4 % 256 + index // 1024).even? ? even : odd) }
      end
      values = minified(renderer, stream.texture, trilinear)
      values.each { |value| value.should be_close(odd == 0 ? 128 : 255, 4) }
    end
    renderer.prepare(stream.texture).levels.should eq(9)
  end
end

it "averages a minified checker in 2D draws with a trilinear sampler" do
  with_renderer do |renderer|
    matrix = Garnet::Math::Mat4.identity.translate(-1_f32, -1_f32).scale(2_f32, 2_f32)
    draw_values = ->(texture : G::Texture, sampler : G::Sampler) do
      draw = G::Draw.new(G::Drawing::QUAD, G::Material.new(G::TextureRegion.new(texture), sampler), matrix)
      image = renderer.readback(renderer.render([draw], G::RenderTarget.new(24, 24)))
      channel_values(image, 0).map(&.to_i)
    end
    grey = G::Texture.new(G::Image.new(4, 4, Bytes.new(64) { |i| i % 4 == 3 ? 255_u8 : 128_u8 }, color_space: :linear))
    expected = draw_values.call(grey, G::Sampler.new(:linear)).sum // (24 * 24)
    {G::ColorSpace::Linear, G::ColorSpace::SRGB}.each do |space|
      draw_values.call(mip_checker(space, true), G::Sampler.trilinear(anisotropy: 8)).each { |value| value.should be_close(expected, 4) }
    end
    aliased = draw_values.call(mip_checker(G::ColorSpace::Linear, true), G::Sampler.new(:linear))
    (aliased.max - aliased.min).should be > 60
  end
end

it "casts cascaded directional shadows across both near and far frustum slices" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  # PLANE spans x:[0,1], y:[-1,0], z:0; rotate_x(+PI/2) maps (x, y, 0) -> (x, 0, y).
  floor_mat = G::Material3D.new(double_sided: true)
  floor = G::Draw3D.new(G::Mesh3D::PLANE,
    m.identity.translate(-40_f32, 0_f32, 30_f32).rotate_x((::Math::PI / 2).to_f32).scale(80_f32, 80_f32, 1_f32),
    material: floor_mat)
  # Near caster at x in [-1.5, 1.5], z in [-5, -2], y = 2.5 (inside cascade 0)
  near_caster = G::Draw3D.new(G::Mesh3D::PLANE,
    m.identity.translate(-1.5_f32, 2.5_f32, -2_f32).rotate_x((::Math::PI / 2).to_f32).scale(3_f32, 3_f32, 1_f32),
    material: floor_mat)
  # Far caster at x in [-4, 4], z in [-32, -24], y = 2.5 (outside cascade 0, inside far cascade)
  far_caster = G::Draw3D.new(G::Mesh3D::PLANE,
    m.identity.translate(-4_f32, 2.5_f32, -24_f32).rotate_x((::Math::PI / 2).to_f32).scale(8_f32, 8_f32, 1_f32),
    material: floor_mat)

  eye = v.new(0_f32, 12_f32, 8_f32)
  camera_vp = m.perspective((::Math::PI / 3).to_f32, 1_f32, 0.5_f32, 60_f32) *
              m.look_at(eye, v.new(0_f32, 0_f32, -16_f32))
  light_dir = v.new(0_f32, 1_f32, 0.1_f32)
  env = G::Environment3D.new(
    ambient: Garnet::Color.new(0.1_f32, 0.1_f32, 0.1_f32, 1_f32),
    lights: [G::Light3D.directional(light_dir)]
  )
  csm = G::Shadow3D.cascaded(light_dir, camera_vp, 128, [near_caster, far_caster],
    near: 0.5, far: 60.0, cascades: 3, splits: [14_f32, 32_f32, 60_f32], filtered: true)
  target = G::RenderTarget.new(96, 96)

  project_pixel = ->(world : Garnet::Math::Vec3) do
    cx, cy, _, cw = camera_vp.transform(world.x, world.y, world.z, 1_f32)
    px = (((cx / cw) * 0.5_f32 + 0.5_f32) * target.width).to_i.clamp(0, target.width - 1)
    py = (((0.5_f32 - (cy / cw) * 0.5_f32)) * target.height).to_i.clamp(0, target.height - 1)
    {px, py}
  end

  # Shadow landing points on y = 0 (shifted by -2.5 * light_dir.z / light_dir.y = -0.25 in Z)
  near_shadow_px = project_pixel.call(v.new(0_f32, 0_f32, -3.75_f32))
  near_lit_px = project_pixel.call(v.new(5_f32, 0_f32, -3.75_f32))
  far_shadow_px = project_pixel.call(v.new(0_f32, 0_f32, -28.25_f32))
  far_lit_px = project_pixel.call(v.new(10_f32, 0_f32, -28.25_f32))

  primary_frame = G::Frame3D.new([floor], camera_vp, target, environment: env, eye: eye, shadow: csm)
  bound_frame = G::Frame3D.new([floor], camera_vp, target, environment: env, eye: eye,
    shadows: [G::BoundShadow3D.new(0, csm)])

  with_renderer do |renderer|
    {primary_frame, bound_frame}.each do |frame|
      image = renderer.readback(renderer.render(frame))
      pixel(image, near_shadow_px[0], near_shadow_px[1])[0].should be < 90
      pixel(image, near_lit_px[0], near_lit_px[1])[0].should be > 170
      pixel(image, far_shadow_px[0], far_shadow_px[1])[0].should be < 90
      pixel(image, far_lit_px[0], far_lit_px[1])[0].should be > 170
    end
  end
end

it "grades colors through a 3D ColorLUT with trilinear interpolation, intensity blending, and chaining" do
  # Build a 4-swatch 32x16 test texture (with non-lattice RGB values to exercise trilinear blue-slice interpolation).
  w, h = 32, 16
  bytes = Bytes.new(w * h * 4, 0_u8)
  fill_rect = ->(x0 : Int32, x1 : Int32, r : UInt8, g : UInt8, b : UInt8, a : UInt8) do
    (0...h).each do |y|
      (x0...x1).each do |x|
        o = (y * w + x) * 4
        bytes[o], bytes[o + 1], bytes[o + 2], bytes[o + 3] = r, g, b, a
      end
    end
  end
  fill_rect.call(0, 8, 200_u8, 80_u8, 40_u8, 255_u8)
  fill_rect.call(8, 16, 48_u8, 144_u8, 212_u8, 255_u8)
  fill_rect.call(16, 24, 128_u8, 128_u8, 128_u8, 255_u8)
  fill_rect.call(24, 32, 0_u8, 0_u8, 0_u8, 0_u8)
  source = G::Texture.new(G::Image.new(w, h, bytes))
  target = G::RenderTarget.new(w, h)

  identity_lut = G::ColorLUT.new(G::Texture.new(G::ColorLUT.identity_image(16)))
  swap_lut_tex = G::Texture.new(G::ColorLUT.build_image(16) { |r, g, b| {b, r, g} })
  swap_full = G::ColorLUT.new(swap_lut_tex, 1_f32)
  swap_half = G::ColorLUT.new(swap_lut_tex, 0.5_f32)
  swap_zero = G::ColorLUT.new(swap_lut_tex, 0_f32)
  linear_swap = G::ColorLUT.new(G::Texture.new(G::ColorLUT.build_image(16, color_space: :linear) { |r, g, b| {b, r, g} }))

  with_renderer do |renderer|
    base = renderer.readback(renderer.render(G::Drawing.record { |c| c.draw_image(G::TextureRegion.new(source), w.to_f32, h.to_f32) }, target, samples: 1))
    id_img = renderer.readback(renderer.render(identity_lut.drawing(source), target, samples: 1))
    {4, 12, 20, 28}.each do |x|
      4.times { |ch| pixel(id_img, x, 8)[ch].to_i.should be_close(pixel(base, x, 8)[ch].to_i, 2) }
    end

    # Channel rotation (R,G,B) -> (B,R,G) across both sRGB and linear LUTs
    b0 = pixel(base, 4, 8)
    b1 = pixel(base, 12, 8)
    {swap_full, linear_swap}.each do |lut|
      graded = renderer.readback(renderer.render(lut.drawing(source), target, samples: 1))
      p0 = pixel(graded, 4, 8)
      p0[0].to_i.should be_close(b0[2].to_i, 4)
      p0[1].to_i.should be_close(b0[0].to_i, 4)
      p0[2].to_i.should be_close(b0[1].to_i, 4)
      p0[3].should eq(255_u8)

      p1 = pixel(graded, 12, 8)
      p1[0].to_i.should be_close(b1[2].to_i, 4)
      p1[1].to_i.should be_close(b1[0].to_i, 4)
      p1[2].to_i.should be_close(b1[1].to_i, 4)
      pixel(graded, 28, 8).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    end

    # Blend intensity 0.0 and 0.5 via EffectChain
    zero_img = renderer.readback(renderer.render(G::Drawing.record do |c|
      c.effects(G::EffectChain.new([swap_zero] of G::ImageEffect)) { c.draw_image(G::TextureRegion.new(source), w.to_f32, h.to_f32) }
    end, target, samples: 1))
    4.times { |ch| pixel(zero_img, 4, 8)[ch].to_i.should be_close(b0[ch].to_i, 2) }

    half_img = renderer.readback(renderer.render(G::Drawing.record do |c|
      c.effects(G::EffectChain.new([swap_half] of G::ImageEffect)) { c.draw_image(G::TextureRegion.new(source), w.to_f32, h.to_f32) }
    end, target, samples: 1))
    # Linear 50% blend between source (r,g,b) and graded (b,r,g)
    pixel(half_img, 4, 8)[0].to_i.should be_close((b0[0].to_i + b0[2].to_i) // 2, 4)
    pixel(half_img, 4, 8)[1].to_i.should be_close((b0[1].to_i + b0[0].to_i) // 2, 4)

    # Chained HDR post-process stack: Bloom -> ToneMap -> ColorLUT
    hdr_chain = G::EffectChain.new([
      G::Bloom.new(threshold: 0.8_f32, intensity: 0.4_f32, levels: 2),
      G::ToneMap.new(exposure: 1_f32),
      swap_full,
    ] of G::ImageEffect)
    chained = renderer.readback(renderer.render(G::Drawing.record do |c|
      c.effects(hdr_chain) { c.draw_image(G::TextureRegion.new(source), w.to_f32, h.to_f32) }
    end, target, samples: 1))
    # Swatch 0 (originally high red, low green/blue) after (R,G,B)->(B,R,G) has green dominant over red and blue.
    cp0 = pixel(chained, 4, 8)
    cp0[1].should be > cp0[0]
    cp0[1].should be > cp0[2]
  end
end

# Built-in Materials3D programs, each drawn in a lit, shadowed scene and
# compared with a reference image, single-sampled (`<name>.rgba`) and at 4x
# MSAA (`<name>.msaa4.rgba`). Set GARNET_RECORD_MATERIALS to a directory to
# write this backend's images there instead (the references are the GL ones).
private MATERIAL_FIXTURES = File.join(__DIR__, "fixtures", "materials3d")
private MATERIAL_EXTENT   = 64

private def material_texture(width : Int32, height : Int32, linear : Bool = false, & : Int32, Int32 -> Tuple(Int32, Int32, Int32, Int32)) : G::Texture
  bytes = Bytes.new(width * height * 4)
  height.times do |y|
    width.times do |x|
      r, g, b, a = yield x, y
      pixel = bytes[(y * width + x) * 4, 4]
      pixel[0] = r.to_u8
      pixel[1] = g.to_u8
      pixel[2] = b.to_u8
      pixel[3] = a.to_u8
    end
  end
  G::Texture.new(G::Image.new(width, height, bytes, color_space: linear ? G::ColorSpace::Linear : G::ColorSpace::SRGB))
end

# A UV sphere of *radius* with normals and UVs.
private def material_sphere(radius : Float32, rings = 16, segments = 24) : G::Mesh3D
  points, normals, uvs, indices = [] of Float32, [] of Float32, [] of Float32, [] of UInt32
  (rings + 1).times do |ring|
    polar = ::Math::PI * ring / rings
    (segments + 1).times do |segment|
      azimuth = 2 * ::Math::PI * segment / segments
      n = {::Math.sin(polar) * ::Math.cos(azimuth), ::Math.cos(polar), ::Math.sin(polar) * ::Math.sin(azimuth)}
      normals.concat(n.map(&.to_f32))
      points.concat(n.map { |value| (value * radius).to_f32 })
      uvs.concat([segment / segments.to_f32, ring / rings.to_f32])
    end
  end
  rings.times do |ring|
    segments.times do |segment|
      a = (ring * (segments + 1) + segment).to_u32
      b = a + segments + 1
      indices.concat([a, a + 1, b, b, a + 1, b + 1])
    end
  end
  G::Mesh3D.new(G::Stream(Float32).new(points), G::Stream(UInt32).new(indices),
    uvs: G::Stream(Float32).new(uvs), normals: G::Stream(Float32).new(normals))
end

# A subdivided quad in the XZ plane (y = 0) facing up, or in the XY plane facing +z.
private def material_grid(width : Float32, depth : Float32, cells = 8, upright = false) : G::Mesh3D
  points, normals, uvs, indices = [] of Float32, [] of Float32, [] of Float32, [] of UInt32
  (cells + 1).times do |row|
    (cells + 1).times do |column|
      u, v = column / cells.to_f32, row / cells.to_f32
      x, z = (u - 0.5_f32) * width, (v - 0.5_f32) * depth
      points.concat(upright ? [x, -z, 0_f32] : [x, 0_f32, z])
      normals.concat(upright ? [0_f32, 0_f32, 1_f32] : [0_f32, 1_f32, 0_f32])
      uvs.concat([u, v])
    end
  end
  cells.times do |row|
    cells.times do |column|
      a = (row * (cells + 1) + column).to_u32
      b = a + cells + 1
      indices.concat(upright ? [a, b, a + 1, a + 1, b, b + 1] : [a, b, a + 1, a + 1, b, b + 1])
    end
  end
  G::Mesh3D.new(G::Stream(Float32).new(points), G::Stream(UInt32).new(indices),
    uvs: G::Stream(Float32).new(uvs), normals: G::Stream(Float32).new(normals))
end

private def material_scenes : Array(Tuple(String, Array(G::Draw3D)))
  m = Garnet::Math::Mat4
  checker = material_texture(32, 32) { |x, y| ((x // 8 + y // 8) % 2 == 0) ? {200, 150, 90, 255} : {90, 120, 70, 255} }
  bumps = material_texture(32, 32, linear: true) do |x, y|
    nx = ::Math.sin(x * 0.6) * 0.35
    ny = ::Math.cos(y * 0.45) * 0.35
    {((nx * 0.5 + 0.5) * 255).to_i, ((ny * 0.5 + 0.5) * 255).to_i, 230, (((::Math.sin(x * 0.3) * ::Math.cos(y * 0.3)) * 0.5 + 0.5) * 255).to_i}
  end
  leaf = material_texture(16, 16) do |x, y|
    inside = (x - 7.5) ** 2 / 36.0 + (y - 7.5) ** 2 / 56.0 < 1.0
    inside ? {60 + x * 6, 150 + y * 4, 50, 255} : {0, 0, 0, 0}
  end
  atlas = material_texture(32, 32) do |x, y|
    case {x < 16, y < 16}
    when {true, true}  then {120, 170, 70, 255}
    when {false, true} then {150, 130, 100, 255}
    when {true, false} then {210, 200, 150, 255}
    else                    {110, 110, 120, 255}
    end
  end
  splat = material_texture(16, 16, linear: true) { |x, y| {x * 16, y * 16, 255 - x * 16, 255} }
  ground = G::Draw3D.new(material_grid(6_f32, 6_f32), m.identity.translate(0_f32, -1_f32, 0_f32),
    material: G::Material3D.new(tint: Garnet::Color.new(0.35_f32, 0.32_f32, 0.3_f32, 1_f32),
      physical: G::PhysicalMaterial3D.new(roughness: 0.8_f32)))
  sphere = material_sphere(0.9_f32)
  upright = material_grid(1.8_f32, 1.8_f32, 4, upright: true)
  materials = G::Materials3D
  [
    {"stylized_lit", [ground, G::Draw3D.new(sphere, material: materials.stylized_lit(checker, normal_height_map: bumps,
      pom_depth: 0.4_f32, water_y: -0.2_f32))]},
    {"lit_sprite", [ground, G::Draw3D.new(upright, material: materials.lit_sprite(leaf))]},
    {"terrain_splat", [G::Draw3D.new(material_grid(4_f32, 4_f32, 12), m.identity.translate(0_f32, -0.6_f32, 0_f32).rotate_x(0.25_f32),
      material: materials.terrain_splat(atlas, splat, normal_atlas: bumps, water_y: -0.7_f32))]},
    {"stylized_water", [ground, G::Draw3D.new(sphere, m.identity.translate(0.6_f32, -0.9_f32, 0_f32), material: G::Material3D.new),
                        G::Draw3D.new(material_grid(5_f32, 5_f32, 10), m.identity.translate(0_f32, -0.5_f32, 0_f32),
                          material: materials.stylized_water)]},
    {"foliage_wind", [ground, G::Draw3D.new(upright, material: materials.foliage_wind(leaf, :canopy, sway_amplitude: 0.6_f32))]},
    {"fire_particle", [ground, G::Draw3D.new(upright, m.identity.translate(-0.45_f32, 0_f32, 0_f32).scale(0.6_f32, 1_f32, 1_f32),
      material: materials.fire_particle(:flame, age: 0.35_f32, seed: 3_f32)),
                       G::Draw3D.new(upright, m.identity.translate(0.5_f32, 0_f32, -0.2_f32).scale(0.6_f32, 1_f32, 1_f32),
                         material: materials.fire_particle(:smoke, age: 0.6_f32, seed: 1_f32))]},
    {"light_shaft", [ground, G::Draw3D.new(upright, m.identity.translate(0_f32, 0.2_f32, 0.3_f32).scale(1.2_f32, 1.4_f32, 1_f32),
      material: materials.light_shaft(intensity: 0.8_f32, seed: 2_f32))]},
  ] of Tuple(String, Array(G::Draw3D))
end

private def material_image(renderer, draws : Array(G::Draw3D), msaa : Int32 = 1) : G::Image
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  eye = v.new(0.8_f32, 1.1_f32, 3.2_f32)
  view_projection = m.perspective(0.9_f32, 1_f32, 0.1_f32, 20_f32) * m.look_at(eye, v.new(0_f32, -0.2_f32, 0_f32))
  sun = v.new(0.5_f32, 1_f32, 0.6_f32)
  environment = G::Environment3D.new(Garnet::Color.new(0.25_f32, 0.27_f32, 0.32_f32, 1_f32),
    [G::Light3D.directional(sun, Garnet::Color.new(1_f32, 0.95_f32, 0.85_f32, 1_f32), 1.2_f32)],
    G::Fog3D.new(Garnet::Color.new(0.6_f32, 0.65_f32, 0.75_f32, 1_f32), 0.04_f32),
    time: 1.25_f32, wind_strength: 0.7_f32)
  shadow = G::Shadow3D.cascaded(sun, view_projection, 256, draws, near: 0.1_f32, far: 20_f32)
  target = G::RenderTarget.new(MATERIAL_EXTENT, MATERIAL_EXTENT, msaa: msaa)
  frame = G::Frame3D.new(draws, view_projection, target, Garnet::Color.new(0.1_f32, 0.12_f32, 0.16_f32, 1_f32),
    environment: environment, eye: eye, shadow: shadow)
  renderer.readback(renderer.render(frame))
end

private def material_pixels(image : G::Image) : Bytes
  pixels = Bytes.new(MATERIAL_EXTENT * MATERIAL_EXTENT * 4)
  source = image.pixels.to_a
  pixels.size.times { |index| pixels[index] = source[(index // (MATERIAL_EXTENT * 4)) * image.row_stride + index % (MATERIAL_EXTENT * 4)] }
  pixels
end

# Compares every material scene rendered with *msaa* samples against the
# references with *suffix*, or records them under GARNET_RECORD_MATERIALS.
# At most *far_share* of the channels may differ by more than 12. Multisampled
# edges and the resolved depth that soft materials read come from
# API-specific sample choices (a GL blit picks an implementation-defined
# sample, Metal and Vulkan sample 0), so 4x allows more such edge channels.
private def check_material_references(msaa : Int32, suffix : String, far_share : Float64) : Nil
  record = ENV["GARNET_RECORD_MATERIALS"]?
  Dir.mkdir_p(record) if record
  with_renderer do |renderer|
    material_scenes.each do |name, draws|
      pixels = material_pixels(material_image(renderer, draws, msaa))
      if record
        File.write(File.join(record, "#{name}#{suffix}.rgba"), pixels)
        next
      end
      reference = File.read(File.join(MATERIAL_FIXTURES, "#{name}#{suffix}.rgba")).to_slice
      differences = pixels.map_with_index { |value, index| (value.to_i - reference[index].to_i).abs }
      far = differences.count { |difference| difference > 12 }
      mean = differences.sum / differences.size.to_f
      fail "#{name}#{suffix}: #{far} channels differ by more than 12 (mean #{mean.round(3)})" if far > differences.size * far_share
      fail "#{name}#{suffix}: mean channel difference #{mean.round(3)} exceeds 1.5" if mean > 1.5
      pixels.any? { |value| value > 40 }.should be_true
    end
  end
end

it "renders every built-in Materials3D program like its reference image" do
  check_material_references(1, "", 0.01)
end

it "renders every built-in Materials3D program at 4x MSAA like its reference image" do
  check_material_references(4, ".msaa4", 0.025)
end

# The alpha channel of *image*: 0 or 255 everywhere for single-sampled
# opaque geometry over a transparent clear, partial along multisampled edges.
private def alphas(image : G::Image) : Array(UInt8)
  channel_values(image, 3)
end

it "antialiases 3D silhouettes at 4x MSAA while 1x keeps hard edges" do
  m = Garnet::Math::Mat4
  camera = m.orthographic(2_f32, 2_f32, 0.1_f32, 20_f32)
  model = m.identity.translate(0_f32, 0_f32, -2_f32).rotate_z(0.37_f32).translate(-0.5_f32, 0.5_f32, 0_f32)
  quad = G::Draw3D.new(G::Mesh3D::PLANE, model, material: G::Material3D.new(unlit: true), highlighted: true)
  with_renderer do |renderer|
    hard = renderer.readback(renderer.render(G::Frame3D.new([quad], camera, G::RenderTarget.new(48, 48))))
    smooth_frame = G::Frame3D.new([quad], camera, G::RenderTarget.new(48, 48, msaa: 4))
    smooth = renderer.readback(renderer.render(smooth_frame))
    alphas(hard).all? { |alpha| alpha == 0 || alpha == 255 }.should be_true
    partial = alphas(smooth).count { |alpha| 0 < alpha < 255 }
    partial.should be > 40
    # Partial coverage takes the steps of four samples (with a little rounding).
    alphas(smooth).all? { |alpha| [0, 64, 128, 191, 255].any? { |step| (alpha.to_i - step).abs <= 2 } }.should be_true
    pixel(smooth, 24, 24).should eq([255_u8, 255_u8, 255_u8, 255_u8])
    pixel(smooth, 1, 1).should eq([0_u8, 0_u8, 0_u8, 0_u8])
    # Interiors and the clear match the single-sampled render exactly.
    hard_alphas = alphas(hard)
    alphas(smooth).each_with_index.count { |alpha, index| (alpha == 0 || alpha == 255) && alpha != hard_alphas[index] }.should eq(0)

    # HDR targets and outlined (masked) frames resolve too.
    hdr = renderer.render(G::Frame3D.new([quad], camera, G::RenderTarget.new(48, 48, format: G::ColorFormat::RGBA16F, msaa: 4)))
    hdr.resource.info.format.hdr?.should be_true
    mapped = renderer.readback(renderer.render(G::ToneMap.new(exposure: 1_f32).drawing(hdr), G::RenderTarget.new(48, 48), samples: 1))
    alphas(mapped).count { |alpha| 0 < alpha < 255 }.should be > 40
    outline = G::Outline3D.new(Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), 2_f32)
    outlined = renderer.readback(renderer.render(G::Frame3D.new([quad], camera, G::RenderTarget.new(48, 48, msaa: 4), outline: outline)))
    pixel(outlined, 24, 24).should eq([255_u8, 255_u8, 255_u8, 255_u8])
    (0...48).any? { |x| (p = pixel(outlined, x, 24))[0] > 25 && p[1] == 0 }.should be_true

    # A count above the device limit lowers to a supported one rather than failing.
    renderer.readback(renderer.render(G::Frame3D.new([quad], camera, G::RenderTarget.new(48, 48, msaa: 8)))).width.should eq(48)
  end
end

it "keeps SSAO, edge lines and soft scene depth working at 4x MSAA" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  stream = G::Stream(Float32)
  quad = ->(points : Array(Float32)) { G::Mesh3D.new(stream.new(points), G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32])) }
  white = G::Material3D.new(unlit: true)
  eye = v.new(0_f32, 1.5_f32, 1_f32)
  camera = m.perspective((Math::PI / 3).to_f32, 1_f32, 0.2_f32, 30_f32) *
           m.look_at(eye, v.new(0_f32, -0.5_f32, -4_f32), v.new(0_f32, 1_f32, 0_f32))
  floor_mesh = quad.call([-8_f32, -1_f32, -4_f32, 8_f32, -1_f32, -4_f32, 8_f32, -1_f32, 2_f32, -8_f32, -1_f32, 2_f32])
  wall_mesh = quad.call([-8_f32, -1_f32, -4_f32, 8_f32, -1_f32, -4_f32, 8_f32, 5_f32, -4_f32, -8_f32, 5_f32, -4_f32])
  draws = [G::Draw3D.new(floor_mesh, material: white), G::Draw3D.new(wall_mesh, material: white)]
  ssao = G::SSAO3D.new(radius: 1.5_f32, intensity: 1.1_f32, bias: 0.03_f32, samples: 12)
  edges = G::Edges3D.new(contour_pixels: 1, crease_pixels: 1, crease_angle: 45)

  # Flat blended red quad crossing a sloped opaque blue ramp (see the soft-depth spec above).
  ortho = m.orthographic(4_f32, 4_f32, 0.1_f32, 20_f32)
  ramp = G::Draw3D.new(quad.call([-2_f32, -2_f32, -2_f32, 2_f32, -2_f32, -8_f32, 2_f32, 2_f32, -8_f32, -2_f32, 2_f32, -2_f32]),
    material: G::Material3D.new(tint: Garnet::Color.new(0_f32, 0_f32, 1_f32, 1_f32), unlit: true))
  soft = G::Draw3D.new(quad.call([-2_f32, -2_f32, -3_f32, 2_f32, -2_f32, -3_f32, 2_f32, 2_f32, -3_f32, -2_f32, 2_f32, -3_f32]),
    material: G::Material3D.new(tint: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), alpha: :blend, unlit: true, soft_depth: 2_f32))

  with_renderer do |renderer|
    {G::ColorFormat::RGBA8, G::ColorFormat::RGBA16F}.each do |format|
      images = {1, 4}.map do |msaa|
        target = G::RenderTarget.new(96, 96, format: format, msaa: msaa)
        texture = renderer.render(G::Frame3D.new(draws, camera, target, Garnet::Color::BLACK, eye: eye, ssao: ssao, edges: edges))
        texture = renderer.render(G::ToneMap.new(exposure: 1_f32).drawing(texture), G::RenderTarget.new(96, 96), samples: 1) if format.hdr?
        renderer.readback(texture)
      end
      single, multi = images
      # Tone mapping halves white, so compare the crease with the open wall.
      crease = (35..70).min_of { |y| pixel(multi, 48, y)[0] }
      open_wall = pixel(multi, 48, 12)[0]
      (open_wall.to_i - crease.to_i).should be > 35
      (open_wall.to_i - pixel(single, 48, 12)[0].to_i).abs.should be <= 2
      # The resolved depth drives the same occlusion and lines as single-sampled depth.
      single_red = channel_values(single, 0)
      multi_red = channel_values(multi, 0)
      differences = single_red.map_with_index { |value, index| (value.to_i - multi_red[index].to_i).abs }
      (differences.sum / differences.size.to_f).should be < 6.0
    end

    soft_img = renderer.readback(renderer.render(G::Frame3D.new([ramp, soft], ortho, G::RenderTarget.new(64, 64, msaa: 4), Garnet::Color::BLACK)))
    pixel(soft_img, 13, 32)[0].should be < 60_u8
    pixel(soft_img, 13, 32)[2].should be > 190_u8
    pixel(soft_img, 24, 32)[0].should be > pixel(soft_img, 13, 32)[0]
    pixel(soft_img, 24, 32)[0].should be < 245_u8
    pixel(soft_img, 54, 32)[0].should eq(255_u8)
  end
end

it "renders Tier 1 Forward+ extra lights, SH9 probes, Multiply blending, tangents, morphs, SSR+TAA+MotionBlur3D and compute consistently" do
  m = Garnet::Math::Mat4
  v = Garnet::Math::Vec3
  positions = G::Stream(Float32).new([
    -1_f32, -1_f32, 0_f32,
    1_f32, -1_f32, 0_f32,
    1_f32, 1_f32, 0_f32,
    -1_f32, 1_f32, 0_f32,
  ])
  normals = G::Stream(Float32).new([
    0_f32, 0_f32, 1_f32,
    0_f32, 0_f32, 1_f32,
    0_f32, 0_f32, 1_f32,
    0_f32, 0_f32, 1_f32,
  ])
  uvs = G::Stream(Float32).new([0_f32, 0_f32, 1_f32, 0_f32, 1_f32, 1_f32, 0_f32, 1_f32])
  tangents = G::Stream(Float32).new([
    1_f32, 0_f32, 0_f32, 1_f32,
    1_f32, 0_f32, 0_f32, 1_f32,
    1_f32, 0_f32, 0_f32, 1_f32,
    1_f32, 0_f32, 0_f32, 1_f32,
  ])
  morph = G::MorphTarget3D.new(G::Stream(Float32).new([
    0_f32, 0_f32, 0.5_f32,
    0_f32, 0_f32, 0.5_f32,
    0_f32, 0_f32, 0.5_f32,
    0_f32, 0_f32, 0.5_f32,
  ]))
  indices = G::Stream(UInt32).new([0_u32, 1_u32, 2_u32, 0_u32, 2_u32, 3_u32])
  mesh = G::Mesh3D.new(positions, indices, uvs: uvs, normals: normals, tangents: tangents, morph_targets: [morph])

  eye = v.new(0_f32, 0_f32, 3_f32)
  vp = m.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32) * m.look_at(eye, v.new, v.new(0_f32, 1_f32, 0_f32))

  # 16 lights: light #12 is bright red beyond the 8 uniform light slots.
  lights = Array(G::Light3D).new(16) do |idx|
    if idx == 12
      G::Light3D.point(v.new(0_f32, 0_f32, 2_f32), 10_f32, color: Garnet::Color.new(1_f32, 0_f32, 0_f32, 1_f32), intensity: 4_f32)
    else
      G::Light3D.point(v.new(50_f32, 50_f32, 50_f32), 1_f32, intensity: 0_f32)
    end
  end
  lights_env = G::Environment3D.new(ambient: Garnet::Color::BLACK, lights: lights)

  bounds = Garnet::Math::Bounds3D.new(v.new(-2_f32, -2_f32, -2_f32), v.new(2_f32, 2_f32, 2_f32))
  probes = G::ProbeVolume3D.new(bounds, 2, 2, 2)
  probes.bake([] of G::Light3D, ambient: Garnet::Color.new(0_f32, 0.8_f32, 0.2_f32, 1_f32))
  dark_env = G::Environment3D.new(ambient: Garnet::Color::BLACK, lights: [] of G::Light3D)

  with_renderer do |renderer|
    if renderer.features.compute?
      grid = G::ClusterGrid3D.new(4, 4, 4)
      cull_lights = [G::Light3D.point(v.new(0_f32, 0_f32, -5_f32), 20_f32)]
      pass, grid_buf, _index_buf = grid.build_compute_pass(cull_lights, m.identity, m.perspective(1_f32, 1_f32, 0.1_f32, 100_f32),
        near: 0.1_f32, far: 100_f32)
      renderer.dispatch_compute(pass)
      bytes = renderer.readback_storage(grid_buf)
      hits = (0...(bytes.size // 8)).sum { |idx| IO::ByteFormat::LittleEndian.decode(UInt32, bytes[idx * 8 + 4, 4]).to_i64 }
      hits.should be > 0
    end

    # Forward+ 16 lights
    f_lights = G::Frame3D.new([G::Draw3D.new(mesh, m.identity, material: G::Material3D.new)], vp, G::RenderTarget.new(32, 32),
      Garnet::Color::BLACK, environment: lights_env, eye: eye)
    lit_px = pixel(renderer.readback(renderer.render(f_lights)), 16, 16)
    lit_px[0].should be > 150_u8
    lit_px[1].should be < 20_u8
    lit_px[2].should be < 20_u8

    # GPU SH9 ProbeVolume3D + morph target + vertex tangents
    phys = G::Material3D.new(physical: G::PhysicalMaterial3D.new(metallic: 0_f32, roughness: 1_f32))
    f_probe = G::Frame3D.new([G::Draw3D.new(mesh, m.identity, material: phys, morph_weights: [0.5_f32])], vp,
      G::RenderTarget.new(32, 32), Garnet::Color::BLACK, environment: dark_env, eye: eye)
    f_probe.probe_volume = probes
    probe_px = pixel(renderer.readback(renderer.render(f_probe)), 16, 16)
    probe_px[1].should be > 120_u8
    probe_px[0].should be < 20_u8
    probe_px[2].should be > 20_u8

    # Alpha3D::Multiply
    mul_mat = G::Material3D.new(tint: Garnet::Color.new(0_f32, 1_f32, 0_f32, 1_f32), alpha: G::Alpha3D::Multiply, unlit: true)
    f_mul = G::Frame3D.new([G::Draw3D.new(mesh, m.identity, material: mul_mat)], vp, G::RenderTarget.new(32, 32),
      Garnet::Color::WHITE, environment: dark_env, eye: eye)
    mul_px = pixel(renderer.readback(renderer.render(f_mul)), 16, 16)
    mul_px[0].should be < 20_u8
    mul_px[1].should be > 200_u8
    mul_px[2].should be < 20_u8

    # Combined SSR + TAA + MotionBlur3D
    f_post = G::Frame3D.new([G::Draw3D.new(mesh, m.identity, material: G::Material3D.new(unlit: true,
      tint: Garnet::Color.new(0.4_f32, 0.6_f32, 0.8_f32, 1_f32)))], vp, G::RenderTarget.new(32, 32),
      Garnet::Color::BLACK, environment: dark_env, eye: eye)
    f_post.ssr = G::SSR3D.new
    f_post.taa = G::TAA3D.new
    f_post.motion_blur = G::MotionBlur3D.new(0.5_f32)
    post_px = pixel(renderer.readback(renderer.render(f_post)), 16, 16)
    post_px[2].should be > post_px[0]
    post_px[1].should be > post_px[0]
  end
end
