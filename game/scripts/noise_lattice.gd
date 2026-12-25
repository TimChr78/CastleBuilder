extends RefCounted
## Shared white-noise lattice for the procedural shaders.
##
## Hash-based value noise costs four integer-free hashes per octave per pixel;
## at 1440p the terrain shader alone spent ~7 ms of GPU time in fbm2. Shaders
## now fetch the four lattice corners with one textureGather from this tiling
## 256x256 R8 texture and interpolate in ALU, so the result is smooth (no
## 8-bit filter-weight banding) and statistically identical to the hash noise.
##
## The texture is bound to the `cb_noise_lattice` global shader uniform
## declared in project.godot. Generated deterministically at startup, so there
## is no asset to license or import.

const SIZE := 256
const GLOBAL_NAME := &"cb_noise_lattice"
const SEED := 0x5EED_C0DE

static var _texture: ImageTexture


static func texture() -> ImageTexture:
	if _texture == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED
		var bytes := PackedByteArray()
		bytes.resize(SIZE * SIZE)
		for i in range(SIZE * SIZE):
			bytes[i] = rng.randi() & 0xFF
		var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_R8, bytes)
		_texture = ImageTexture.create_from_image(image)
	return _texture


## Bind the lattice to the global shader uniform. Safe to call repeatedly.
static func install() -> void:
	RenderingServer.global_shader_parameter_set(GLOBAL_NAME, texture())
