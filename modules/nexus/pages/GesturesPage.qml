import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.nexus.common
import qs.services

PageBase {
    id: root

    title: "Управление жестами"
    isSubPage: true

    property string loadState
    property string activeState
    property string errorText
    property string bindingsError
    property string filesNotice
    property string hand: "left"
    property var profile: null
    property var previewFrame: null
    readonly property string gestureCommand: Quickshell.env("HOME") + "/.local/bin/gesture-caelestia"
    readonly property list<string> serviceCommand: ["systemctl", "--user"]
    readonly property string unit: "gesture-caelestia.service"
    readonly property bool busy: action.running || activeState === "activating" || activeState === "deactivating"

    readonly property list<MenuItem> hands: [
        MenuItem {
            text: "Левая"
            value: "left"
        },
        MenuItem {
            text: "Правая"
            value: "right"
        }
    ]
    readonly property var actions: [
        {
            key: "workspace",
            label: "Рабочие столы",
            hint: "Смахни влево для следующего стола, вправо для предыдущего"
        },
        {
            key: "pointer",
            label: "Курсор"
        },
        {
            key: "left",
            label: "ЛКМ / перетаскивание"
        },
        {
            key: "right",
            label: "Правый клик"
        },
        {
            key: "scroll",
            label: "Прокрутка"
        },
        {
            key: "dictation",
            label: "Диктовка",
            hint: "Super+Shift+D"
        }
    ]
    readonly property list<MenuItem> presets: [
        MenuItem {
            text: "Не назначено"
            value: "none"
        },
        MenuItem {
            text: "Открытая ладонь"
            value: "palm"
        },
        MenuItem {
            text: "Указательный + мизинец"
            value: "index-pinky"
        },
        MenuItem {
            text: "Большой + указательный"
            value: "thumb-index"
        },
        MenuItem {
            text: "Большой + безымянный"
            value: "thumb-ring"
        },
        MenuItem {
            text: "Знак V"
            value: "v-sign"
        },
        MenuItem {
            text: "Большой + мизинец"
            value: "thumb-pinky"
        },
        MenuItem {
            text: "Свой жест…"
            activeText: "Свой жест"
            value: "custom"
        }
    ]

    function describeHand(side: string): string {
        if (!previewFrame)
            return "";
        const detection = previewFrame.hands[side];
        if (!detection)
            return "Рука не видна";
        if (detection.pose === "neutral")
            return "Рука видна, жест не распознан";
        const preset = presets.find(item => item.value === detection.pose)?.text ?? "Свой жест";
        const actionLabel = actions.find(item => item.key === detection.action)?.label;
        return actionLabel ? preset + " → " + actionLabel : preset + " · не назначено";
    }

    function gestureFor(actionKey: string): string {
        if (profile?.custom?.[hand]?.[actionKey])
            return "custom";
        const bindings = profile?.[hand] ?? {};
        return presets.find(item => bindings[item.value] === actionKey)?.value ?? "none";
    }

    function assign(side: string, actionKey: string, gesture: string, sample: var): void {
        if (bindingProcess.running)
            return;
        bindingsError = "";
        bindingProcess.command = [gestureCommand, "assign", side, actionKey, gesture];
        if (gesture === "custom")
            bindingProcess.command = [...bindingProcess.command, JSON.stringify(sample)];
        bindingProcess.running = true;
    }

    component CameraFrame: ColumnLayout {
        spacing: Tokens.spacing.small

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(width * 0.75, 235)
            color: Colours.palette.m3surfaceContainerLowest
            radius: Tokens.rounding.medium
            clip: true

            Image {
                anchors.fill: parent
                anchors.margins: 1
                cache: false
                retainWhileLoading: true
                fillMode: Image.PreserveAspectFit
                source: root.previewFrame ? "data:image/jpeg;base64," + root.previewFrame.jpeg : ""
            }

            StyledText {
                anchors.centerIn: parent
                width: parent.width - Tokens.padding.large
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: root.previewFrame === null
                text: root.activeState === "active" || learn.running ? "Ожидание кадра…" : "Камера выключена"
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        Repeater {
            model: root.previewFrame ? root.hands : []

            RowLayout {
                id: handStatus

                required property var modelData
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                Rectangle {
                    implicitWidth: 9
                    implicitHeight: 9
                    radius: width / 2
                    border.color: Colours.palette.m3outline
                    color: handStatus.modelData.value === "left" ? "#5bebdc" : "#c6adff"
                }

                StyledText {
                    Layout.fillWidth: true
                    text: handStatus.modelData.text + " · " + root.describeHand(handStatus.modelData.value)
                    font: Tokens.font.body.small
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: Math.min(root.width, 1130)
        spacing: Tokens.spacing.extraSmall / 2

        ToggleRow {
            first: true
            last: true
            text: "Камера для жестов"
            subtext: root.busy ? "Переключение…" : root.loadState === "loaded" ? (checked ? "Распознавание включено" : "Распознавание выключено") : (root.loadState ? "Служба недоступна" : "Проверка службы…")
            checked: root.activeState === "active"
            disabled: root.loadState !== "loaded" || root.busy || learn.running
            onToggled: {
                action.command = [...root.serviceCommand, checked ? "start" : "stop", root.unit];
                action.running = true;
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.errorText
            wrapMode: Text.WordWrap
            font: Tokens.font.body.small
        }

        GridLayout {
            id: settingsGrid

            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            columns: width >= 710 ? 2 : 1
            columnSpacing: Tokens.spacing.large
            rowSpacing: Tokens.spacing.large

            ColumnLayout {
                Layout.column: 0
                Layout.row: settingsGrid.columns === 1 ? 1 : 0
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                Layout.preferredWidth: settingsGrid.width * 0.6
                spacing: Tokens.spacing.extraSmall / 2

                SectionHeader {
                    first: true
                    text: "Назначения жестов"
                }

                SelectRow {
                    first: true
                    last: true
                    Layout.bottomMargin: Tokens.spacing.small
                    label: "Рука"
                    menuItems: root.hands
                    active: root.hands.find(item => item.value === root.hand) ?? null
                    onSelected: item => root.hand = item.value
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.bindingsError
                    wrapMode: Text.WordWrap
                    font: Tokens.font.body.small
                }

                Repeater {
                    model: root.actions

                    SelectRow {
                        id: row

                        required property int index
                        required property var modelData
                        readonly property string gesture: root.gestureFor(modelData.key)

                        first: index === 0
                        last: index === root.actions.length - 1
                        menuOnTop: index >= 3
                        label: modelData.label
                        fallbackText: "—"
                        fallbackIcon: ""
                        enabled: root.profile !== null && !bindingProcess.running && !learn.running
                        subtext: {
                            if (modelData.key === "left" && gesture === "thumb-index")
                                return "Тап средним — клик. Удержание — перетаскивание";
                            if (gesture === "thumb-ring")
                                return modelData.hint ?? "Указательный и средний прямые";
                            if (gesture === "thumb-pinky" && modelData.key === "dictation")
                                return "Остальные три пальца прямые · Super+Shift+D";
                            return modelData.hint ?? "";
                        }
                        menuItems: root.presets
                        selectOnClick: false
                        active: root.presets.find(item => item.value === row.gesture) ?? null
                        onSelected: item => {
                            if (item.value === "custom") {
                                recordDialog.actionKey = modelData.key;
                                recordDialog.actionLabel = modelData.label;
                                recordDialog.side = root.hand;
                                recordDialog.sample = null;
                                recordDialog.failure = "";
                                recordDialog.open();
                            } else {
                                root.assign(root.hand, modelData.key, item.value, null);
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.column: settingsGrid.columns - 1
                Layout.row: 0
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                Layout.preferredWidth: settingsGrid.width * 0.39
                spacing: Tokens.spacing.small

                SectionHeader {
                    first: true
                    text: "Предпросмотр камеры"
                }

                CameraFrame {
                    Layout.fillWidth: true
                }

                RowLayout {
                    TextButton {
                        type: TextButton.Tonal
                        isRound: true
                        text: "Сохранить…"
                        disabled: root.profile === null || bindingProcess.running || learn.running
                        onClicked: {
                            profileFile.exporting = true;
                            profileFile.open();
                        }
                    }

                    TextButton {
                        type: TextButton.Tonal
                        isRound: true
                        text: "Загрузить…"
                        disabled: bindingProcess.running || learn.running
                        onClicked: {
                            profileFile.exporting = false;
                            profileFile.open();
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.filesNotice
                    wrapMode: Text.WordWrap
                    font: Tokens.font.body.small
                }
            }
        }

        Dialogs.FileDialog {
            id: profileFile

            property bool exporting
            title: exporting ? "Сохранить настройки жестов" : "Загрузить настройки жестов"
            fileMode: exporting ? Dialogs.FileDialog.SaveFile : Dialogs.FileDialog.OpenFile
            defaultSuffix: "json"
            nameFilters: ["Настройки жестов (*.json)"]
            onAccepted: {
                root.filesNotice = "";
                bindingProcess.command = [root.gestureCommand, exporting ? "export-profile" : "import-profile", selectedFile.toString()];
                bindingProcess.running = true;
            }
        }

        Controls.Dialog {
            id: recordDialog

            property string actionKey
            property string actionLabel
            property string side
            property string failure
            property var sample: null
            property bool saving: false

            parent: Controls.Overlay.overlay
            anchors.centerIn: parent
            width: Math.min(parent?.width ?? root.width, 510)
            modal: true
            closePolicy: saving ? Controls.Popup.NoAutoClose : Controls.Popup.CloseOnEscape
            padding: Tokens.padding.extraLarge
            onClosed: {
                if (learn.running)
                    learn.signal(15);
                sample = null;
            }

            background: Rectangle {
                color: Colours.palette.m3surfaceContainerHighest
                radius: Tokens.rounding.large
            }

            contentItem: ColumnLayout {
                spacing: Tokens.spacing.large

                StyledText {
                    Layout.fillWidth: true
                    text: "Свой жест · " + recordDialog.actionLabel
                    font: Tokens.font.title.large
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: {
                        if (recordDialog.failure)
                            return recordDialog.failure;
                        if (recordDialog.sample)
                            return "Поза записана. Убери руку из кадра и нажми «Сохранить».";
                        const handText = recordDialog.side === "left" ? "левой рукой" : "правой рукой";
                        return (learn.running ? "Идёт запись. " : "") + "Покажи позу " + handText + " и удерживай её около секунды.";
                    }
                    font: Tokens.font.body.medium
                }

                CameraFrame {
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: Tokens.spacing.small

                    TextButton {
                        type: TextButton.Text
                        isRound: true
                        text: "Отмена"
                        disabled: recordDialog.saving
                        onClicked: recordDialog.close()
                    }

                    TextButton {
                        type: TextButton.Tonal
                        isRound: true
                        text: recordDialog.sample ? "Записать заново" : "Записать"
                        disabled: learn.running || recordDialog.saving
                        onClicked: {
                            recordDialog.sample = null;
                            recordDialog.failure = "";
                            learn.command = [root.gestureCommand, "capture", recordDialog.side];
                            learn.running = true;
                        }
                    }

                    TextButton {
                        type: TextButton.Filled
                        isRound: true
                        text: "Сохранить"
                        disabled: !recordDialog.sample || learn.running || bindingProcess.running
                        onClicked: {
                            recordDialog.saving = true;
                            recordDialog.failure = "";
                            root.assign(recordDialog.side, recordDialog.actionKey, "custom", recordDialog.sample);
                        }
                    }
                }
            }
        }

        Timer {
            running: root.visible
            triggeredOnStart: true
            repeat: true
            interval: 1200
            onTriggered: query.running = true
        }

        Timer {
            id: previewStale

            interval: 2500
            onTriggered: root.previewFrame = null
        }

        Process {
            id: preview

            command: [root.gestureCommand, "preview"]
            running: root.visible && (root.activeState === "active" || learn.running)
            onRunningChanged: {
                if (!running) {
                    previewStale.stop();
                    root.previewFrame = null;
                }
            }

            stdout: SplitParser {
                onRead: line => {
                    root.previewFrame = JSON.parse(line);
                    previewStale.restart();
                }
            }
        }

        Process {
            id: query

            command: [...root.serviceCommand, "show", "-p", "LoadState", "-p", "ActiveState", "-p", "StatusText", root.unit]
            stdout: StdioCollector {
                onStreamFinished: {
                    const values = {};
                    for (const line of text.trim().split("\n")) {
                        const i = line.indexOf("=");
                        if (i > 0)
                            values[line.slice(0, i)] = line.slice(i + 1);
                    }
                    root.loadState = values.LoadState ?? "unavailable";
                    root.activeState = values.ActiveState ?? "";
                    root.errorText = root.activeState === "failed" ? (values.StatusText || "Служба остановилась с ошибкой") : "";
                }
            }
        }

        Process {
            id: action

            onExited: (exitCode, exitStatus) => {
                if (exitCode !== 0)
                    root.errorText = "Не удалось переключить службу жестов";
                query.running = true;
            }
        }

        Process {
            id: bindingProcess

            command: [root.gestureCommand, "profile"]
            running: true

            stdout: StdioCollector {
                onStreamFinished: {
                    if (text.trim())
                        root.profile = JSON.parse(text);
                }
            }
            stderr: StdioCollector {}

            onExited: exitCode => {
                const operation = bindingProcess.command[1];
                if (recordDialog.saving) {
                    recordDialog.saving = false;
                    if (exitCode === 0)
                        recordDialog.close();
                    else
                        recordDialog.failure = stderr.text.trim() || "Не удалось сохранить жест";
                } else if (operation === "export-profile" || operation === "import-profile") {
                    if (exitCode !== 0)
                        root.filesNotice = stderr.text.trim() || "Не удалось открыть файл настроек";
                    else
                        root.filesNotice = operation === "export-profile" ? "Настройки сохранены" : "Настройки загружены";
                } else if (exitCode !== 0) {
                    root.bindingsError = "Не удалось загрузить или сохранить назначения жестов";
                }
            }
        }

        Process {
            id: learn

            stdout: StdioCollector {
                onStreamFinished: {
                    if (recordDialog.visible && text.trim())
                        recordDialog.sample = JSON.parse(text);
                }
            }
            stderr: StdioCollector {}

            onExited: exitCode => {
                if (exitCode !== 0 && recordDialog.visible)
                    recordDialog.failure = stderr.text.trim() || "Не удалось записать жест";
                query.running = true;
            }
        }
    }
}
