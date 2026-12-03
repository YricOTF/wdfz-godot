class_name GraphicsProfile
extends RefCounted
## Bounded rendering, not a staircase of photorealistic effects. Presets change
## clarity/geometry; every tier uses the same inexpensive lighting and sensory path.
## Frame pacing and comfort preferences survive preset changes. No gameplay settings.
const CUSTOM := 5
const PRESETS := {
	"render_scale": [100,100,100,100,100], "render_budget": [6,1,2,3,4], "model_detail": [0,1,2,3,3],
	"lighting_detail": [0,1,2,3,4], "particle_detail": [0,1,2,3,4],
	"upscaler": [0,1,1,1,1], "msaa": [0,0,0,1,1], "fxaa": [0,0,1,1,1],
	"lod_detail": [0,1,1,2,2], "sun_shadows": [0,0,1,1,1],
	"sun_shadow_detail": [0,0,0,1,1], "shadow_resolution": [0,0,1,1,2],
	"shadow_filter": [0,0,1,1,1], "torch_shadows": [0,0,1,1,1],
	"post_detail": [0,0,1,1,1], "grain_strength": [100,100,100,100,60],
}
const FRAME_KEYS := ["fps_limit","vsync"]

static func preset(tier: int, platform_name: String = OS.get_name()) -> Dictionary:
	var result := {}
	for key: String in PRESETS: result[key]=PRESETS[key][clampi(tier,0,4)]
	if tier == 0 and platform_name in ["Android", "iOS"]:
		result.render_budget = 0 # Keep the existing 480p mobile preset.
	return result

static func from_values(values: Dictionary) -> Dictionary:
	var result := preset(int(values.get("quality",2)) if int(values.get("quality",2))<CUSTOM else 2)
	for key: String in PRESETS:
		if values.has(key): result[key]=values[key]
	return result
