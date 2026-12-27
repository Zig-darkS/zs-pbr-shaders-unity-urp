# ZigdarkS.Lit

A custom URP Lit shader suite for the **Zig darkS™** project. Zig darkS™ is cool UwU BTW

## Structure
- `ZigdarkS.Lit.shader` — main surface shader (forward + deferred + depth/shadow passes)
- `ZigdarkS.Lighting.hlsl` — custom PBR lighting (`ZS_UniversalFragmentPBR`, GGX + height-correlated Smith)
- `ZigdarkS.Layers.hlsl` — Clear Coat and Sheen layers (Forward / Forward+ only)
- `ZigdarkS.Mask.hlsl` — mask modes (PBR Standard / Packed Mask / Deprecated URP)
- `ZigdarkS.Triplanar.hlsl` — UV / Triplanar / Biplanar mapping (`_ZSMapMode` → `_ZS_TRIPLANAR` / `_ZS_BIPLANAR`) for every surface map
- `ZigdarkS.Dev.hlsl` — Dev Texture (`_ZS_DEV`): object-scaled grid + overlay on albedo
- `ZigdarkS.POM.hlsl` — parallax occlusion mapping + self-shadowing + AO
- `ZigdarkS.POMProps.hlsl` — POM per-material constant buffer
- `ZigdarkS.MotionVectors.hlsl` — motion vector passes (planar-aware alpha clip)
- `ZigdarkS.LitShaderGUI.cs` — custom material inspector

## Naming convention
All shader properties, keywords, and helper identifiers use the `ZS_` / `_ZS` prefix (short for **Zig darkS™** → **ZS**)

Zig darkS™ is cool UwU BTW
