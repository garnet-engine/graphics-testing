require "../garnet-graphics-testing"
require "./shaders/vertex_shift"

module Garnet::Graphics::Testing
  # Two coincident planes move apart only through their vertex parameters.
  # Sample columns 4, 16 and 28 to distinguish both planes from the clear
  # pixels between them. RGBA8 keeps the readback portable across backends.
  def self.vertex_shift_frames
    vertex = G::Vertex3D.new(CompositionShaders::VertexShift::VERTEX_SHIFT_VERTEX,
      CompositionShaders::VertexShift::VertexShiftParameters)
    pose = Garnet::Math::Mat4.identity.translate(-0.25_f32, 0.5_f32, -1_f32).scale(0.5_f32, 1_f32, 1_f32)
    draws = [-0.75_f32, 0.75_f32].map do |shift|
      params = CompositionShaders::VertexShift::VertexShiftParameters.new
      params.travel = shift
      material = G::Material3D.new(vertex: vertex, parameters: G::ShaderParameters.new(params), physical: G::PhysicalMaterial3D.new(roughness: 0.2_f32))
      G::Draw3D.new(G::Mesh3D::PLANE, pose, material: material, highlighted: true,
        previous_transform: pose.translate(-0.5_f32, 0_f32, 0_f32))
    end
    camera = Garnet::Math::Mat4.orthographic(2_f32, 2_f32, 0.1_f32, 10_f32)
    frame = G::Frame3D.new(draws, camera, G::RenderTarget.new(32, 32), Garnet::Color::TRANSPARENT,
      outline: G::Outline3D.new(Garnet::Color::WHITE))
    {
      lit:      G::Frame3D.new(draws, camera, frame.target),
      shadow:   G::Shadow3D.new(camera, G::RenderTarget.new(32, 32), draws).frames.first,
      albedo:   G::Frame3D.new(draws, camera, frame.target, debug_view: :albedo),
      depth:    frame.depth_frame,
      mask:     frame.outline_mask || raise("Expected a highlighted plane"),
      normals:  frame.normal_roughness_frame(G::RenderTarget.new(32, 32)),
      velocity: frame.velocity_frame(G::RenderTarget.new(32, 32)),
    }
  end
end
