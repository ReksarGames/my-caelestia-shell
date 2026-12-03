pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.services

// Draws the clocks and other text layers that assets/workshop_scene.py strips from Workshop scenes:
// the native renderer leaks memory every time such a text changes. Each layer runs the scene's own
// script, so the formats stay the wallpaper author's.
Item {
    id: root

    // caelestia-text.json of the running scene; empty while no live scene is shown.
    property string source
    property var scene: null
    property int tick

    // The renderer fills the screen with the scene ("cover"), so the text must follow the same crop.
    readonly property real coverScale: scene ? Math.max(width / scene.width, height / scene.height) : 1
    readonly property real offsetX: scene ? (width - scene.width * coverScale) / 2 : 0
    readonly property real offsetY: scene ? (height - scene.height * coverScale) / 2 : 0

    FileView {
        path: root.source
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.scene = JSON.parse(text());
            } catch (e) {
                console.warn(`Workshop text: ${e}`);
                root.scene = null;
            }
        }
        onLoadFailed: root.scene = null
    }
    onSourceChanged: if (!source) scene = null

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.scene !== null && root.visible
        onTriggered: root.tick++
    }

    Repeater {
        model: root.scene?.layers ?? []

        Item {
            id: layer

            required property var modelData
            property var script: null
            property string value: modelData.text
            readonly property string track: `${Players.active?.trackArtist ?? ""}\n${Players.active?.trackTitle ?? ""}`

            function refresh(): void {
                if (!script?.update)
                    return;
                try {
                    const next = script.update(value);
                    if (next !== undefined && next !== null)
                        value = String(next);
                } catch (e) {
                    console.warn(`Workshop text script: ${e}`);
                    script = null;
                }
            }

            function sendTrack(): void {
                if (!script?.media)
                    return;
                const player = Players.active;
                try {
                    script.media({ artist: player?.trackArtist ?? "", title: player?.trackTitle ?? "", albumTitle: player?.trackAlbum ?? "" });
                } catch (e) {
                    console.warn(`Workshop text script: ${e}`);
                }
                refresh();
            }

            Component.onCompleted: {
                if (!modelData.script)
                    return;
                const overrides = modelData.properties;
                try {
                    // createScriptProperties(): every add*() registers a default, overridden by the layer's settings.
                    script = eval(modelData.script)(() => {
                        const values = {};
                        const builder = {
                            finish: () => values
                        };
                        for (const kind of ["Checkbox", "Text", "TextInput", "Combo", "Slider", "Color", "File", "Directory", "Delimiter"])
                            builder[`add${kind}`] = o => {
                                if (o?.name)
                                    values[o.name] = o.name in overrides ? overrides[o.name] : o.value;
                                return builder;
                            };
                        return builder;
                    });
                } catch (e) {
                    console.warn(`Workshop text script: ${e}`);
                }
                sendTrack();
                refresh();
            }
            onTrackChanged: sendTrack()

            Connections {
                target: root

                function onTickChanged(): void {
                    layer.refresh();
                }
            }

            x: root.offsetX + modelData.x * root.coverScale
            y: root.offsetY + (root.scene.height - modelData.y) * root.coverScale
            transform: [
                Scale {
                    xScale: layer.modelData.sx * root.coverScale
                    yScale: layer.modelData.sy * root.coverScale
                },
                Rotation {
                    angle: layer.modelData.rotation
                }
            ]

            FontLoader {
                id: fontLoader

                source: layer.modelData.fontFile ? `file://${layer.modelData.fontFile}` : ""
            }

            Text {
                // Wallpaper Engine pins aligned text by its matching edge to the layer origin
                // (checked against the authors' screenshots).
                x: layer.modelData.halign === "left" ? 0 : layer.modelData.halign === "right" ? -width : -width / 2
                y: layer.modelData.valign === "top" ? 0 : layer.modelData.valign === "bottom" ? -height : -height / 2
                text: layer.value
                textFormat: Text.PlainText
                horizontalAlignment: layer.modelData.halign === "left" ? Text.AlignLeft : layer.modelData.halign === "right" ? Text.AlignRight : Text.AlignHCenter
                font.family: fontLoader.status === FontLoader.Ready ? fontLoader.name : layer.modelData.family
                font.pixelSize: layer.modelData.pixelSize
                color: Qt.rgba(layer.modelData.color[0], layer.modelData.color[1], layer.modelData.color[2], layer.modelData.alpha)
            }
        }
    }
}
