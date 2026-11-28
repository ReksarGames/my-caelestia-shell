import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Plugins")

    readonly property string lyricsUnit: "zen-lyrics.service"
    property string lyricsError

    onVisibleChanged: {
        if (visible && !lyricsAction.running)
            lyricsStatus.running = true;
    }
    Component.onCompleted: lyricsStatus.running = true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        NavRow {
            first: true
            icon: "widgets"
            text: "Виджеты"
            subtext: "Часы, напоминалки на рабочем столе"
            onClicked: root.nState.openSubPage(1)
        }

        NavRow {
            icon: "gesture"
            text: "Управление жестами"
            subtext: "Камера, курсор и рабочие столы"
            onClicked: root.nState.openSubPage(4)
        }

        NavRow {
            last: true
            icon: "bolt"
            text: "Electricity Monitor"
            subtext: !Electricity.cfg.enabled ? "Выключен" : Electricity.cfg.house ? "График по адресу" : "Выберите дом"
            onClicked: root.nState.openSubPage(5)
        }

        SectionHeader {
            text: Tr.tr("Advanced")
        }

        ToggleRow {
            id: lyricsToggle

            first: true
            last: true
            text: Tr.tr("Текст песни")
            subtext: root.lyricsError || Tr.tr("Локальная служба Zen и запуск при входе")
            enabled: lyricsStatus.available && !lyricsStatus.running && !lyricsAction.running
            onToggled: {
                root.lyricsError = "";
                lyricsAction.command = ["systemctl", "--user", checked ? "enable" : "disable", "--now", root.lyricsUnit];
                lyricsAction.running = true;
            }
        }

        Process {
            id: lyricsStatus

            property bool available
            command: ["systemctl", "--user", "is-active", "--quiet", root.lyricsUnit]
            onExited: exitCode => {
                available = exitCode === 0 || exitCode === 3;
                lyricsToggle.checked = exitCode === 0;
            }
        }

        Process {
            id: lyricsAction

            onExited: exitCode => {
                if (exitCode !== 0)
                    root.lyricsError = Tr.tr("Не удалось переключить службу");
                lyricsStatus.running = true;
            }
        }
    }
}
