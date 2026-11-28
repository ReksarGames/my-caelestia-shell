pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var cfg: ({})
    property var data: ({})
    property var options: []
    property string searchField
    property string message
    property bool ready
    property bool busy
    property var request: ({})
    property var pending: null

    function start(job) {
        request = job;
        busy = true;
        worker.running = true;
    }
    function refresh() {
        if (!busy && cfg.enabled && cfg.house)
            start({op: "refresh"});
    }
    function change(values) {
        if (!ready || request.op === "save" && busy)
            return;
        const next = Object.assign({}, cfg, values);
        options = [];
        if (!next.enabled || ["city", "street", "house"].some(k => k in values))
            data = {};
        cfg = next;
        const job = {op: "save", cfg: next};
        if (busy) {
            pending = job;
            worker.signal(15);
        } else {
            start(job);
        }
    }
    function search(field, query) {
        if (!cfg.enabled || busy)
            return;
        options = [];
        searchField = field;
        start({op: "search", field, query});
    }
    Component.onCompleted: start({op: "load"})
    Timer {
        interval: (root.cfg.interval || 5) * 60000
        running: !!root.cfg.enabled && !!root.cfg.house
        repeat: true
        onTriggered: root.refresh()
    }
    Process {
        id: worker
        command: ["python3", Quickshell.shellPath("modules/electricity/monitor.py")]
        stdinEnabled: true
        onStarted: write(JSON.stringify(root.request) + "\n")
        stdout: StdioCollector { id: output }
        onExited: {
            const op = root.request.op;
            root.busy = false;
            if (root.pending) {
                const job = root.pending;
                root.pending = null;
                root.start(job);
                return;
            }
            let reply = {};
            try { reply = JSON.parse(output.text); } catch (_) { reply.error = true; }
            root.message = reply.error ? (op === "save" || op === "load" ? "Ошибка локальной конфигурации" : "Не удалось получить данные YASNO") : "";
            if (reply.error) {
                if (op === "save")
                    root.start({op: "load"});
                return;
            }
            if (reply.cfg) {
                root.cfg = reply.cfg;
                root.ready = true;
            }
            if (reply.data)
                root.data = reply.data;
            if (reply.options) {
                root.options = reply.options;
                if (!reply.options.length)
                    root.message = "Совпадений нет";
            }
            if (op === "load" || op === "save")
                root.refresh();
        }
    }
}
