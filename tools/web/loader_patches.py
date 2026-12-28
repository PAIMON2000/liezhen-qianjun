"""Godot 4.6.2 Web loader compatibility patches. Review every engine upgrade."""
from base64 import b64encode


def embed_audio_worklets(loader, web):
    for suffix in (".audio.worklet.js", ".audio.position.worklet.js"):
        location = "return `${loadPath}" + suffix + "`;"
        if loader.count(location) != 1:
            raise ValueError(f"Check Godot Web audio loader for {suffix}")
        source = b64encode((web / ("index" + suffix)).read_bytes()).decode("ascii")
        loader = loader.replace(location, f'return "data:text/javascript;base64,{source}";')
    return loader


def patch_loader(loader):
    # One engine per page: a cloned response keeps a second, unread WASM stream.
    original = "new Response(response.clone().body,"
    updated = "new Response(response.body,"
    if loader.count(original) != 1:
        raise ValueError("Review Godot Web WASM stream handling")
    loader = loader.replace(original, updated)
    # A failed response stream must reject the consumer instead of leaving it waiting forever.
    source = "controller.close();\n\t\t\t\t});"
    if loader.count(source) != 1:
        raise ValueError("Review Godot Web response stream handling")
    loader = loader.replace(source, "controller.close();\n\t\t\t\t}).catch(error => controller.error(error));")
    # Forward nested initialization failures instead of leaving startup pending.
    start = loader.index("function doInit(promise)")
    end = loader.index("preloader.setProgressFunc(", start)
    init = loader[start:end]
    import re
    closing = re.compile(r"^([ \t]+)\}\);$", re.M)
    if init.count(".then(") != 3 or len(closing.findall(init)) != 4:
        raise ValueError("Review Godot Web initialization promises")
    patched = loader[:start] + closing.sub(r"\1}).catch(reject);", init, count=3) + loader[end:]
    patched = share_sample_audio_buffer(patched)
    return patch_webgl_loss(patched)


def patch_webgl_loss(loader):
    alert_call = 'alert("WebGL context lost, please reload the page");'
    if loader.count(alert_call) != 1:
        raise ValueError("Check Godot Web WebGL context-loss handler before shipping")
    return loader.replace(alert_call, "(window.LzqjDiag&&window.LzqjDiag.glLost());")


def share_sample_audio_buffer(loader):
    # AudioBuffer is immutable after Sample registration. Sharing avoids native PCM churn.
    original = "getAudioBuffer(){return this._duplicateAudioBuffer()}"
    shared = "getAudioBuffer(){return this._audioBuffer}"
    if loader.count(original) != 1:
        raise ValueError("Check Godot Web sample AudioBuffer sharing before shipping")
    return loader.replace(original, shared)
