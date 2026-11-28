pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.modules.nexus.common
import qs.services

PageBase {
    id: root

    title: "Electricity Monitor"
    isSubPage: true
    property string editing
    readonly property var keys: ["city", "street", "house"]
    readonly property var labels: ["Населённый пункт", "Улица", "Дом и ввод"]

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        ToggleRow {
            first: true
            last: true
            text: "Показывать монитор"
            subtext: Electricity.message || "График отключений в Dashboard · YASNO"
            enabled: Electricity.ready && !(Electricity.busy && Electricity.request.op === "save")
            checked: !!Electricity.cfg.enabled
            onToggled: Electricity.change({enabled: checked})
        }

        SectionHeader { text: "Адрес"; visible: !!Electricity.cfg.enabled }
        Repeater {
            model: root.keys
            delegate: ColumnLayout {
                id: field
                required property string modelData
                required property int index
                readonly property bool editing: root.editing === modelData
                visible: !!Electricity.cfg.enabled
                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall / 2
                NavRow {
                    first: field.index === 0
                    last: field.index === 2 && !field.editing
                    icon: ["location_city", "signpost", "apartment"][field.index]
                    text: root.labels[field.index]
                    subtext: Electricity.cfg[field.modelData]?.value || "Не выбрано"
                    enabled: !Electricity.busy && (!field.index || !!Electricity.cfg[root.keys[field.index - 1]])
                    onClicked: {
                        Electricity.options = [];
                        root.editing = field.editing ? "" : field.modelData;
                        if (field.editing) input.field.forceActiveFocus();
                    }
                }
                TextFieldRow {
                    id: input
                    visible: field.editing
                    label: "Поиск"
                    placeholderText: field.index === 2 ? "Номер дома" : "Название по-украински"
                    field.onAccepted: Electricity.search(field.modelData, field.textInput)
                    onValueEdited: Electricity.options = []
                }
                readonly property string textInput: input.field.text
                RowButton {
                    visible: field.editing
                    last: !Electricity.options.length
                    icon: "search"
                    text: "Найти"
                    enabled: !Electricity.busy && !!field.textInput.trim()
                    onClicked: Electricity.search(field.modelData, field.textInput)
                }
                Repeater {
                    model: field.editing && Electricity.searchField === field.modelData ? Electricity.options : []
                    delegate: RowButton {
                        required property var modelData
                        required property int index
                        text: modelData.value
                        last: index === Electricity.options.length - 1
                        onClicked: {
                            const values = {};
                            values[field.modelData] = modelData;
                            for (const key of root.keys.slice(field.index + 1)) values[key] = null;
                            root.editing = "";
                            Electricity.change(values);
                        }
                    }
                }
            }
        }
        SectionHeader { text: "Отображение"; visible: !!Electricity.cfg.enabled }
        ToggleRow {
            first: true
            visible: !!Electricity.cfg.enabled
            text: "Адрес на виджете"
            checked: !!Electricity.cfg.showAddress
            enabled: !Electricity.busy
            onToggled: Electricity.change({showAddress: checked})
        }
        StepperRow {
            last: true
            visible: !!Electricity.cfg.enabled
            label: "Обновление, мин"
            from: 1
            to: 120
            value: Electricity.cfg.interval || 5
            enabled: !Electricity.busy
            onMoved: value => Electricity.change({interval: value})
        }
    }
}
