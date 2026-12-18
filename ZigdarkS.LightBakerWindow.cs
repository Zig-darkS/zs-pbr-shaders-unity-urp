#if UNITY_EDITOR
using UnityEditor;
using UnityEngine;

// Window > ZigdarkS > Light Baker
public sealed class ZSLightBakerWindow : EditorWindow
{
    static readonly int[] AtlasSizes = { 512, 1024, 2048, 4096 };
    static readonly string[] AtlasSizeNames = { "512", "1024", "2048", "4096" };

    [SerializeField] ZSLightBakeSettings _s = new ZSLightBakeSettings();

    ZSLightBaker _baker;
    string _error;
    Vector2 _scroll;

    [MenuItem("Window/ZigdarkS/Light Baker")]
    static void Open() => GetWindow<ZSLightBakerWindow>("ZS Light Baker");

    void OnEnable() { EditorApplication.update += Tick; }

    void OnDisable()
    {
        EditorApplication.update -= Tick;
        _baker?.Cancel();
    }

    void Tick()
    {
        if (_baker != null && _baker.Running)
        {
            _baker.Step();
            Repaint();
        }
    }

    void OnGUI()
    {
        bool running = _baker != null && _baker.Running;
        _scroll = EditorGUILayout.BeginScrollView(_scroll);

        using (new EditorGUI.DisabledScope(running))
        {
            EditorGUILayout.LabelField("Quality", EditorStyles.boldLabel);
            _s.texelsPerUnit = Mathf.Max(1f, EditorGUILayout.FloatField(new GUIContent("Texels per Unit", "Lightmap resolution in texels per world unit."), _s.texelsPerUnit));
            _s.atlasSize = EditorGUILayout.IntPopup("Atlas Size", _s.atlasSize, AtlasSizeNames, AtlasSizes);
            _s.padding = EditorGUILayout.IntSlider("Padding (texels)", _s.padding, 1, 16);
            _s.samples = Mathf.Max(1, EditorGUILayout.IntField("Samples", _s.samples));
            _s.samplesPerDispatch = Mathf.Max(1, EditorGUILayout.IntField(new GUIContent("Samples per Dispatch", "Raise only if the GPU is idle between dispatches, lower if the driver times out."), _s.samplesPerDispatch));
            _s.maxBounces = EditorGUILayout.IntSlider("Max Bounces", _s.maxBounces, 1, 16);
            _s.bias = EditorGUILayout.FloatField(new GUIContent("Ray Bias (m)", "Offset along the normal against self intersection."), _s.bias);
            _s.fireflyClamp = EditorGUILayout.FloatField(new GUIContent("Firefly Clamp", "Max radiance of one sample."), _s.fireflyClamp);
            _s.hitMip = EditorGUILayout.Slider(new GUIContent("Hit Texture Mip", "Mip of albedo / emission fetched at ray hits."), _s.hitMip, 0f, 6f);

            EditorGUILayout.Space();
            EditorGUILayout.LabelField("Environment", EditorStyles.boldLabel);
            _s.sky = (ZSLightBakeSettings.SkyMode)EditorGUILayout.EnumPopup("Sky", _s.sky);
            if (_s.sky == ZSLightBakeSettings.SkyMode.Color)
                _s.skyColor = EditorGUILayout.ColorField(new GUIContent("Sky Color"), _s.skyColor, true, false, true);
            else if (_s.sky == ZSLightBakeSettings.SkyMode.Cubemap)
                _s.skyCubemap = (Cubemap)EditorGUILayout.ObjectField("Cubemap", _s.skyCubemap, typeof(Cubemap), false);
            _s.skyIntensity = EditorGUILayout.FloatField("Sky Intensity", _s.skyIntensity);

            EditorGUILayout.Space();
            EditorGUILayout.LabelField("Post Process", EditorStyles.boldLabel);
            _s.denoise = EditorGUILayout.Toggle("Denoise", _s.denoise);
            if (_s.denoise)
            {
                EditorGUI.indentLevel++;
                _s.denoiseRadius = EditorGUILayout.IntSlider("Radius", _s.denoiseRadius, 1, 6);
                _s.denoisePosSigma = EditorGUILayout.FloatField("Position Sigma (m)", _s.denoisePosSigma);
                _s.denoiseNormalPower = EditorGUILayout.FloatField("Normal Power", _s.denoiseNormalPower);
                EditorGUI.indentLevel--;
            }
            _s.dilatePasses = EditorGUILayout.IntSlider("Dilate Passes", _s.dilatePasses, 0, 32);
        }

        EditorGUILayout.Space();
        EditorGUILayout.HelpBox(
            "Baked lights: direct + indirect. Mixed lights: indirect only. Realtime lights are ignored.\n" +
            "Needs D3D12, Linear color space, Contribute GI, readable meshes with lightmap UVs.",
            MessageType.None);

        if (!string.IsNullOrEmpty(_error))
            EditorGUILayout.HelpBox(_error, MessageType.Error);

        if (_baker != null)
        {
            var rect = EditorGUILayout.GetControlRect(false, 20f);
            EditorGUI.ProgressBar(rect, _baker.Progress, _baker.Status);
        }

        if (running)
        {
            if (GUILayout.Button("Cancel", GUILayout.Height(28)))
                _baker.Cancel();
        }
        else if (GUILayout.Button("Bake", GUILayout.Height(28)))
        {
            _baker = new ZSLightBaker(_s);
            if (!_baker.Begin(out _error))
                _baker = null;
        }

        using (new EditorGUI.DisabledScope(running))
        {
            if (GUILayout.Button("Clear Baked Lightmaps"))
            {
                var applier = FindFirstObjectByType<ZSLightmapApplier>();
                if (applier != null)
                {
                    applier.Clear();
                    EditorUtility.SetDirty(applier);
                }
            }
        }

        EditorGUILayout.EndScrollView();
    }
}
#endif
