shader_type spatial;
// Dollhouse-only pass (M4b): main.gd swaps chunk materials to this shader only
// while a cut is active. Culling is disabled so sliced walls show their inside.
// Shading is shared with masonry_simple.gdshader through the include.
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#define MASONRY_CUTAWAY
#include "res://shaders/masonry_simple.gdshaderinc"
