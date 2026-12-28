import QtQuick
import qs.sdk

// Runs one conversion at a time for all the widgets, and remembers what came out.
PluginMain {
    id: root

    // widget id -> { request, gif, busy, error }
    property var results: ({})
    property string pickingFor: ""

    property var queue: []
    property bool running: false

    function fileOf(widgetId) {
        return plugin ? String(plugin.setting("file_" + widgetId, "")) : "";
    }

    function pick(widgetId) {
        pickingFor = widgetId;
        plugin.windows.open("picker");
    }

    function picked(path) {
        if (pickingFor !== "") plugin.setSetting("file_" + pickingFor, path);
        pickingFor = "";
    }

    // Same file and options as last time: nothing to do. The script itself keeps finished GIFs too,
    // so after a restart of the shell the answer comes at once.
    function convert(widgetId, file, options) {
        const request = JSON.stringify([file, options]);
        const last = results[widgetId];
        if (last && last.request === request && last.error === "") return;
        remember(widgetId, { request: request, gif: last ? last.gif : "", busy: true, error: "" });
        const job = {
            widgetId: widgetId,
            argv: ["--cache", plugin.cacheDir, "--slot", widgetId].concat(options, ["--", file]),
            done: answer => {
                if (results[widgetId].request !== request) return;
                const gif = answer.gif ? answer.gif : "";
                remember(widgetId, { request: request, gif: gif, busy: false, error: answer.error ? answer.error : "" });
            }
        };
        queue = queue.filter(other => other.widgetId !== widgetId).concat([job]);
        next();
    }

    function save(file, options) {
        queue = queue.concat([{
            widgetId: "",
            argv: options.concat(["--", file]),
            done: answer => {
                if (answer.gif) plugin.notify(plugin.t("saved"), answer.gif, { icon: answer.gif });
                else plugin.notify(plugin.t("err_" + answer.error), file);
            }
        }]);
        next();
    }

    function remember(widgetId, result) {
        const all = Object.assign({}, results);
        all[widgetId] = result;
        results = all;
    }

    function next() {
        if (running || queue.length === 0) return;
        const job = queue[0];
        queue = queue.slice(1);
        const started = plugin.exec(["python3", plugin.path + "/ascii_gif.py"].concat(job.argv), (code, out, err) => {
            running = false;
            job.done(read(code, out, err));
            next();
        });
        if (started) {
            running = true;
        } else {
            job.done({ error: "no_permission" });
            next();
        }
    }

    function read(code, out, err) {
        if (code === -1) return { error: "no_python" };
        try {
            const answer = JSON.parse(out);
            if (answer.error) plugin.log.warn(answer.error + ": " + answer.detail);
            return answer;
        } catch (e) {
            plugin.log.error("ascii_gif.py ended with " + code + ": " + err);
            return { error: "write_failed" };
        }
    }
}
