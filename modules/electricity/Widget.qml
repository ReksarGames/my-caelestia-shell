pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root
    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.large
    implicitHeight: content.implicitHeight + Tokens.padding.medium * 2
    property real now: Date.now() / 1000
    readonly property var days: Electricity.data.days || []
    readonly property var slots: Electricity.data.slots || []
    readonly property var day: days.find(d => d.start <= now && now < d.end)
    readonly property var slot: slots.find(s => s.start <= now && now < s.end)
    readonly property bool stale: !Electricity.data.fetched || now - Electricity.data.fetched > (Electricity.cfg.interval || 5) * 120
    readonly property var next: {
        if (stale || !slot) return null;
        let end = slot.end;
        for (const s of slots) {
            if (s.start < end) continue;
            if (s.start !== end) break;
            if (s.type !== slot.type) return s;
            end = s.end;
        }
        return null;
    }
    function tint(type) {
        return (!stale && ({NotPlanned: "#72bd83", Definite: "#df7878", Possible: "#e2bf69"})[type]) || Colours.palette.m3outline;
    }
    property bool tomorrow
    readonly property var shown: tomorrow ? days.find(d => day && d.start === day.end) : day
    Timer { interval: 1000; running: root.visible; repeat: true; onTriggered: root.now = Date.now() / 1000 }
    onVisibleChanged: now = Date.now() / 1000
    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.medium
        RowLayout {
            Layout.fillWidth: true
            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: root.tint(root.slot?.type)
                text: !Electricity.cfg.house ? "Укажите адрес в настройках" : root.stale ? (Electricity.data.fetched ? "Устаревшие данные" : "Нет данных") : root.day?.status === "EmergencyShutdowns" ? "Аварийные отключения · график не действует" : "По графику · " + (({NotPlanned: "свет есть", Definite: "света нет", Possible: "возможно отключение"})[root.slot?.type] || "неизвестно")
            }
            StyledText {
                visible: !!root.next
                text: root.next ? (({NotPlanned: "Включение", Definite: "Отключение", Possible: "Возможное отключение"})[root.next.type] || "Изменение") + " " + root.next.clock + " · через " + Math.ceil((root.next.start - root.now) / 60) + " мин" : ""
            }
            StyledText {
                text: root.tomorrow ? "Завтра ▾" : "Сегодня ▾"
                Accessible.role: Accessible.Button
                Accessible.name: "Поменять день графика"
                Accessible.onPressAction: root.tomorrow = !root.tomorrow
                activeFocusOnTab: true
                Keys.onReturnPressed: root.tomorrow = !root.tomorrow
                TapHandler { onTapped: root.tomorrow = !root.tomorrow }
            }
            StyledText {
                text: Electricity.busy ? "Обновление…" : "Обновить"
                enabled: !Electricity.busy && !!Electricity.cfg.house
                TapHandler { onTapped: Electricity.refresh() }
                Accessible.role: Accessible.Button
                Accessible.name: text
                Accessible.onPressAction: Electricity.refresh()
                activeFocusOnTab: enabled
                Keys.onReturnPressed: Electricity.refresh()
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 6
            color: Colours.palette.m3outline
            Repeater {
                model: root.shown ? root.slots.filter(s => s.start >= root.shown.start && s.end <= root.shown.end) : []
                delegate: Rectangle {
                    required property var modelData
                    x: parent.width * (modelData.start - root.shown.start) / (root.shown.end - root.shown.start)
                    width: parent.width * (modelData.end - modelData.start) / (root.shown.end - root.shown.start)
                    height: parent.height
                    color: root.tint(modelData.type)
                }
            }
        }
        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            font: Tokens.font.label.small
            visible: text.length > 0
            text: [root.shown?.status === "WaitingForSchedule" ? "Ожидается график" : root.shown?.status === "EmergencyShutdowns" ? "Аварийные отключения" : "", Electricity.message, Electricity.cfg.showAddress ? ["city", "street", "house"].map(k => Electricity.cfg[k]?.value).filter(Boolean).join(", ") : ""].filter(Boolean).join("   ·   ")
        }
    }
}
