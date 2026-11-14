extends Node3D
## Self-contained 3D visual effect. Forward is local -Z, origin is the hands/muzzle.
## No damage or collision is applied. Connect blast_started to gameplay logic.
##
## Timeline (phase, seconds): 0..2.8 charge, 2.85 the beam leaves the hands,
## it pours for `hold_time`, then dies down and fades (finished ~1.8 s later).
## `charging = true` holds the charge at its peak until release() (the game's
## hold-K charge); play_once()/seek() keep the old one-shot behaviour.
signal blast_started
signal finished

const ENERGY_SHADER = preload("energy.gdshader")
const RELEASE := 2.85
@export_range(0.2, 1.0) var power: float = 0.2
@export_range(0.3, 1.6) var beam_width: float = 0.5
@export_range(0.0, 1.0) var bloom: float = 0.0
@export var lightning_enabled: bool = true
@export var particles_enabled: bool = true
@export var debris_enabled: bool = true
@export var shock_enabled: bool = true
@export var loop: bool = false
@export var auto_play: bool = false
@export_range(0.05, 2.0) var playback_speed: float = 1.0
@export_range(0.5, 100.0) var beam_length: float = 17.0
@export_range(64, 10000) var particle_count: int = 4200
@export_range(16, 2000) var strand_count: int = 170
@export var ground_offset: float = -2.5
@export var free_on_finish: bool = false
## How long the beam pours at full strength (4.35 = the original demo timing).
@export_range(0.3, 8.0) var hold_time: float = 4.35
## Size of the caster: ball, aura swirls, charge sparks, debris ring.
@export_range(0.2, 2.0) var rig_scale: float = 1.0
@export var charging: bool = false

var phase: float = 0.0
var playing: bool = false
var _effect_time: float = 0.0
var _fired: bool = false
var _frame: Node3D
var _materials: Array[ShaderMaterial] = []
var _rays: MeshInstance3D
var _particles: MeshInstance3D
var _strands: MeshInstance3D
var _swirls: MeshInstance3D
var _dust: MeshInstance3D
var _rocks: MultiMeshInstance3D
var _rock_data: Array[Vector4] = []
var _shocks: Array[MeshInstance3D] = []
var _light: OmniLight3D

func _ready() -> void:
 _frame = Node3D.new()
 _frame.rotation.y = PI * 0.5
 add_child(_frame)
 var sphere := SphereMesh.new()
 sphere.radius = 0.55
 sphere.height = 1.1
 sphere.radial_segments = 40
 sphere.rings = 24
 _make_mesh(sphere, 0)
 # A bright core and three soft shells; the shader fades each toward its
 # silhouette and breaks the outer ones into speed lines.
 var radii: Array[float] = [0.08, 0.17, 0.32, 0.55]
 for i in range(4):
  var cylinder := CylinderMesh.new()
  cylinder.top_radius = radii[i]
  cylinder.bottom_radius = radii[i]
  cylinder.height = beam_length
  cylinder.radial_segments = 48
  cylinder.rings = 64
  cylinder.cap_top = false
  cylinder.cap_bottom = false
  var mesh := _make_mesh(cylinder, 1)
  (mesh.material_override as ShaderMaterial).set_shader_parameter("beam_layer", float(i))
 _rays = _make_mesh(_strip_mesh(23, 40, false), 2)
 _particles = _make_mesh(_strip_mesh(particle_count, 2, true), 3)
 # energy strands pouring out of the palms, and the swirls round the body
 _strands = _make_mesh(_strip_mesh(strand_count, 18, true), 7)
 _swirls = _make_mesh(_strip_mesh(16, 48, true), 8)
 for i in range(3):
  var plane := PlaneMesh.new()
  plane.size = Vector2(2, 2)
  var shock := _make_mesh(plane, 4)
  shock.position.y = ground_offset + 0.03 + i * 0.012
  (shock.material_override as ShaderMaterial).set_shader_parameter("shock_index", float(i))
  _shocks.append(shock)
 var quad := QuadMesh.new()
 quad.size = Vector2(7, 7)
 _make_mesh(quad, 5)
 _dust = _make_mesh(_strip_mesh(400, 2, true), 6)
 _build_rocks()
 _light = OmniLight3D.new()
 _light.light_color = Color(0.1, 0.7, 1.0)
 _light.omni_range = 14.0
 _light.shadow_enabled = false
 _frame.add_child(_light)
 _frame.visible = false
 if auto_play:
  play()

func _make_mesh(mesh: Mesh, layer: int) -> MeshInstance3D:
 var instance := MeshInstance3D.new()
 instance.mesh = mesh
 instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 instance.custom_aabb = AABB(Vector3(-30,-30,-30), Vector3(beam_length+60,60,60))
 var material := ShaderMaterial.new()
 material.shader = ENERGY_SHADER
 material.set_shader_parameter("layer", layer)
 _materials.append(material)
 instance.material_override = material
 _frame.add_child(instance)
 return instance

func _strip_mesh(count: int, segments: int, is_particle: bool) -> ArrayMesh:
 var vertices := PackedVector3Array()
 var normals := PackedVector3Array()
 var uvs := PackedVector2Array()
 var colors := PackedColorArray()
 var indices := PackedInt32Array()
 var rng := RandomNumberGenerator.new()
 rng.seed = 34891 + segments
 for i in range(count):
  var color := Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()) if is_particle else Color(float(i)/32.0,0,0,1)
  var base := vertices.size()
  for k in range(segments):
   var u := float(k)/float(segments-1)
   for side in range(2):
    vertices.append(Vector3.ZERO)
    normals.append(Vector3.FORWARD)
    uvs.append(Vector2(u,float(side)))
    colors.append(color)
   if k < segments-1:
    var a := base+k*2
    indices.append_array(PackedInt32Array([a,a+1,a+2,a+1,a+3,a+2]))
 var arrays := []
 arrays.resize(Mesh.ARRAY_MAX)
 arrays[Mesh.ARRAY_VERTEX] = vertices
 arrays[Mesh.ARRAY_NORMAL] = normals
 arrays[Mesh.ARRAY_TEX_UV] = uvs
 arrays[Mesh.ARRAY_COLOR] = colors
 arrays[Mesh.ARRAY_INDEX] = indices
 var result := ArrayMesh.new()
 result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
 return result

func _build_rocks() -> void:
 _rocks = MultiMeshInstance3D.new()
 var multimesh := MultiMesh.new()
 multimesh.transform_format = MultiMesh.TRANSFORM_3D
 var rock_mesh := SphereMesh.new()
 rock_mesh.radius = 1.0
 rock_mesh.height = 1.3
 rock_mesh.radial_segments = 5
 rock_mesh.rings = 2
 var mat := StandardMaterial3D.new()
 mat.albedo_color = Color(0.34,0.27,0.2) # earth and pebbles, lit by the scene
 mat.roughness = 0.95
 rock_mesh.material = mat
 multimesh.mesh = rock_mesh
 multimesh.instance_count = 95
 _rocks.multimesh = multimesh
 _frame.add_child(_rocks)
 var rng := RandomNumberGenerator.new()
 rng.seed = 4215
 for i in range(95):
  _rock_data.append(Vector4(rng.randf()*TAU,1.3+rng.randf()*4.9,0.018+rng.randf()*0.11,rng.randf()*2.4))

func _blast_end() -> float:
 return RELEASE + hold_time

func _end_time() -> float:
 return _blast_end() + 1.8

## Play the full charge / release / fade animation, using Inspector's loop setting.
func play() -> void:
 phase = 0.0
 _effect_time = 0.0
 _fired = false
 playing = true
 _frame.visible = true
 _update_effect()

## Convenient one-shot skill call. Direction uses world coordinates.
func play_once(direction: Vector3 = Vector3.ZERO) -> void:
 loop = false
 aim(direction)
 play()

## Points the effect along a world direction (keeps the origin).
func aim(direction: Vector3) -> void:
 if direction.length_squared() > 0.0001:
  var up := Vector3.RIGHT if absf(direction.normalized().dot(Vector3.UP)) > 0.99 else Vector3.UP
  look_at(global_position+direction, up)

## Ends a held charge: the beam leaves the hands now.
func release() -> void:
 charging = false
 if phase < RELEASE:
  phase = RELEASE
  _update_effect()

func pause() -> void:
 playing = false

func resume() -> void:
 playing = true

func stop() -> void:
 playing = false
 _frame.visible = false

func seek(seconds: float) -> void:
 phase = clampf(seconds,0.0,_end_time())
 _effect_time = phase
 _frame.visible = phase < _end_time() - 0.2
 _fired = phase >= RELEASE
 _update_effect()

func _process(delta: float) -> void:
 if not playing:
  return
 phase += delta * playback_speed
 _effect_time += delta * playback_speed
 if charging and phase > RELEASE - 0.05:
  phase = RELEASE - 0.05 # hold the charge at its peak until release()
 if phase >= RELEASE and not _fired:
  _fired = true
  blast_started.emit()
 if phase >= _end_time():
  finished.emit()
  if loop:
   phase = fmod(phase,_end_time())
   _fired = false
  else:
   stop()
   if free_on_finish:
    queue_free()
   return
 _update_effect()

func _update_effect() -> void:
 for material in _materials:
  material.set_shader_parameter("effect_time", _effect_time)
  material.set_shader_parameter("phase", phase)
  material.set_shader_parameter("power", power)
  material.set_shader_parameter("beam_width", beam_width)
  material.set_shader_parameter("bloom", bloom)
  material.set_shader_parameter("beam_length", beam_length)
  material.set_shader_parameter("ground_offset", ground_offset)
  material.set_shader_parameter("blast_end", _blast_end())
  material.set_shader_parameter("rig_scale", rig_scale)
 _rays.visible = lightning_enabled
 _particles.visible = particles_enabled
 _strands.visible = particles_enabled
 _swirls.visible = particles_enabled
 _rocks.visible = debris_enabled
 _dust.visible = debris_enabled
 for i in _shocks.size():
  _shocks[i].visible = shock_enabled
  _shocks[i].position.y = ground_offset + 0.03 + i * 0.012
 var be := _blast_end()
 var charge := smoothstep(0.0,2.8,phase)
 var fade := 1.0-smoothstep(be+0.15,be+1.5,phase)
 var blast := smoothstep(RELEASE,3.0,phase)*(1.0-smoothstep(be,be+0.7,phase))
 var strength := (0.11+charge*0.89)*fade*(0.4+power*0.8)
 # the light sits in the caster's hands: a small caster gets a gentler one
 _light.light_energy = strength*(4.0+blast*3.0)*clampf(rig_scale,0.2,1.0)*clampf(rig_scale,0.2,1.0)
 _light.omni_range = 14.0*clampf(rig_scale*1.4,0.3,1.0)
 # Pebbles: they tremble up off the ground round the feet while the ki
 # gathers, then the release kicks them out and up; they fall back and stay.
 var since := maxf(0.0, phase-RELEASE) if _fired or phase >= RELEASE else 0.0
 for i in range(_rock_data.size()):
  var d := _rock_data[i]
  var r0 := d.y*rig_scale*0.45
  var lift := (0.04+d.w*0.06+sin(_effect_time*9.0+float(i))*0.02)*charge*rig_scale
  var vr := (1.6+d.w*1.6)*rig_scale*1.6
  var vy := (1.8+d.w*1.2)*rig_scale*1.6
  var h := lift
  var r := r0
  if since > 0.0:
   var land := (vy+sqrt(vy*vy+19.6*h))/9.8
   var t := minf(since,land)
   r = r0+vr*t
   h = maxf(0.0,lift+vy*t-4.9*t*t)
  var position_local := Vector3(cos(d.x)*r,ground_offset+0.04+h,sin(d.x)*r)
  var scale_factor := d.z*(0.5+charge*0.5)*rig_scale*maxf(0.001,fade)
  var spin := _effect_time*(0.5+since*4.0)
  var basis_local := Basis.from_euler(Vector3(spin+float(i),spin*1.6,float(i))).scaled(Vector3.ONE*scale_factor)
  _rocks.multimesh.set_instance_transform(i,Transform3D(basis_local,position_local))
