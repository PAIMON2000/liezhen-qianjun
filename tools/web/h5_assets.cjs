// Serve the exact resources named by the selected HTML, including archived builds.
function h5Assets(html) {
    const config = JSON.parse(html.match(/const GODOT_CONFIG = (.+);/)[1]);
    const wasm = config.executable + ".wasm";
    const pack = config.mainPack || config.executable + ".pck";
    if (!/^index(?:-[0-9a-f]{16})?\.wasm$/.test(wasm) ||
        !/^index(?:-[0-9a-f]{16})?\.pck$/.test(pack)) {
        throw Error("Unexpected H5 asset names");
    }
    return {
        ["/" + wasm]: "application/wasm",
        ["/" + pack]: "application/octet-stream"
    };
}

module.exports = h5Assets;
