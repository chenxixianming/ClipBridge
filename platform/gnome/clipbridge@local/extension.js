import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import Soup from 'gi://Soup?version=3.0';
import St from 'gi://St';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

export default class ClipBridge extends Extension {
    enable() {
        this._active = true;
        this._enabled = false;
        this._queue = [];
        this._busy = false;
        this._clipboardGeneration = 0;
        this._session = new Soup.Session({timeout: 3});
        this._settings = this.getSettings();
        this._selection = global.display.get_selection();
        this._ownerChanged = this._selection.connect('owner-changed', (_selection, type) => {
            if (type !== Meta.SelectionType.SELECTION_CLIPBOARD) return;
            const generation = ++this._clipboardGeneration;
            if (type !== Meta.SelectionType.SELECTION_CLIPBOARD || !this._enabled || Main.sessionMode.isLocked)
                return;
            St.Clipboard.get_default().get_text(St.ClipboardType.CLIPBOARD, (_clipboard, text) => {
                if (generation === this._clipboardGeneration && this._active && this._enabled &&
                    !Main.sessionMode.isLocked && text !== null && new TextEncoder().encode(text).length <= 65536)
                    this._send({action: 'clipboard', text});
            });
        });
        Main.wm.addKeybinding('show-panel', this._settings, Meta.KeyBindingFlags.NONE,
            Shell.ActionMode.NORMAL, () => {
                this._send({action: 'show'});
                // A Shell-initiated activation can focus the app on Wayland.
                const app = Shell.AppSystem.get_default().lookup_app('io.clipbridge.clipbridge.desktop');
                app?.activate();
            });
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 5, () => {
            this._send({action: 'hello'});
            return GLib.SOURCE_CONTINUE;
        });
        this._send({action: 'hello'});
    }

    _send(payload) {
        if (!this._active) return;
        if (payload.action === 'hello' && this._queue.some(item => item.action === 'hello')) return;
        this._queue.push(payload);
        while (this._queue.filter(item => item.action === 'clipboard').length > 10)
            this._queue.splice(this._queue.findIndex(item => item.action === 'clipboard'), 1);
        this._drain();
    }

    _drain() {
        if (!this._active || this._busy || this._queue.length === 0) return;
        const payload = this._queue.shift();
        this._busy = true;
        let dispatched = false;
        try {
            const path = GLib.build_filenamev([GLib.get_user_runtime_dir(), 'clipbridge', 'bridge.json']);
            const [ok, data] = Gio.File.new_for_path(path).load_contents(null);
            if (!ok) return;
            const config = JSON.parse(new TextDecoder().decode(data));
            if (!Number.isInteger(config.port) || config.port < 1 || config.port > 65535 ||
                !/^[a-f0-9]{64}$/.test(config.token)) return;
            const message = Soup.Message.new('POST', `http://127.0.0.1:${config.port}/bridge`);
            message.request_headers.append('Authorization', `Bearer ${config.token}`);
            message.set_request_body_from_bytes('application/json',
                new GLib.Bytes(new TextEncoder().encode(JSON.stringify(payload))));
            this._session.send_and_read_async(message, GLib.PRIORITY_DEFAULT, null, (session, result) => {
                try {
                    const body = session.send_and_read_finish(result);
                    if (!this._active) return;
                    if (message.status_code !== 200) { this._enabled = false; return; }
                    const state = JSON.parse(new TextDecoder().decode(body.get_data()));
                    this._enabled = state.enabled === true;
                    if (typeof state.shortcut === 'string' &&
                        /^(<(Control|Alt|Shift|Super)>)+[a-z]$/.test(state.shortcut) &&
                        this._settings.get_strv('show-panel')[0] !== state.shortcut)
                        this._settings.set_strv('show-panel', [state.shortcut]);
                } catch (_) { this._enabled = false; }
                finally { this._busy = false; this._drain(); }
            });
            dispatched = true;
        } catch (_) { this._enabled = false; }
        finally {
            if (!dispatched) {
                this._busy = false;
                this._enabled = false;
                this._queue = [];
            }
        }
    }

    disable() {
        this._active = false;
        this._clipboardGeneration++;
        this._enabled = false;
        this._queue = [];
        if (this._timer) GLib.Source.remove(this._timer);
        if (this._ownerChanged) this._selection.disconnect(this._ownerChanged);
        Main.wm.removeKeybinding('show-panel');
        this._session?.abort();
        this._session = this._settings = this._selection = null;
        this._timer = this._ownerChanged = 0;
    }
}
