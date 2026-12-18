using System;
using UnityEngine;

// Holds the result of ZigdarkS.LightBaker and (re)applies it whenever the scene loads / the component is enabled.
// Standard Unity lightmaps: LightmapSettings.lightmaps + Renderer.lightmapIndex / lightmapScaleOffset.
[ExecuteAlways, DisallowMultipleComponent]
public sealed class ZSLightmapApplier : MonoBehaviour
{
    [Serializable]
    public struct RendererEntry
    {
        public Renderer renderer;
        public int lightmapIndex;
        public Vector4 scaleOffset;
    }

    public Texture2D[] lightmaps = Array.Empty<Texture2D>();
    public RendererEntry[] renderers = Array.Empty<RendererEntry>();

    void OnEnable()
    {
        Apply();
    }

    [ContextMenu("Apply")]
    public void Apply()
    {
        if (lightmaps == null || lightmaps.Length == 0)
            return;

        var data = new LightmapData[lightmaps.Length];
        for (int i = 0; i < data.Length; i++)
            data[i] = new LightmapData { lightmapColor = lightmaps[i] };

        LightmapSettings.lightmapsMode = LightmapsMode.NonDirectional;
        LightmapSettings.lightmaps = data;

        foreach (var e in renderers)
        {
            if (e.renderer == null)
                continue;
            e.renderer.lightmapIndex = e.lightmapIndex;
            e.renderer.lightmapScaleOffset = e.scaleOffset;
        }
    }

    [ContextMenu("Clear")]
    public void Clear()
    {
        foreach (var e in renderers)
        {
            if (e.renderer == null)
                continue;
            e.renderer.lightmapIndex = -1;
        }
        LightmapSettings.lightmaps = Array.Empty<LightmapData>();
        lightmaps = Array.Empty<Texture2D>();
        renderers = Array.Empty<RendererEntry>();
    }
}
