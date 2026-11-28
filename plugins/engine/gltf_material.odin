package engine

// A glTF material as a Material: the built-in Lit, glTF's metal/roughness
// model, its factors stored the way the material inspector authors them
// (colors in sRGB, smoothness instead of roughness). The model's import
// makes one per glTF material as a sub-asset of the model, and Assets >
// Extract Assets writes one per glTF material as a file: both build it here.
// `texture` gives the reference a map uses for a texture view, whatever the
// caller keeps textures as (a sub-asset of the model, or a file), {} for none.
// The images a file holds inside it are read here for both as well.

import "core:encoding/base64"
import "core:strings"
import cgltf "vendor:cgltf"
import gfx "moonhug:libs/gfx"

Gltf_Texture_Ref :: proc(view: cgltf.texture_view, user: rawptr) -> PPtr

gltf_material :: proc(m: ^cgltf.material, texture: Gltf_Texture_Ref, user: rawptr) -> Material {
	// The built-in Lit: glTF's metal/roughness model, its factors stored
	// the way the material inspector authors them (colors in sRGB,
	// smoothness instead of roughness).
	mat := Material{shader = .Lit, color = {1, 1, 1, 1}, alpha_cutoff = MATERIAL_ALPHA_CUTOFF_DEFAULT, lit = MATERIAL_LIT_DEFAULT}
	mat.lit.metallic = 1
	mat.lit.smoothness = 0
	if m.has_pbr_metallic_roughness {
		pmr := m.pbr_metallic_roughness
		mat.color = gfx.linear_to_srgb(pmr.base_color_factor)
		mat.texture = texture(pmr.base_color_texture, user)
		mat.lit.metallic_roughness_map = texture(pmr.metallic_roughness_texture, user)
		mat.lit.metallic = pmr.metallic_factor
		mat.lit.smoothness = 1 - pmr.roughness_factor
	}
	mat.lit.normal_map = texture(m.normal_texture, user)
	mat.lit.normal_scale = m.normal_texture.texture != nil ? m.normal_texture.scale : 1
	mat.lit.occlusion_map = texture(m.occlusion_texture, user)
	mat.lit.occlusion_strength = m.occlusion_texture.texture != nil ? m.occlusion_texture.scale : 1
	mat.lit.emission_map = texture(m.emissive_texture, user)
	// The set each map reads: glTF's texCoord (a baked occlusion atlas
	// usually sits on the second).
	uv_set := proc(view: cgltf.texture_view) -> Material_Uv_Set { return view.texcoord == 1 ? .Second : .First }
	if m.has_pbr_metallic_roughness {
		mat.lit.texture_uv_set = uv_set(m.pbr_metallic_roughness.base_color_texture)
		mat.lit.metallic_roughness_uv_set = uv_set(m.pbr_metallic_roughness.metallic_roughness_texture)
	}
	mat.lit.normal_uv_set = uv_set(m.normal_texture)
	mat.lit.occlusion_uv_set = uv_set(m.occlusion_texture)
	mat.lit.emission_uv_set = uv_set(m.emissive_texture)
	ef := m.emissive_factor
	mat.lit.emission_color = gfx.linear_to_srgb({ef.r, ef.g, ef.b, 1})
	// glTF MASK: texels below the cutoff are not drawn (alpha clipping).
	if m.alpha_mode == .mask {
		mat.alpha_clip = true
		mat.alpha_cutoff = m.alpha_cutoff
	}
	// glTF doubleSided: both faces drawn, no back-face culling.
	if m.double_sided do mat.render_face = .Both
	// KHR_texture_transform on the base colour, taken for every map of
	// the material, and a sampler clamped to the edge (a decal placed by
	// the transform, its edge pixels filling the rest).
	if m.has_pbr_metallic_roughness {
		if v := m.pbr_metallic_roughness.base_color_texture; v.has_transform {
			mat.lit.uv_scale = v.transform.scale
			mat.lit.uv_offset = v.transform.offset
		}
		if v := m.pbr_metallic_roughness.base_color_texture; v.texture != nil && v.texture.sampler != nil && v.texture.sampler.wrap_s == .clamp_to_edge {
			mat.lit.uv_clamp = true
		}
	}
	// KHR_materials_transmission: glass. Transparent and refracting a
	// little (a pane's thickness), the transmitted light in place of
	// the diffuse by the factor, as glTF has it: the alpha of a
	// refracting material is how much of its diffuse body remains, its
	// highlights and reflections stay whole.
	if m.has_transmission && m.transmission.transmission_factor > 0 {
		mat.surface = .Transparent
		mat.color.a = 1 - min(m.transmission.transmission_factor, 1)
		mat.refraction = 0.02
	}
	return mat
}

// Whether the file holds the image inside it: in a buffer, or as a data URI.
// An image it names by path is a file beside it.
gltf_image_is_inside :: proc(img: ^cgltf.image) -> bool {
	if img.uri == nil do return img.buffer_view != nil
	return strings.has_prefix(string(img.uri), "data:")
}

// The bytes of an image the file holds inside it, and the extension of its
// format, "png" or "jpg" (temp). False for an image the file names by path,
// or one whose bytes are not there.
gltf_image_inside :: proc(img: ^cgltf.image) -> (bytes: []byte, ext: string, ok: bool) {
	ext = "png"
	if img.mime_type != nil && string(img.mime_type) == "image/jpeg" do ext = "jpg"
	if img.uri == nil {
		if img.buffer_view == nil do return
		view := cgltf.buffer_view_data(img.buffer_view)
		if view == nil do return
		return view[:img.buffer_view.size], ext, true
	}
	uri := string(img.uri)
	if !strings.has_prefix(uri, "data:") do return
	comma := strings.index_byte(uri, ',')
	if comma < 0 do return
	header := uri[:comma]
	if strings.contains(header, "image/jpeg") do ext = "jpg"
	if !strings.has_suffix(header, ";base64") do return
	decoded, err := base64.decode(uri[comma + 1:], allocator = context.temp_allocator)
	if err != nil do return
	return decoded, ext, true
}
