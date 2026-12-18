#if UNITY_EDITOR
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;

[Serializable]
public class ZSLightBakeSettings
{
    public enum SkyMode { FromScene, Color, Cubemap }

    public float texelsPerUnit = 20f;
    public int atlasSize = 2048;
    public int padding = 4;
    public int samples = 256;
    public int samplesPerDispatch = 1;
    public int maxBounces = 4;
    public float bias = 0.002f;
    public float fireflyClamp = 50f;
    public float hitMip = 1f;

    public SkyMode sky = SkyMode.FromScene;
    public Color skyColor = new Color(0.4f, 0.55f, 0.8f, 1f);
    public float skyIntensity = 1f;
    public Cubemap skyCubemap;

    public bool denoise = true;
    public int denoiseRadius = 2;
    public float denoisePosSigma = 0.1f;
    public float denoiseNormalPower = 16f;
    public int dilatePasses = 8;
}

// Hardware ray traced (DXR) lightmapper producing standard Unity lightmaps.
//   Baked lights : direct + indirect in the lightmap.
//   Mixed lights : indirect only (direct stays realtime, "Baked Indirect" style).
//   Realtime lights are ignored.
// Driven step by step (Step() once per editor tick) so the editor stays responsive.
public sealed class ZSLightBaker
{
    const string RayGenName = "ZSBakeRayGen";
    const string HitPassName = "ZSLightBake";

    enum Phase { GBuffer, Trace, Finish }

    [StructLayout(LayoutKind.Sequential)]
    struct LightData { public Vector4 a, b, c, d; }

    sealed class Entry
    {
        public MeshRenderer renderer;
        public Mesh mesh;
        public int[] subMeshes;
        public Matrix4x4 localToWorld;
        public int size;
        public int atlas;
        public Vector4 scaleOffset;
    }

    readonly ZSLightBakeSettings _s;
    readonly List<Entry> _entries = new List<Entry>();
    readonly List<LightData> _lights = new List<LightData>();
    readonly Dictionary<Material, Material> _proxies = new Dictionary<Material, Material>();
    readonly List<string> _atlasPaths = new List<string>();

    RayTracingShader _rt;
    ComputeShader _filter;
    Material _gbufferMat;
    Shader _hitShader;
    RayTracingAccelerationStructure _rtas;
    GraphicsBuffer _lightBuffer;
    Texture _skyCube;
    bool _ownsSkyCube;
    Cubemap _dummyCube;
    Vector3 _skyColorLinear;
    float _skyIntensity;
    bool _useSkyCube;
    int _directCount;
    string _outputFolder;

    RenderTexture _pos, _nrm, _accum;

    Phase _phase;
    int _atlas, _atlasCount;
    int _dispatchesDone, _dispatchesTotal;

    public bool Running { get; private set; }
    public float Progress { get; private set; }
    public string Status { get; private set; } = "";

    public ZSLightBaker(ZSLightBakeSettings settings) { _s = settings; }

    // ---------------------------------------------------------------------------------------------
    //  Start / stop
    // ---------------------------------------------------------------------------------------------

    public bool Begin(out string error)
    {
        error = null;

        if (!SystemInfo.supportsRayTracing)
            return Fail(out error, "This GPU / graphics API does not support ray tracing. Run the Editor on Direct3D 12 with an RTX / RDNA2+ GPU.");
        if (SystemInfo.graphicsDeviceType != GraphicsDeviceType.Direct3D12)
            return Fail(out error, "The Editor must run on Direct3D 12 (Project Settings > Player > Other Settings > Auto Graphics API off, D3D12 first).");
        if (PlayerSettings.colorSpace != ColorSpace.Linear)
            return Fail(out error, "Linear color space is required.");

        var scene = SceneManager.GetActiveScene();
        if (string.IsNullOrEmpty(scene.path))
            return Fail(out error, "Save the scene first: lightmaps are written next to it.");
        _outputFolder = Path.Combine(Path.GetDirectoryName(scene.path) ?? "Assets", scene.name + "_ZSLightmaps").Replace('\\', '/');

        _rt = FindAsset<RayTracingShader>("ZigdarkS.LightBake");
        _filter = FindAsset<ComputeShader>("ZigdarkS.LightBakeFilter");
        _hitShader = Shader.Find("Hidden/ZigdarkS/LightBakeHit");
        var gbufferShader = Shader.Find("Hidden/ZigdarkS/LightBakeGBuffer");
        if (_rt == null || _filter == null || _hitShader == null || gbufferShader == null)
            return Fail(out error, "Baker shaders were not found (ZigdarkS.LightBake.raytrace, ZigdarkS.LightBakeFilter.compute, ZigdarkS.LightBakeHit.shader, ZigdarkS.LightBakeGBuffer.shader). Check the Console for compile errors.");

        _gbufferMat = new Material(gbufferShader) { hideFlags = HideFlags.HideAndDontSave };

        GatherEntries();
        if (_entries.Count == 0)
            return Fail(out error, "No renderers to bake: need Contribute GI + Receive GI: Lightmaps, a readable mesh with lightmap UVs (uv2) and an opaque material.");

        Pack();
        GatherLights();
        PrepareSky();
        BuildAccelerationStructure();

        _lightBuffer = new GraphicsBuffer(GraphicsBuffer.Target.Structured, Mathf.Max(1, _lights.Count), Marshal.SizeOf<LightData>());
        _lightBuffer.SetData(_lights.Count > 0 ? _lights.ToArray() : new LightData[1]);

        _dispatchesTotal = Mathf.Max(1, Mathf.CeilToInt(_s.samples / (float)Mathf.Max(1, _s.samplesPerDispatch)));
        _atlas = 0;
        _phase = Phase.GBuffer;
        _atlasPaths.Clear();
        Directory.CreateDirectory(_outputFolder);
        Running = true;
        Status = "Starting";
        return true;
    }

    public void Cancel() { Stop("Cancelled"); }

    void Stop(string status)
    {
        Running = false;
        Status = status;
        ReleaseAtlasRTs();
        _lightBuffer?.Release(); _lightBuffer = null;
        if (_rtas != null) { _rtas.Dispose(); _rtas = null; }
        foreach (var p in _proxies.Values) if (p) UnityEngine.Object.DestroyImmediate(p);
        _proxies.Clear();
        if (_gbufferMat) UnityEngine.Object.DestroyImmediate(_gbufferMat);
        if (_dummyCube) UnityEngine.Object.DestroyImmediate(_dummyCube);
        if (_ownsSkyCube && _skyCube) UnityEngine.Object.DestroyImmediate(_skyCube);
        _skyCube = null; _dummyCube = null; _ownsSkyCube = false;
    }

    bool Fail(out string error, string message)
    {
        error = message;
        Stop("Failed");
        return false;
    }

    static T FindAsset<T>(string name) where T : UnityEngine.Object
    {
        foreach (var guid in AssetDatabase.FindAssets(name + " t:" + typeof(T).Name))
        {
            var path = AssetDatabase.GUIDToAssetPath(guid);
            if (Path.GetFileNameWithoutExtension(path) == name)
                return AssetDatabase.LoadAssetAtPath<T>(path);
        }
        return null;
    }

    // ---------------------------------------------------------------------------------------------
    //  Scene gathering
    // ---------------------------------------------------------------------------------------------

    static bool IsTransparent(Material m)
    {
        return m.HasProperty("_Surface") && m.GetFloat("_Surface") > 0.5f;
    }

    void GatherEntries()
    {
        var areas = new Dictionary<Mesh, Vector2>();   // x object area, y uv area

        foreach (var r in UnityEngine.Object.FindObjectsByType<MeshRenderer>(FindObjectsInactive.Exclude, FindObjectsSortMode.None))
        {
            if (!r.enabled || r.receiveGI != ReceiveGI.Lightmaps)
                continue;
            if ((GameObjectUtility.GetStaticEditorFlags(r.gameObject) & StaticEditorFlags.ContributeGI) == 0)
                continue;

            var mf = r.GetComponent<MeshFilter>();
            var mesh = mf != null ? mf.sharedMesh : null;
            if (mesh == null)
                continue;
            if (!mesh.isReadable)
            {
                Debug.LogWarning($"[ZS LightBaker] '{r.name}': mesh '{mesh.name}' is not readable (enable Read/Write), skipped.", r);
                continue;
            }
            if (mesh.uv2 == null || mesh.uv2.Length == 0)
            {
                Debug.LogWarning($"[ZS LightBaker] '{r.name}': mesh '{mesh.name}' has no lightmap UVs (enable Generate Lightmap UVs), skipped.", r);
                continue;
            }

            var mats = r.sharedMaterials;
            var subs = new List<int>();
            for (int i = 0; i < mesh.subMeshCount && i < mats.Length; i++)
                if (mats[i] != null && !IsTransparent(mats[i]))
                    subs.Add(i);
            if (subs.Count == 0)
                continue;

            if (!areas.TryGetValue(mesh, out var a))
            {
                a = MeshAreas(mesh);
                areas[mesh] = a;
            }

            var m = r.localToWorldMatrix;
            float scale2 = Mathf.Pow(Mathf.Abs(m.determinant), 2f / 3f);
            float worldArea = a.x * scale2;
            float px = _s.texelsPerUnit * Mathf.Sqrt(worldArea / Mathf.Max(a.y, 1e-6f));
            int size = Mathf.Clamp(Mathf.CeilToInt(px), 8, _s.atlasSize - 2 * _s.padding);

            _entries.Add(new Entry
            {
                renderer = r, mesh = mesh, subMeshes = subs.ToArray(),
                localToWorld = m, size = size
            });
        }
    }

    static Vector2 MeshAreas(Mesh mesh)
    {
        var v = mesh.vertices;
        var uv = mesh.uv2;
        var t = mesh.triangles;
        float objArea = 0f, uvArea = 0f;
        for (int i = 0; i + 2 < t.Length; i += 3)
        {
            int a = t[i], b = t[i + 1], c = t[i + 2];
            objArea += 0.5f * Vector3.Cross(v[b] - v[a], v[c] - v[a]).magnitude;
            Vector2 e1 = uv[b] - uv[a], e2 = uv[c] - uv[a];
            uvArea += 0.5f * Mathf.Abs(e1.x * e2.y - e1.y * e2.x);
        }
        return new Vector2(objArea, uvArea);
    }

    // Shelf packing, largest first. Every renderer gets its own rectangle (no instancing of lightmap space).
    void Pack()
    {
        _entries.Sort((x, y) => y.size.CompareTo(x.size));
        int n = _s.atlasSize, pad = _s.padding;
        int atlas = 0, px = 0, py = 0, shelf = 0;

        foreach (var e in _entries)
        {
            int slot = e.size + 2 * pad;
            if (px + slot > n) { px = 0; py += shelf; shelf = 0; }
            if (py + slot > n) { atlas++; px = 0; py = 0; shelf = 0; }

            e.atlas = atlas;
            e.scaleOffset = new Vector4((float)e.size / n, (float)e.size / n, (float)(px + pad) / n, (float)(py + pad) / n);
            px += slot;
            shelf = Mathf.Max(shelf, slot);
        }
        _atlasCount = atlas + 1;
    }

    void GatherLights()
    {
        var baked = new List<LightData>();
        var mixed = new List<LightData>();

        foreach (var l in UnityEngine.Object.FindObjectsByType<Light>(FindObjectsInactive.Exclude, FindObjectsSortMode.None))
        {
            if (!l.enabled)
                continue;
            var bake = l.lightmapBakeType;
            if (bake == LightmapBakeType.Realtime)
                continue;

            int type;
            switch (l.type)
            {
                case LightType.Directional: type = 0; break;
                case LightType.Point: type = 1; break;
                case LightType.Spot: type = 2; break;
                default:
                    Debug.LogWarning($"[ZS LightBaker] Light '{l.name}' ({l.type}) is not supported yet, skipped.", l);
                    continue;
            }

            Color c = l.color;
            if (GraphicsSettings.lightsUseColorTemperature && l.useColorTemperature)
                c *= Mathf.CorrelatedColorTemperatureToRGB(l.colorTemperature);
            Color lin = GraphicsSettings.lightsUseLinearIntensity ? c.linear * l.intensity : (c * l.intensity).linear;

            Vector3 pos = l.transform.position;
            Vector3 toLight = -l.transform.forward;
            float soft = type == 0 ? l.shadowAngle * Mathf.Deg2Rad * 0.5f : l.shadowRadius;

            float spotScale = 0f, spotOffset = 0f;
            if (type == 2)
            {
                float cosOuter = Mathf.Cos(l.spotAngle * 0.5f * Mathf.Deg2Rad);
                float cosInner = Mathf.Cos(l.innerSpotAngle * 0.5f * Mathf.Deg2Rad);
                spotScale = 1f / Mathf.Max(cosInner - cosOuter, 1e-3f);
                spotOffset = -cosOuter * spotScale;
            }

            var d = new LightData
            {
                a = new Vector4(pos.x, pos.y, pos.z, l.range),
                b = new Vector4(toLight.x, toLight.y, toLight.z, 0f),
                c = new Vector4(lin.r, lin.g, lin.b, soft),
                d = new Vector4(spotScale, spotOffset, type, l.shadows == LightShadows.None ? 1f : 0f)
            };
            (bake == LightmapBakeType.Baked ? baked : mixed).Add(d);
        }

        _directCount = baked.Count;
        _lights.Clear();
        _lights.AddRange(baked);
        _lights.AddRange(mixed);
    }

    void PrepareSky()
    {
        _skyIntensity = _s.skyIntensity;
        _useSkyCube = false;
        _skyColorLinear = new Vector3(0, 0, 0);

        switch (_s.sky)
        {
            case ZSLightBakeSettings.SkyMode.Color:
                { var c = _s.skyColor.linear; _skyColorLinear = new Vector3(c.r, c.g, c.b); break; }
            case ZSLightBakeSettings.SkyMode.Cubemap:
                if (_s.skyCubemap != null) { _skyCube = _s.skyCubemap; _useSkyCube = true; }
                break;
            default:
                SkyFromScene();
                break;
        }

        // A cube must always be bound, even when unused
        if (_skyCube == null)
        {
            _dummyCube = new Cubemap(1, TextureFormat.RGBAHalf, false) { hideFlags = HideFlags.HideAndDontSave };
            for (int f = 0; f < 6; f++) _dummyCube.SetPixel((CubemapFace)f, 0, 0, Color.black);
            _dummyCube.Apply(false);
            _skyCube = _dummyCube;
        }
    }

    void SkyFromScene()
    {
        switch (RenderSettings.ambientMode)
        {
            case AmbientMode.Skybox:
                if (RenderSettings.skybox != null && CaptureSkybox())
                {
                    _skyIntensity *= RenderSettings.ambientIntensity;
                    return;
                }
                break;
            case AmbientMode.Trilight:
                { var c = RenderSettings.ambientSkyColor.linear; _skyColorLinear = new Vector3(c.r, c.g, c.b); return; }
        }
        var f = RenderSettings.ambientLight.linear;
        _skyColorLinear = new Vector3(f.r, f.g, f.b);
    }

    bool CaptureSkybox()
    {
        GameObject go = null;
        RenderTexture rt = null;
        try
        {
            rt = new RenderTexture(256, 256, 16, RenderTextureFormat.ARGBHalf)
            {
                dimension = TextureDimension.Cube, hideFlags = HideFlags.HideAndDontSave
            };
            rt.Create();
            go = new GameObject("ZS_SkyCapture") { hideFlags = HideFlags.HideAndDontSave };
            var cam = go.AddComponent<Camera>();
            cam.clearFlags = CameraClearFlags.Skybox;
            cam.cullingMask = 0;
            cam.allowHDR = true;
            if (!cam.RenderToCubemap(rt))
                throw new InvalidOperationException("RenderToCubemap failed");
            _skyCube = rt;
            _ownsSkyCube = true;
            _useSkyCube = true;
            return true;
        }
        catch (Exception e)
        {
            Debug.LogWarning("[ZS LightBaker] Skybox capture failed, using the ambient color instead: " + e.Message);
            if (rt) UnityEngine.Object.DestroyImmediate(rt);
            return false;
        }
        finally
        {
            if (go) UnityEngine.Object.DestroyImmediate(go);
        }
    }

    // ---------------------------------------------------------------------------------------------
    //  Acceleration structure and proxy materials
    // ---------------------------------------------------------------------------------------------

    void BuildAccelerationStructure()
    {
        _rtas = new RayTracingAccelerationStructure();

        foreach (var e in _entries)
        {
            var mats = e.renderer.sharedMaterials;
            foreach (int sub in e.subMeshes)
            {
                var src = mats[sub];
                if (!_proxies.TryGetValue(src, out var proxy))
                {
                    proxy = MakeProxy(src);
                    _proxies[src] = proxy;
                }

                bool cutout = proxy.GetFloat("_ZSAlphaClip") > 0.5f;
                var cfg = new RayTracingMeshInstanceConfig(e.mesh, (uint)sub, proxy)
                {
                    subMeshFlags = cutout
                        ? RayTracingSubMeshFlags.Enabled
                        : RayTracingSubMeshFlags.Enabled | RayTracingSubMeshFlags.ClosestHitOnly,
                    enableTriangleCulling = false,
                    mask = 0xFF
                };
                _rtas.AddInstance(cfg, e.localToWorld, null, 0xFFFFFFFF);
            }
        }
        _rtas.Build();
    }

    Material MakeProxy(Material src)
    {
        var m = new Material(_hitShader) { hideFlags = HideFlags.HideAndDontSave };

        string baseTex = src.HasProperty("_BaseMap") ? "_BaseMap" : (src.HasProperty("_MainTex") ? "_MainTex" : null);
        if (baseTex != null)
        {
            var t = src.GetTexture(baseTex);
            if (t != null) m.SetTexture("_BaseMap", t);
            m.SetTextureScale("_BaseMap", src.GetTextureScale(baseTex));
            m.SetTextureOffset("_BaseMap", src.GetTextureOffset(baseTex));
        }

        if (src.HasProperty("_BaseColor")) m.SetColor("_BaseColor", src.GetColor("_BaseColor"));
        else if (src.HasProperty("_Color")) m.SetColor("_BaseColor", src.GetColor("_Color"));

        bool emissive = src.IsKeywordEnabled("_EMISSION")
            && src.HasProperty("_EmissionColor")
            && (src.globalIlluminationFlags & MaterialGlobalIlluminationFlags.BakedEmissive) != 0;
        if (emissive)
        {
            m.SetColor("_EmissionColor", src.GetColor("_EmissionColor"));
            if (src.HasProperty("_EmissionMap"))
            {
                var t = src.GetTexture("_EmissionMap");
                if (t != null) m.SetTexture("_EmissionMap", t);
            }
        }

        bool clip = src.IsKeywordEnabled("_ALPHATEST_ON") || (src.HasProperty("_AlphaClip") && src.GetFloat("_AlphaClip") > 0.5f);
        m.SetFloat("_ZSAlphaClip", clip ? 1f : 0f);
        m.SetFloat("_Cutoff", src.HasProperty("_Cutoff") ? src.GetFloat("_Cutoff") : 0.5f);
        m.SetFloat("_ZSMapMode", src.HasProperty("_ZSMapMode") ? src.GetFloat("_ZSMapMode") : 0f);
        m.SetFloat("_ZSHitMip", _s.hitMip);
        return m;
    }

    // ---------------------------------------------------------------------------------------------
    //  Stepping
    // ---------------------------------------------------------------------------------------------

    public void Step()
    {
        if (!Running)
            return;

        try
        {
            switch (_phase)
            {
                case Phase.GBuffer:
                    BeginAtlas();
                    _phase = Phase.Trace;
                    break;

                case Phase.Trace:
                    TraceOnce();
                    if (_dispatchesDone >= _dispatchesTotal)
                        _phase = Phase.Finish;
                    break;

                case Phase.Finish:
                    FinishAtlas();
                    _atlas++;
                    if (_atlas >= _atlasCount)
                    {
                        ApplyResults();
                        Stop("Done");
                        Progress = 1f;
                        return;
                    }
                    _phase = Phase.GBuffer;
                    break;
            }

            float within = _phase == Phase.Trace || _phase == Phase.Finish
                ? _dispatchesDone / (float)_dispatchesTotal : 0f;
            Progress = (_atlas + within) / _atlasCount;
            Status = $"Atlas {Mathf.Min(_atlas + 1, _atlasCount)}/{_atlasCount}: {_dispatchesDone * _s.samplesPerDispatch}/{_s.samples} samples";
        }
        catch (Exception e)
        {
            Debug.LogException(e);
            Stop("Failed: " + e.Message);
        }
    }

    RenderTexture NewRT(RenderTextureFormat format, int depth, bool randomWrite)
    {
        var rt = new RenderTexture(_s.atlasSize, _s.atlasSize, depth, format, RenderTextureReadWrite.Linear)
        {
            enableRandomWrite = randomWrite,
            filterMode = FilterMode.Point,
            wrapMode = TextureWrapMode.Clamp,
            hideFlags = HideFlags.HideAndDontSave
        };
        rt.Create();
        return rt;
    }

    void ReleaseAtlasRTs()
    {
        foreach (var rt in new[] { _pos, _nrm, _accum })
            if (rt) { rt.Release(); UnityEngine.Object.DestroyImmediate(rt); }
        _pos = _nrm = _accum = null;
    }

    void BeginAtlas()
    {
        ReleaseAtlasRTs();
        _pos = NewRT(RenderTextureFormat.ARGBFloat, 16, false);
        _nrm = NewRT(RenderTextureFormat.ARGBFloat, 0, false);
        _accum = NewRT(RenderTextureFormat.ARGBFloat, 0, true);

        var cmd = new CommandBuffer { name = "ZS Bake GBuffer" };
        cmd.SetRenderTarget(new RenderTargetIdentifier[] { _pos, _nrm }, _pos.depthBuffer);
        cmd.ClearRenderTarget(true, true, Color.clear);
        foreach (var e in _entries)
        {
            if (e.atlas != _atlas)
                continue;
            foreach (int sub in e.subMeshes)
            {
                var mpb = new MaterialPropertyBlock();
                mpb.SetVector("_ZSBakeST", e.scaleOffset);
                cmd.DrawMesh(e.mesh, e.localToWorld, _gbufferMat, sub, 0, mpb);
            }
        }
        cmd.SetRenderTarget(_accum);
        cmd.ClearRenderTarget(false, true, Color.clear);
        Graphics.ExecuteCommandBuffer(cmd);
        cmd.Release();

        _dispatchesDone = 0;
    }

    void TraceOnce()
    {
        int n = _s.atlasSize;
        var cmd = new CommandBuffer { name = "ZS Bake Trace" };

        cmd.SetRayTracingShaderPass(_rt, HitPassName);
        cmd.SetRayTracingAccelerationStructure(_rt, "_ZSAccel", _rtas);
        cmd.SetRayTracingTextureParam(_rt, "_ZSAccum", _accum);
        cmd.SetRayTracingTextureParam(_rt, "_ZSPos", _pos);
        cmd.SetRayTracingTextureParam(_rt, "_ZSNormal", _nrm);
        cmd.SetRayTracingTextureParam(_rt, "_ZSSkyCube", _skyCube);
        cmd.SetRayTracingBufferParam(_rt, "_ZSLights", _lightBuffer);

        uint seed = (uint)(_dispatchesDone * 747796405 + _atlas * 1013904223 + 12345);
        cmd.SetRayTracingIntParam(_rt, "_ZSSeed", unchecked((int)seed));
        cmd.SetRayTracingIntParam(_rt, "_ZSSamples", Mathf.Max(1, _s.samplesPerDispatch));
        cmd.SetRayTracingIntParam(_rt, "_ZSMaxBounces", Mathf.Max(1, _s.maxBounces));
        cmd.SetRayTracingIntParam(_rt, "_ZSDirectCount", _directCount);
        cmd.SetRayTracingIntParam(_rt, "_ZSLightCount", _lights.Count);
        cmd.SetRayTracingFloatParam(_rt, "_ZSBias", _s.bias);
        cmd.SetRayTracingFloatParam(_rt, "_ZSClamp", _s.fireflyClamp);
        cmd.SetRayTracingFloatParam(_rt, "_ZSUseSkyCube", _useSkyCube ? 1f : 0f);
        cmd.SetRayTracingFloatParam(_rt, "_ZSSkyIntensity", _skyIntensity);
        cmd.SetRayTracingVectorParam(_rt, "_ZSSkyColor", new Vector4(_skyColorLinear.x, _skyColorLinear.y, _skyColorLinear.z, 1f));

        cmd.DispatchRays(_rt, RayGenName, (uint)n, (uint)n, 1);
        Graphics.ExecuteCommandBuffer(cmd);
        cmd.Release();

        _dispatchesDone++;
    }

    void FinishAtlas()
    {
        int n = _s.atlasSize;
        int groups = (n + 7) / 8;
        int kResolve = _filter.FindKernel("Resolve");
        int kDenoise = _filter.FindKernel("Denoise");
        int kDilate = _filter.FindKernel("Dilate");

        var a = NewRT(RenderTextureFormat.ARGBFloat, 0, true);
        var b = NewRT(RenderTextureFormat.ARGBFloat, 0, true);

        var cmd = new CommandBuffer { name = "ZS Bake Finish" };
        cmd.SetComputeIntParam(_filter, "_Size", n);

        cmd.SetComputeFloatParam(_filter, "_InvSamples", 1f / Mathf.Max(1, _dispatchesDone * _s.samplesPerDispatch));
        cmd.SetComputeTextureParam(_filter, kResolve, "_Accum", _accum);
        cmd.SetComputeTextureParam(_filter, kResolve, "_Pos", _pos);
        cmd.SetComputeTextureParam(_filter, kResolve, "_Dst", a);
        cmd.DispatchCompute(_filter, kResolve, groups, groups, 1);

        var cur = a;
        var other = b;

        if (_s.denoise)
        {
            cmd.SetComputeIntParam(_filter, "_Radius", Mathf.Max(1, _s.denoiseRadius));
            cmd.SetComputeFloatParam(_filter, "_PosSigma", _s.denoisePosSigma);
            cmd.SetComputeFloatParam(_filter, "_NrmPower", _s.denoiseNormalPower);
            cmd.SetComputeTextureParam(_filter, kDenoise, "_Pos", _pos);
            cmd.SetComputeTextureParam(_filter, kDenoise, "_Nrm", _nrm);
            cmd.SetComputeTextureParam(_filter, kDenoise, "_Src", cur);
            cmd.SetComputeTextureParam(_filter, kDenoise, "_Dst", other);
            cmd.DispatchCompute(_filter, kDenoise, groups, groups, 1);
            (cur, other) = (other, cur);
        }

        for (int i = 0; i < _s.dilatePasses; i++)
        {
            cmd.SetComputeTextureParam(_filter, kDilate, "_Src", cur);
            cmd.SetComputeTextureParam(_filter, kDilate, "_Dst", other);
            cmd.DispatchCompute(_filter, kDilate, groups, groups, 1);
            (cur, other) = (other, cur);
        }

        Graphics.ExecuteCommandBuffer(cmd);
        cmd.Release();

        // Readback (ReadPixels keeps the texture convention: row 0 = v 0)
        var prev = RenderTexture.active;
        RenderTexture.active = cur;
        var tex = new Texture2D(n, n, TextureFormat.RGBAFloat, false, true);
        tex.ReadPixels(new Rect(0, 0, n, n), 0, 0);
        RenderTexture.active = prev;

        string path = $"{_outputFolder}/ZSLightmap-{_atlas}.exr";
        File.WriteAllBytes(path, tex.EncodeToEXR(Texture2D.EXRFlags.CompressZIP));
        UnityEngine.Object.DestroyImmediate(tex);
        _atlasPaths.Add(path);

        a.Release(); b.Release();
        UnityEngine.Object.DestroyImmediate(a);
        UnityEngine.Object.DestroyImmediate(b);
        ReleaseAtlasRTs();
    }

    // ---------------------------------------------------------------------------------------------
    //  Result
    // ---------------------------------------------------------------------------------------------

    void ApplyResults()
    {
        var textures = new Texture2D[_atlasPaths.Count];
        for (int i = 0; i < textures.Length; i++)
        {
            string path = _atlasPaths[i];
            AssetDatabase.ImportAsset(path, ImportAssetOptions.ForceSynchronousImport);
            var importer = AssetImporter.GetAtPath(path) as TextureImporter;
            if (importer != null)
            {
                importer.textureType = TextureImporterType.Lightmap;   // encoding follows the Player lightmap encoding
                importer.wrapMode = TextureWrapMode.Clamp;
                importer.filterMode = FilterMode.Bilinear;
                importer.isReadable = false;
                importer.SaveAndReimport();
            }
            textures[i] = AssetDatabase.LoadAssetAtPath<Texture2D>(path);
        }

        var applier = UnityEngine.Object.FindFirstObjectByType<ZSLightmapApplier>();
        if (applier == null)
        {
            var go = new GameObject("ZS Lightmaps");
            Undo.RegisterCreatedObjectUndo(go, "ZS Lightmaps");
            applier = go.AddComponent<ZSLightmapApplier>();
        }

        // renderers that held an older bake lose it
        if (applier.renderers != null)
            foreach (var old in applier.renderers)
                if (old.renderer != null)
                    old.renderer.lightmapIndex = -1;

        applier.lightmaps = textures;
        applier.renderers = new ZSLightmapApplier.RendererEntry[_entries.Count];
        for (int i = 0; i < _entries.Count; i++)
        {
            applier.renderers[i] = new ZSLightmapApplier.RendererEntry
            {
                renderer = _entries[i].renderer,
                lightmapIndex = _entries[i].atlas,
                scaleOffset = _entries[i].scaleOffset
            };
        }

        applier.Apply();
        EditorUtility.SetDirty(applier);
        EditorSceneManager.MarkSceneDirty(applier.gameObject.scene);
    }
}
#endif
