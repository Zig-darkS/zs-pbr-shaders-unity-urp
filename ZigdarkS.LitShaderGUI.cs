#if UNITY_EDITOR
using System;
using UnityEditor;
using UnityEditor.Rendering;
using UnityEditor.Rendering.Universal.ShaderGUI;
using UnityEngine;
using Unity.Scripting.LifecycleManagement;

[NoAutoStaticsCleanup]
public class ZigdarkSLitShaderGUI : BaseShaderGUI
{
    enum MaskMode
    {
        PbrStandard = 0,
        PackedMask = 1,
        DeprecatedUrp = 2
    }

    enum MapMode
    {
        Uv = 0,
        Triplanar = 1,
        Biplanar = 2
    }

    // Foldout state bits. The first four are taken by BaseShaderGUI.Expandable
    [Flags]
    enum Category
    {
        Detail = 1 << 4,
        Lighting = 1 << 5,
        Pom = 1 << 6,
        SelfShadow = 1 << 7,
        PomAO = 1 << 8,
        ClearCoat = 1 << 9,
        Sheen = 1 << 10
    }

    const float MaskModeVersion = 1f;
    const float LightingVersion = 1f;

    static readonly string[] MaskModeNames = { "PBR Standard (Default)", "Packed Mask", "Deprecated URP" };
    static readonly string[] SmoothnessSourceNames = { "Metallic Alpha (Default)", "Albedo Alpha" };
    static readonly string[] MapModeNames = { "UV (Default)", "Triplanar", "Biplanar (Recommended over Triplanar)" };

    static readonly GUIContent MaskModeLabel = new GUIContent(
        "Mask Mode",
        "PBR Standard: separate Metallic / Roughness / Occlusion / Height maps.\n" +
        "Packed Mask: one map (R = Metallic, G = AO, B = Height, A = Roughness).\n" +
        "Deprecated URP: classic URP Lit inputs (Metallic + Smoothness).");

    static readonly GUIContent MapModeLabel = new GUIContent(
        "Mapping",
        "UV: maps follow the mesh UVs (Tiling/Offset below).\n" +
        "Triplanar: maps are projected in world space along X/Y/Z and blended by the surface normal.\n" +
        "Biplanar: same world-space projection, but only the two best axes are sampled (cheaper,\n" +
        "sharper transitions near the diagonals).\n" +
        "Every map (albedo, normals, masks, height, detail) uses the same weights and the same\n" +
        "Tiling, so they stay aligned on slopes and seams.");

    static readonly GUIContent DevLabel = new GUIContent(
        "Dev Texture",
        "Prototype grid over the albedo. Follows the object's position and rotation, keeps its size\n" +
        "when the object is scaled, needs no UVs.");

    static readonly GUIContent DevGridLabel = new GUIContent(
        "Grid Texture", "Alpha x Color alpha = coverage of the grid.");

    static readonly GUIContent DevOverlayLabel = new GUIContent(
        "Overlay Texture", "Only alpha is used, as a mask for the Color.");

    static readonly GUIContent AlbedoLabel = new GUIContent("Albedo Map", "Albedo (RGB) and Alpha (A).");

    static readonly GUIContent MetallicLabel = new GUIContent(
        "Metallic Map", "R channel (import with sRGB off). Without a map the slider is used.");

    static readonly GUIContent RoughnessLabel = new GUIContent(
        "Roughness Map", "R channel (import with sRGB off). Without a map the slider is used.");

    static readonly GUIContent MaskMapLabel = new GUIContent(
        "Mask Map", "R = Metallic, G = Ambient Occlusion, B = POM Height, A = Roughness (import with sRGB off).");

    static readonly GUIContent UrpMetallicLabel = new GUIContent(
        "Metallic Map", "RGB: R = Metallic, A = Smoothness.");

    static readonly GUIContent OcclusionLabel = new GUIContent("Occlusion Map", "G channel.");

    static readonly GUIContent HeightLabel = new GUIContent(
        "Height Map", "Height for POM. Depth settings are in Parallax Occlusion Mapping.");

    static readonly GUIContent ClearCoatMapLabel = new GUIContent(
        "Clear Coat Map", "R = Mask, G = Roughness (import with sRGB off). Multiplies the sliders.");

    static readonly GUIContent CoatIorLabel = new GUIContent(
        "IOR", "Index of refraction of the coat. 1.5: varnish, plastic. Higher reflects more.");

    static readonly GUIContent CoatNormalInfluenceLabel = new GUIContent(
        "Normal Map Influence",
        "How much the coat follows the base normal and detail maps.\n" +
        "0: smooth film over the relief. 1: the coat repeats it.");

    static readonly GUIContent CoatNormalMapLabel = new GUIContent(
        "Coat Normal Map", "Own relief of the coat (scratches, orange peel). Uses the albedo tiling.");

    static readonly GUIContent SheenMapLabel = new GUIContent(
        "Sheen Map", "RGB = Color, A = Roughness. Multiplies the values below.");

    static readonly GUIContent DepthLabel = new GUIContent(
        "POM Write Depth",
        "Write displaced depth (SV_Depth) in all passes: Forward/GBuffer/DepthOnly/DepthNormals.\n" +
        "SSAO, SSR, soft particles, geometry intersections and depth texture will account for relief.\n" +
        "Downside: early-Z is disabled for this material.");

    // A two-state lighting setting; the keyword is enabled for the second state
    sealed class LightingOption
    {
        public readonly string Property;
        public readonly string Keyword;
        public readonly GUIContent Label;
        public readonly string[] Names;

        public LightingOption(string property, string keyword, string label, string tooltip, params string[] names)
        {
            Property = property;
            Keyword = keyword;
            Label = new GUIContent(label, tooltip);
            Names = names;
        }
    }

    static readonly LightingOption[] LightingOptions =
    {
        new LightingOption("_ZSDiffuseModel", "_ZS_DIFFUSE_LAMBERT", "Diffuse",
            "Burley: roughness dependent, retro-reflection at grazing angles.\nLambert: as in URP Lit.",
            "Burley (Default)", "Lambert"),
        new LightingOption("_ZSSpecularModel", "_ZS_SPECULAR_URP", "Specular",
            "GGX Smith: height-correlated visibility + Schlick Fresnel.\nURP: the cheaper URP Lit approximation.",
            "GGX Smith (Default)", "URP"),
        new LightingOption("_ZSEnergyModel", "_ZS_ENERGY_COMP_OFF", "Energy Compensation",
            "Multi Scatter: returns the energy rough metals lose with single scattering.",
            "Multi Scatter (Default)", "None"),
        new LightingOption("_ZSEnvBrdfModel", "_ZS_ENV_BRDF_URP", "Environment BRDF",
            "Split Sum: analytical environment BRDF.\nURP: the pow4 Fresnel approximation of URP Lit.",
            "Split Sum (Default)", "URP"),
        new LightingOption("_ZSSpecOcclusionModel", "_ZS_SPEC_OCCLUSION_URP", "Specular Occlusion",
            "How ambient occlusion darkens reflections.",
            "Lagarde (Default)", "URP (AO)"),
        new LightingOption("_ZSHorizonModel", "_ZS_HORIZON_OFF", "Horizon Occlusion",
            "Fade: hides reflections that point below the geometric surface.",
            "Fade (Default)", "None"),
        new LightingOption("_ZSDiffuseHorizonModel", "_ZS_DIFFUSE_HORIZON_OFF", "Diffuse Horizon Occlusion",
            "Clip: ambient diffuse light is reduced where the normal map leans away from the geometric\n" +
            "surface, as the part of the sky behind the real surface is not visible. Flat areas are unchanged.",
            "Clip (Default)", "None"),
        new LightingOption("_ZSDiffuseAOModel", "_ZS_DIFFUSE_AO_URP", "Diffuse AO",
            "Multi Bounce: occlusion is lighter and tinted on bright albedo.",
            "Multi Bounce (Default)", "URP (Linear)"),
        new LightingOption("_ZSReflectionDirModel", "_ZS_REFLECTION_MIRROR", "Reflection Direction",
            "Dominant: rough surfaces sample reflections closer to the normal.\nMirror: as in URP Lit.",
            "Dominant (Default)", "Mirror"),
        new LightingOption("_ZSTerminatorModel", "_ZS_TERMINATOR_OFF", "Geometric Terminator",
            "Fade: direct light is faded by the geometric (vertex) normal, so normal map relief is not lit\n" +
            "on the side facing away from the light (pores on the dark side of a sphere). Smooth, no hard line.",
            "Fade (Default)", "None"),
    };

    // Default first; the values follow the shader enum (2, 1, 0)
    static readonly string[] SpecularAANames = { "Geometric + Normal Map (Default)", "Geometric", "None" };
    static readonly int[] SpecularAAValues = { 2, 1, 0 };

    static readonly GUIContent SpecularAALabel = new GUIContent(
        "Specular AA",
        "Geometric: widens roughness by the vertex normal derivatives (normal maps are not included).\n" +
        "Geometric + Normal Map: also estimates normal map variance inside the pixel (4 extra taps,\n" +
        "needs a Normal Map), so highlights stop shimmering at distance.");

    static readonly GUIContent LockLightingLabel = new GUIContent(
        "Lock Lighting Models",
        "On: ZigdarkS lighting models only, the URP-like options below cannot be selected.\n" +
        "Off: pick them one by one to experiment. Your choices are kept while locked.\n" +
        "Specular AA is not affected.");

    MaterialProperty[] _props;

    // —————————————————————————————————————————————————————————————————————————
    //  Inspector
    // —————————————————————————————————————————————————————————————————————————

    public override void OnGUI(MaterialEditor materialEditorIn, MaterialProperty[] properties)
    {
        _props = properties;
        MigrateTargets(materialEditorIn);
        base.OnGUI(materialEditorIn, properties);
        SyncTargets(materialEditorIn);
    }

    public override void FillAdditionalFoldouts(MaterialHeaderScopeList list)
    {
        list.RegisterHeaderScope(new GUIContent("Detail Inputs"), Category.Detail, _ => DrawDetail());
        list.RegisterHeaderScope(new GUIContent("Lighting"), Category.Lighting, DrawLighting);
        list.RegisterHeaderScope(new GUIContent("Clear Coat"), Category.ClearCoat, _ => DrawClearCoat());
        list.RegisterHeaderScope(new GUIContent("Sheen"), Category.Sheen, _ => DrawSheen());
        list.RegisterHeaderScope(new GUIContent("Parallax Occlusion Mapping"), Category.Pom, DrawPom);
        list.RegisterHeaderScope(new GUIContent("Self Shadow"), Category.SelfShadow, _ => DrawSelfShadow());
        list.RegisterHeaderScope(new GUIContent("POM Ambient Occlusion"), Category.PomAO, _ => DrawPomAO());
    }

    // Mask mode first, then Albedo Map, then only the fields of the selected mode
    public override void DrawSurfaceInputs(Material material)
    {
        var modeProp = Prop("_ZSMaskMode");
        DrawMaskModePopup(modeProp);
        EditorGUILayout.Space();

        if (baseMapProp != null)
            materialEditor.TexturePropertySingleLine(AlbedoLabel, baseMapProp, baseColorProp);

        bool mixed = modeProp == null || modeProp.hasMixedValue;
        MaskMode mode = GetMode(material);

        if (mixed)
            EditorGUILayout.HelpBox("Selected materials use different mask modes.", MessageType.Info);
        else if (mode == MaskMode.PbrStandard)
            DrawPbrStandardInputs();
        else if (mode == MaskMode.PackedMask)
            DrawPackedInputs();
        else
            DrawDeprecatedUrpInputs(material);

        DrawNormalArea(materialEditor, Prop("_BumpMap"), Prop("_BumpScale"));

        if (!mixed && mode != MaskMode.PackedMask)
        {
            DrawTexture("_ParallaxMap", HeightLabel);
            var occlusion = Prop("_OcclusionMap");
            if (occlusion != null)
                materialEditor.TexturePropertySingleLine(OcclusionLabel, occlusion,
                    occlusion.textureValue != null ? Prop("_OcclusionStrength") : null);
        }

        DrawEmissionProperties(material, true);

        EditorGUILayout.Space();
        DrawMapModePopup(Prop("_ZSMapMode"));
        DrawTileOffset(materialEditor, baseMapProp);

        EditorGUILayout.Space();
        DrawDevTexture();
    }

    void DrawDevTexture()
    {
        var toggle = Prop("_ZSDev");
        if (toggle == null) return;

        materialEditor.ShaderProperty(toggle, DevLabel);
        if (toggle.floatValue <= 0.5f) return;

        EditorGUI.indentLevel++;
        var grid = Prop("_ZSDevGridMap");
        if (grid != null)
            materialEditor.TexturePropertySingleLine(DevGridLabel, grid, Prop("_ZSDevGridColor"));
        var overlay = Prop("_ZSDevOverlayMap");
        if (overlay != null)
            materialEditor.TexturePropertySingleLine(DevOverlayLabel, overlay, Prop("_ZSDevOverlayColor"));
        DrawDevTilingOffset(Prop("_ZSDevST"));
        EditorGUI.indentLevel--;
    }

    // One Vector4: xy = tiling, zw = offset, shared by both dev textures
    void DrawDevTilingOffset(MaterialProperty p)
    {
        if (p == null) return;
        Vector4 st = p.vectorValue;

        bool prevMixed = EditorGUI.showMixedValue;
        EditorGUI.showMixedValue = p.hasMixedValue;
        EditorGUI.BeginChangeCheck();
        Vector2 tiling = EditorGUILayout.Vector2Field("Tiling (per meter)", new Vector2(st.x, st.y));
        Vector2 offset = EditorGUILayout.Vector2Field("Offset", new Vector2(st.z, st.w));
        if (EditorGUI.EndChangeCheck())
        {
            materialEditor.RegisterPropertyChangeUndo("Dev Tiling Offset");
            p.vectorValue = new Vector4(tiling.x, tiling.y, offset.x, offset.y);
        }
        EditorGUI.showMixedValue = prevMixed;
    }

    void DrawMapModePopup(MaterialProperty p) => DrawPopup(p, MapModeLabel, MapModeNames);

    void DrawMaskModePopup(MaterialProperty p) => DrawPopup(p, MaskModeLabel, MaskModeNames);

    // values: display order -> stored value (when it differs from the index)
    void DrawPopup(MaterialProperty p, GUIContent label, string[] names, int[] values = null)
    {
        if (p == null) return;
        int index = Mathf.RoundToInt(p.floatValue);
        if (values != null)
        {
            index = Array.IndexOf(values, index);
            if (index < 0) index = 0;
        }
        bool prevMixed = EditorGUI.showMixedValue;
        EditorGUI.showMixedValue = p.hasMixedValue;
        EditorGUI.BeginChangeCheck();
        int selected = EditorGUILayout.Popup(label, index, names);
        if (EditorGUI.EndChangeCheck())
        {
            materialEditor.RegisterPropertyChangeUndo(label.text);
            p.floatValue = values != null ? values[selected] : selected;
        }
        EditorGUI.showMixedValue = prevMixed;
    }

    void DrawPbrStandardInputs()
    {
        DrawMapOrSlider(MetallicLabel, "_MetallicGlossMap", "_Metallic");
        DrawMapOrSlider(RoughnessLabel, "_ZSRoughnessMap", "_ZSRoughnessValue");
    }

    void DrawPackedInputs()
    {
        var maskMap = Prop("_ZSMaskMap");
        if (maskMap == null) return;

        materialEditor.TexturePropertySingleLine(MaskMapLabel, maskMap);
        if (maskMap.textureValue == null)
        {
            EditorGUILayout.HelpBox(
                "Assign Mask Map (R: Metallic, G: AO, B: POM Height, A: Roughness). " +
                "While it's missing, the PBR Standard slider values are used.",
                MessageType.Info);
            return;
        }

        EditorGUI.indentLevel += 2;
        Draw("_ZSRoughnessScale", "Roughness Multiplier");
        Draw("_OcclusionStrength", "Occlusion Strength");
        EditorGUI.indentLevel -= 2;
    }

    void DrawDeprecatedUrpInputs(Material material)
    {
        DrawMapOrSlider(UrpMetallicLabel, "_MetallicGlossMap", "_Metallic");

        EditorGUI.indentLevel += 2;
        Draw("_Smoothness", "Smoothness");

        var channel = Prop("_SmoothnessTextureChannel");
        if (channel != null)
        {
            // Albedo alpha can hold smoothness only on opaque materials
            bool opaque = IsOpaque(material);
            bool prevMixed = EditorGUI.showMixedValue;
            EditorGUI.showMixedValue = channel.hasMixedValue;
            using (new EditorGUI.DisabledScope(!opaque))
            {
                EditorGUI.BeginChangeCheck();
                int source = EditorGUILayout.Popup("Source",
                    opaque ? Mathf.RoundToInt(channel.floatValue) : 0, SmoothnessSourceNames);
                if (EditorGUI.EndChangeCheck())
                {
                    materialEditor.RegisterPropertyChangeUndo("Smoothness Source");
                    channel.floatValue = source;
                }
            }
            EditorGUI.showMixedValue = prevMixed;
        }
        EditorGUI.indentLevel -= 2;
    }

    void DrawDetail()
    {
        DrawTexture("_DetailMask", new GUIContent("Mask", "Alpha channel."));

        var albedo = Prop("_DetailAlbedoMap");
        var normal = Prop("_DetailNormalMap");
        if (albedo == null || normal == null) return;

        materialEditor.TexturePropertySingleLine(new GUIContent("Detail Albedo x2"), albedo,
            albedo.textureValue != null ? Prop("_DetailAlbedoMapScale") : null);
        materialEditor.TexturePropertySingleLine(new GUIContent("Detail Normal Map"), normal,
            normal.textureValue != null ? Prop("_DetailNormalMapScale") : null);
        materialEditor.TextureScaleOffsetProperty(albedo);
    }

    void DrawLighting(Material material)
    {
        var lockProp = Prop("_ZSLockLighting");
        Draw("_ZSLockLighting", LockLightingLabel);
        bool locked = lockProp != null && (lockProp.hasMixedValue || lockProp.floatValue > 0.5f);
        using (new EditorGUI.DisabledScope(locked))
        {
            foreach (var option in LightingOptions)
            {
                // Show what is actually rendered: the default, not the stored choice
                if (locked)
                    EditorGUILayout.Popup(option.Label, 0, option.Names);
                else
                    DrawPopup(Prop(option.Property), option.Label, option.Names);
            }
        }

        EditorGUILayout.Space();
        var specularAA = Prop("_ZSSpecularAA");
        if (specularAA != null)
        {
            DrawPopup(specularAA, SpecularAALabel, SpecularAANames, SpecularAAValues);
            if (Mathf.RoundToInt(specularAA.floatValue) == 2)
            {
                EditorGUI.indentLevel++;
                Draw("_ZSToksvigStrength", "Normal Map Strength");
                EditorGUI.indentLevel--;
            }
        }

        EditorGUILayout.Space();
        Draw("_SpecularHighlights", LitGUI.Styles.highlightsText);
        Draw("_EnvironmentReflections", LitGUI.Styles.reflectionsText);

        bool isTransparent = !IsOpaque(material);
        bool ssrForcedOff = isTransparent
            && material.HasProperty("_ScreenSpaceReflectionsContributeTransparent")
            && material.GetFloat("_ScreenSpaceReflectionsContributeTransparent") == 0f;
        using (new EditorGUI.DisabledScope(ssrForcedOff))
            Draw("_ScreenSpaceReflections", LitGUI.Styles.screenSpaceReflectionsText);
        if (isTransparent)
            Draw("_ScreenSpaceReflectionsContributeTransparent",
                LitGUI.Styles.screenSpaceReflectionsContributeTransparentText);
    }

    void DrawPom(Material material)
    {
        bool packed = GetMode(material) == MaskMode.PackedMask;

        if (!HasHeight(material))
            EditorGUILayout.HelpBox(
                packed
                    ? "POM disabled: Mask Map not assigned (height is channel B)."
                    : "POM disabled: Height Map not assigned (Surface Inputs → Height Map).",
                MessageType.Info);

        // ——— Height Source ———————————————————————————————————————————————————
        EditorGUILayout.LabelField("Height Source", EditorStyles.miniBoldLabel);
        if (!packed) // packed mode always reads channel B
            Draw("_ZSPomHeightChannel", "Height Channel (R/G/B/A)");
        Draw("_Parallax", "Height Scale (m)");
        Draw("_ZSPomHeightBias", "Height Bias");

        // ——— Ray Parameters ——————————————————————————————————————————————————
        EditorGUILayout.Space();
        EditorGUILayout.LabelField("Ray March", EditorStyles.miniBoldLabel);
        Draw("_ZSPomMinSteps", "Min Steps");
        Draw("_ZSPomMaxSteps", "Max Steps");
        Draw("_ZSPomRefineSteps", "Refine Steps (bisection)");
        Draw("_ZSPomPixelsPerStep", "Pixels per Step");

        // ——— Fade / Culling ——————————————————————————————————————————————————
        EditorGUILayout.Space();
        EditorGUILayout.LabelField("Fade / Culling", EditorStyles.miniBoldLabel);
        Draw("_ZSPomFadeStartPx", "Fade Start (px)");
        Draw("_ZSPomFadeEndPx", "Fade End (px)");
        Draw("_ZSPomMaxDistance", "Max Distance (m, 0=off)");

        // ——— Depth Write —————————————————————————————————————————————————————
        EditorGUILayout.Space();
        Draw("_ZSPomDepthWrite", DepthLabel);
    }

    void DrawClearCoat()
    {
        var toggle = Prop("_ZSClearCoat");
        if (toggle == null) return;

        materialEditor.ShaderProperty(toggle, "Clear Coat");
        using (new EditorGUI.DisabledScope(toggle.floatValue <= 0.5f))
        {
            EditorGUI.indentLevel++;
            DrawTexture("_ZSClearCoatMap", ClearCoatMapLabel);
            Draw("_ZSClearCoatMask", "Mask");
            Draw("_ZSClearCoatRoughness", "Roughness");
            Draw("_ZSClearCoatIOR", CoatIorLabel);
            Draw("_ZSClearCoatNormalInfluence", CoatNormalInfluenceLabel);
            var coatNormal = Prop("_ZSClearCoatNormalMap");
            if (coatNormal != null)
                materialEditor.TexturePropertySingleLine(CoatNormalMapLabel, coatNormal,
                    coatNormal.textureValue != null ? Prop("_ZSClearCoatNormalScale") : null);
            EditorGUI.indentLevel--;
        }
        EditorGUILayout.HelpBox("Forward / Forward+ only.", MessageType.None);
    }

    void DrawSheen()
    {
        var toggle = Prop("_ZSSheen");
        if (toggle == null) return;

        materialEditor.ShaderProperty(toggle, "Sheen");
        using (new EditorGUI.DisabledScope(toggle.floatValue <= 0.5f))
        {
            EditorGUI.indentLevel++;
            DrawTexture("_ZSSheenMap", SheenMapLabel);
            Draw("_ZSSheenColor", "Color");
            Draw("_ZSSheenRoughness", "Roughness");
            EditorGUI.indentLevel--;
        }
        EditorGUILayout.HelpBox("Forward / Forward+ only.", MessageType.None);
    }

    // Forward / Forward+ only
    void DrawSelfShadow()
    {
        var pomShadow = Prop("_ZSPomSelfShadow");
        if (pomShadow != null)
        {
            materialEditor.ShaderProperty(pomShadow, "POM Self Shadow");
            // Parameters are always visible but inactive while the toggle is off
            using (new EditorGUI.DisabledScope(pomShadow.floatValue <= 0.5f))
            {
                EditorGUI.indentLevel++;
                Draw("_ZSPomShadowStrength", "Strength");
                Draw("_ZSPomShadowSteps", "Steps");
                Draw("_ZSPomShadowHardness", "Hardness");
                EditorGUI.indentLevel--;
            }
        }

        var normalShadow = Prop("_ZSNormalSelfShadow");
        if (normalShadow != null)
        {
            materialEditor.ShaderProperty(normalShadow, "Normal Map Self Shadow");
            using (new EditorGUI.DisabledScope(normalShadow.floatValue <= 0.5f))
            {
                EditorGUI.indentLevel++;
                Draw("_ZSNormalShadowStrength", "Strength");
                Draw("_ZSNormalShadowSharpness", "Sharpness");
                Draw("_ZSNormalShadowBias", "Bias");
                Draw("_ZSNormalShadowLength", "Length (m)");
                Draw("_ZSNormalShadowSteps", "Steps");
                EditorGUI.indentLevel--;
            }
        }
    }

    // HBAO-lite from the height map
    void DrawPomAO()
    {
        var ao = Prop("_ZSPomAmbientOcclusion");
        if (ao == null) return;

        materialEditor.ShaderProperty(ao, "POM Ambient Occlusion");
        using (new EditorGUI.DisabledScope(ao.floatValue <= 0.5f))
        {
            EditorGUI.indentLevel++;
            Draw("_ZSPomAOStrength", "Strength");
            Draw("_ZSPomAORange", "Range (x Height Scale)");
            Draw("_ZSPomAOSteps", "Steps per Direction");
            EditorGUI.indentLevel--;
        }
        EditorGUILayout.HelpBox(
            "HBAO-lite: 8 directions x N steps around the POM hit. " +
            "Shades only GI/ambient (not direct light). " +
            "Range = search radius in Height Scale units (m).",
            MessageType.None);
    }

    // —————————————————————————————————————————————————————————————————————————
    //  Property helpers
    // —————————————————————————————————————————————————————————————————————————

    MaterialProperty Prop(string name) => FindProperty(name, _props, false);

    void Draw(string name, string label)
    {
        var p = Prop(name);
        if (p != null) materialEditor.ShaderProperty(p, label);
    }

    void Draw(string name, GUIContent label)
    {
        var p = Prop(name);
        if (p != null) materialEditor.ShaderProperty(p, label);
    }

    void DrawTexture(string name, GUIContent label)
    {
        var p = Prop(name);
        if (p != null) materialEditor.TexturePropertySingleLine(label, p);
    }

    // The slider is shown only while no map is assigned
    void DrawMapOrSlider(GUIContent label, string map, string slider)
    {
        var p = Prop(map);
        if (p != null)
            materialEditor.TexturePropertySingleLine(label, p, p.textureValue == null ? Prop(slider) : null);
    }

    // —————————————————————————————————————————————————————————————————————————
    //  Material state
    // —————————————————————————————————————————————————————————————————————————

    static MaskMode GetMode(Material m)
    {
        return m.HasProperty("_ZSMaskMode")
            ? (MaskMode)Mathf.RoundToInt(m.GetFloat("_ZSMaskMode"))
            : MaskMode.PbrStandard;
    }

    static bool IsOpaque(Material m)
    {
        return !m.HasProperty("_Surface") || (SurfaceType)m.GetFloat("_Surface") == SurfaceType.Opaque;
    }

    static bool HasTex(Material m, string prop)
    {
        return m.HasProperty(prop) && m.GetTexture(prop) != null;
    }

    static bool IsOn(Material m, string prop)
    {
        return m.HasProperty(prop) && m.GetFloat(prop) > 0.5f;
    }

    // In packed mode, height lies in the mask's B channel
    static bool HasHeight(Material m)
    {
        return HasTex(m, GetMode(m) == MaskMode.PackedMask ? "_ZSMaskMap" : "_ParallaxMap");
    }

    static void SetKw(Material m, string keyword, bool on)
    {
        if (m.IsKeywordEnabled(keyword) == on) return;
        if (on) m.EnableKeyword(keyword);
        else m.DisableKeyword(keyword);
    }

    // One-time upgrade of materials saved before _ZSMaskMode existed, so they keep their look:
    // packed stays packed, materials relying on URP smoothness maps go to Deprecated URP,
    // the rest become PBR Standard with Roughness = 1 - Smoothness
    static bool Migrate(Material m)
    {
        if (!m.HasProperty("_ZSMaskModeVersion") || m.GetFloat("_ZSMaskModeVersion") >= MaskModeVersion)
            return false;

        if (GetMode(m) == MaskMode.PbrStandard)
        {
            if (IsOn(m, "_ZSPackedMask"))
                m.SetFloat("_ZSMaskMode", (float)MaskMode.PackedMask);
            else if (HasTex(m, "_MetallicGlossMap") || IsOn(m, "_SmoothnessTextureChannel"))
                m.SetFloat("_ZSMaskMode", (float)MaskMode.DeprecatedUrp);
            else if (m.HasProperty("_Smoothness"))
                m.SetFloat("_ZSRoughnessValue", 1f - m.GetFloat("_Smoothness"));
        }

        m.SetFloat("_ZSMaskModeVersion", MaskModeVersion);
        EditorUtility.SetDirty(m);
        return true;
    }

    // Materials saved with the Enhanced Lighting toggle keep a close look: turned off becomes the
    // URP-like variant of every option, otherwise only the Specular AA choice is carried over
    static void MigrateLighting(Material m)
    {
        if (!m.HasProperty("_ZSLightingVersion") || m.GetFloat("_ZSLightingVersion") >= LightingVersion)
            return;

        if (!IsOn(m, "_ZSEnhancedLighting"))
        {
            foreach (var option in LightingOptions)
                m.SetFloat(option.Property, 1f);
            if (m.HasProperty("_ZSLockLighting"))
                m.SetFloat("_ZSLockLighting", 0f);   // keep the URP-like look
            m.SetFloat("_ZSSpecularAA", 0f);
        }
        else if (!IsOn(m, "_ZSNormalToksvig"))
        {
            m.SetFloat("_ZSSpecularAA", 1f);
        }

        m.SetFloat("_ZSLightingVersion", LightingVersion);
        EditorUtility.SetDirty(m);
    }

    static void MigrateTargets(MaterialEditor editor)
    {
        foreach (var t in editor.targets)
        {
            if (!(t is Material m)) continue;
            Migrate(m);
            MigrateLighting(m);
        }
    }

    static void SyncTargets(MaterialEditor editor)
    {
        foreach (var t in editor.targets)
            if (t is Material m) SyncKeywords(m);
    }

    // [Toggle(KEYWORD)] toggles: insure keyword synchronization with the float property,
    // so the material state matches the inspector ticks even on old materials
    static void SyncToggleKeyword(Material m, string prop, string keyword)
    {
        if (!m.HasProperty(prop)) return;
        SetKw(m, keyword, m.GetFloat(prop) > 0.5f);
    }

    // Maps hidden by the current mask mode must not affect the material
    static void SyncKeywords(Material m)
    {
        MaskMode mode = GetMode(m);
        bool packedMode = mode == MaskMode.PackedMask;
        // Packed mask is active only if a texture is assigned, otherwise PBR slider values are used
        bool packed = packedMode && HasTex(m, "_ZSMaskMap");

        SetKw(m, "_ZS_PACKED_MASK", packed);
        SetKw(m, "_ZS_PBR_MASK", mode != MaskMode.DeprecatedUrp && !packed);
        SetKw(m, "_ZS_ROUGHNESSMAP", mode == MaskMode.PbrStandard && HasTex(m, "_ZSRoughnessMap"));
        MapMode mapMode = m.HasProperty("_ZSMapMode")
            ? (MapMode)Mathf.RoundToInt(m.GetFloat("_ZSMapMode"))
            : MapMode.Uv;
        SetKw(m, "_ZS_TRIPLANAR", mapMode == MapMode.Triplanar);
        SetKw(m, "_ZS_BIPLANAR", mapMode == MapMode.Biplanar);
        SetKw(m, "_METALLICSPECGLOSSMAP", !packedMode && HasTex(m, "_MetallicGlossMap"));
        SetKw(m, "_OCCLUSIONMAP", !packedMode && HasTex(m, "_OcclusionMap"));
        SetKw(m, "_SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A",
            mode == MaskMode.DeprecatedUrp && IsOn(m, "_SmoothnessTextureChannel") && IsOpaque(m));

        // Metallic workflow only; also clears keywords left on older materials
        SetKw(m, "_SPECULAR_SETUP", false);
        SetKw(m, "_ZS_ROUGHNESS", false);

        // Lighting options; also clears the keyword of the removed toggle
        bool locked = IsOn(m, "_ZSLockLighting");
        foreach (var option in LightingOptions)
            SetKw(m, option.Keyword, !locked && IsOn(m, option.Property));
        int specularAA = m.HasProperty("_ZSSpecularAA") ? Mathf.RoundToInt(m.GetFloat("_ZSSpecularAA")) : 2;
        SetKw(m, "_ZS_SPECULAR_AA_OFF", specularAA == 0);
        SetKw(m, "_ZS_NORMAL_TOKSVIG", specularAA == 2);
        SetKw(m, "_ZS_ENHANCED_LIGHTING", false);

        // [Toggle(...)] toggles — synchronize their keywords with float properties
        SyncToggleKeyword(m, "_ZSPomDepthWrite", "_ZS_POM_DEPTH_WRITE");
        SyncToggleKeyword(m, "_ZSPomSelfShadow", "_ZS_POM_SELF_SHADOW");
        SyncToggleKeyword(m, "_ZSNormalSelfShadow", "_ZS_NORMAL_SELF_SHADOW");
        SyncToggleKeyword(m, "_ZSClearCoat", "_ZS_CLEARCOAT");
        SyncToggleKeyword(m, "_ZSSheen", "_ZS_SHEEN");
        SyncToggleKeyword(m, "_ZSDev", "_ZS_DEV");
        SetKw(m, "_ZS_COAT_NORMALMAP", IsOn(m, "_ZSClearCoat") && HasTex(m, "_ZSClearCoatNormalMap"));

        SetKw(m, "_NORMALMAP", HasTex(m, "_BumpMap") || HasTex(m, "_DetailNormalMap"));

        bool pomOn = HasHeight(m);
        SetKw(m, "_PARALLAXMAP", pomOn);

        // POM AO only makes sense when POM actually works
        // The [Toggle] itself synchronizes the keyword on click, but here we insure
        // the case where Height/Mask Map was assigned AFTER enabling AO
        SetKw(m, "_ZS_POM_AMBIENT_OCCLUSION", pomOn && IsOn(m, "_ZSPomAmbientOcclusion"));
    }

    static void SetDetailKeywords(Material m)
    {
        if (!m.HasProperty("_DetailAlbedoMap") || !m.HasProperty("_DetailNormalMap")
            || !m.HasProperty("_DetailAlbedoMapScale"))
            return;

        bool scaled = m.GetFloat("_DetailAlbedoMapScale") != 1.0f;
        bool hasDetail = HasTex(m, "_DetailAlbedoMap") || HasTex(m, "_DetailNormalMap");
        SetKw(m, "_DETAIL_MULX2", !scaled && hasDetail);
        SetKw(m, "_DETAIL_SCALED", scaled && hasDetail);
    }

    public override void ValidateMaterial(Material material)
    {
        Migrate(material);
        MigrateLighting(material);
        SetMaterialKeywords(material, LitGUI.SetMaterialKeywords, SetDetailKeywords);
        UpdateEmissionColor(material);
        SyncKeywords(material); // last: overrides URP's choices according to the mask mode
    }

    public override void AssignNewShaderToMaterial(Material material, Shader oldShader, Shader newShader)
    {
        base.AssignNewShaderToMaterial(material, oldShader, newShader);
        SetupMaterialBlendMode(material);
        ValidateMaterial(material);
    }
}
#endif
