# Light Baker: deferred features

Current scope: DXR path tracer, standard non-directional Unity lightmaps,
albedo / emission with UV, Triplanar and Biplanar mapping.

### 1 Shader features not seen by the baker
- Detail Albedo (x2 / scaled) and Detail Mask in bounce albedo
- POM: bounce hits use the flat base surface, relief is ignored (also in the lightmap UV raster)
- Occlusion map / Mask Map AO as baked AO
- Clear Coat / Sheen: bounce light from coated and cloth surfaces
- Roughness / Metallic: metals bounce as diffuse (albedo only), no glossy GI
- Normal maps in hit shading
- Vertex colors

### 2 Lightmap data
- Directional lightmaps (`DIRLIGHTMAP_COMBINED`) or SH, so normal maps react to baked GI
- Shadowmask for Mixed lights
- Light probes and reflection probes bake
- Per-renderer lightmap scale (component), UV seam fix, instance atlas sharing

### 3 Lights and environment
- Area lights (Rectangle / Disc), light cookies, culling mask / light layers
- `Light.bounceIntensity`, indirect intensity multipliers
- Importance sampled sky, sun disc removal from the captured skybox
- Emissive surfaces as lights (MIS) instead of hit-only emission
- Transparent materials (alpha weighted shadows / bounce)

### 4 Quality and workflow
- Ray cones for hit texture LOD (now a fixed mip)
- Subtexel jitter inside a texel for sharper direct shadow edges
- Async GPU readback, resume after cancel, multi-scene bake
- Denoiser guided by albedo, firefly filter beyond a per-sample clamp
