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

    // What a widget shows for a while instead of its own file, when it goes through a folder
    property var passing: ({})
    property var turning: ({})
    // How many files in a row the clock went past, because they cannot be shown
    property var skipped: ({})
    readonly property int mostSkipped: 20

    function fileOf(widgetId) {
        return passing[widgetId] || (plugin ? String(plugin.setting("file_" + widgetId, "")) : "");
    }

    // The editor has room for a few settings only. The others are kept here, for every widget.
    readonly property var usualLook: ({
        fill: false, corner: 0, glow: 0, speed: 100, plays: "always", every: 0, typed: true, color: "#ff8f40", characters: ""
    })

    function look(widgetId) {
        return Object.assign({}, usualLook, plugin && widgetId !== "" ? plugin.setting("look_" + widgetId, {}) : {});
    }

    function setLook(widgetId, key, value) {
        const own = Object.assign({}, plugin.setting("look_" + widgetId, {}));
        if (value === usualLook[key]) delete own[key];
        else own[key] = value;
        plugin.setSetting("look_" + widgetId, own);
    }

    property string stylingFor: ""
    property bool stylingLeft: false

    // The panel opens on the side where the widget is not
    function style(widgetId, left) {
        stylingFor = widgetId;
        stylingLeft = left;
        plugin.windows.open("style");
    }

    // On to the next file of the same folder. By hand it stays, by the clock it is not saved.
    function turn(widgetId, back, keep) {
        const now = Date.now();
        const file = fileOf(widgetId);
        // The same widget on a second screen has a clock as well
        if (file === "" || turning[widgetId] && now - turning[widgetId] < (keep ? 200 : 5000)) return;
        turning[widgetId] = now;
        step(widgetId, file, back, keep, () => {});
    }

    function step(widgetId, file, back, keep, stay) {
        const argv = ["python3", plugin.path + "/ascii_gif.py", "--next"].concat(back ? ["--back"] : [], ["--", file]);
        const started = plugin.exec(argv, (code, out, err) => {
            const answer = read(code, out, err);
            // Another file was chosen in the meantime
            if (fileOf(widgetId) !== file) return;
            if (!answer.file || answer.file === file) {
                stay();
                return;
            }
            if (keep) plugin.setSetting("file_" + widgetId, answer.file);
            const all = Object.assign({}, passing);
            if (keep) delete all[widgetId];
            else all[widgetId] = answer.file;
            passing = all;
        });
        if (!started) stay();
    }

    function pick(widgetId) {
        pickingFor = widgetId;
        plugin.windows.open("picker");
    }

    function picked(path) {
        if (pickingFor !== "") {
            const all = Object.assign({}, passing);
            delete all[pickingFor];
            passing = all;
            plugin.setSetting("file_" + pickingFor, path);
        }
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
                const error = answer.error ? answer.error : "";
                const finish = () => {
                    skipped[widgetId] = 0;
                    if (results[widgetId].request === request) remember(widgetId, { request: request, gif: gif, busy: false, error: error });
                };
                // By the clock, a file that cannot be shown is left out. The last picture stays until the next one is ready.
                const unfit = ["unreadable", "no_frames", "missing"].includes(error);
                if (unfit && passing[widgetId] === file && (skipped[widgetId] || 0) < mostSkipped) {
                    skipped[widgetId] = (skipped[widgetId] || 0) + 1;
                    step(widgetId, file, false, false, finish);
                } else {
                    finish();
                }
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
