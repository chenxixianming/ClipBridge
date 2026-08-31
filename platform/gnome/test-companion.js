// Contract test with simulated GNOME/Soup APIs. Does not access real clipboard.
import RealGio from 'gi://Gio';

const [, data] = RealGio.File.new_for_path('platform/gnome/clipbridge@local/extension.js').load_contents(null);
const source = new TextDecoder().decode(data).replace(/^import .*;\n/gm, '')
    .replace('export default class ClipBridge', 'class ClipBridge');
let listener = null;
let clipboard = '';
let deferReads = false;
const reads = [];
const pending = [];
const sent = [];
const settings = {
    value: ['<Control><Alt>v'],
    get_strv() { return this.value; },
    set_strv(_key, value) { this.value = value; },
};
const selection = {
    connect(_name, callback) { listener = callback; return 1; },
    disconnect() { listener = null; },
};
const Main = {sessionMode: {isLocked: false}, wm: {addKeybinding() {}, removeKeybinding() {}}};
class FakeSession {
    send_and_read_async(message, _priority, _cancel, callback) {
        sent.push(JSON.parse(new TextDecoder().decode(message.body.bytes)));
        pending.push([this, callback, message]);
    }
    send_and_read_finish(result) { return {get_data: () => new TextEncoder().encode(JSON.stringify(result))}; }
    abort() {}
}
const bridgeClass = new Function('Gio', 'GLib', 'Meta', 'Shell', 'Soup', 'St', 'Extension', 'Main', 'global', `${source}\nreturn ClipBridge;`)(
    {File: {new_for_path: () => ({load_contents: () => [true, new TextEncoder().encode(JSON.stringify({port: 40000, token: 'a'.repeat(64)}))]})}},
    {PRIORITY_DEFAULT: 0, SOURCE_CONTINUE: true, timeout_add_seconds: () => 1, Source: {remove() {}},
        get_user_runtime_dir: () => '/test', build_filenamev: parts => parts.join('/'),
        Bytes: class { constructor(bytes) { this.bytes = bytes; } }},
    {SelectionType: {SELECTION_CLIPBOARD: 1}, KeyBindingFlags: {NONE: 0}},
    {ActionMode: {NORMAL: 1}, AppSystem: {get_default: () => ({lookup_app: () => null})}},
    {Session: FakeSession, Message: {new: () => ({status_code: 200, request_headers: {append() {}},
        set_request_body_from_bytes(_mime, body) { this.body = body; }})}},
    {ClipboardType: {CLIPBOARD: 1}, Clipboard: {get_default: () => ({get_text: (_type, callback) => {
        const text = clipboard;
        if (deferReads) reads.push(() => callback(null, text));
        else callback(null, text);
    }})}},
    class { getSettings() { return settings; } }, Main, {display: {get_selection: () => selection}});

function check(value, message) { if (!value) throw new Error(message); }
function answer(enabled = true) {
    const [session, callback] = pending.shift();
    callback(session, {enabled, shortcut: '<Control><Alt>v'});
}
function copy(text, type = 1) { clipboard = text; listener(null, type); }

const extension = new bridgeClass();
extension.enable();
check(sent.length === 1 && sent[0].action === 'hello', 'must not read old clipboard on startup');
copy('before handshake');
check(sent.length === 1, 'must wait for client opt-in');
answer();
copy('PRIMARY should be ignored', 0);
check(sent.length === 1, 'PRIMARY selection is not clipboard');
copy('first');
for (let i = 0; i < 15; i++) copy(`queued ${i}`);
check(pending.length === 1, 'local posts must be serialized');
check(extension._queue.length === 10, 'bridge queue must be bounded');
answer();
check(sent.at(-1).text === 'queued 5', 'keep the newest ten queued copies in order');
while (pending.length > 0) answer();
deferReads = true;
copy('obsolete delayed read');
copy('newer clipboard');
reads.pop()();
reads.pop()();
check(pending.length === 1 && sent.at(-1).text === 'newer clipboard', 'late obsolete read must not reorder history');
answer();
deferReads = false;
Main.sessionMode.isLocked = true;
const beforeLock = sent.length;
copy('locked secret');
check(sent.length === beforeLock, 'must not read while locked');
Main.sessionMode.isLocked = false;
extension._send({action: 'hello'});
answer(false);
const beforePause = sent.length;
copy('paused secret');
check(sent.length === beforePause, 'must stop after client pause');
extension.disable();
check(listener === null && extension._queue.length === 0, 'disable must disconnect and clear queue');
print('PASS: companion opt-in, correct selection, bounded ordered queue, lock, pause and cleanup.');
