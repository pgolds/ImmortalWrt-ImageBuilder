'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const pkg = path.join(__dirname, '..', 'package', 'luci-app-tutuicmptunnel');
const views = path.join(pkg, 'htdocs', 'luci-static', 'resources', 'view', 'tutuicmptunnel');
const options = new Map();
const writes = [];
class Section {
	option(type, name) {
		const o = {
			type,
			dependencies: [], choices: [],
			depends(...args) { this.dependencies.push(args); },
			value(...args) { this.choices.push(args); },
			formvalue() { return '1'; }
		};
		options.set(name, o);
		return o;
	}
}
class FormMap {
	section() { return new Section(); }
	render() { return Promise.resolve(this); }
	lookupOption(name) { return [options.get(name)]; }
}
function loadView(name, globals) {
	const code = fs.readFileSync(path.join(views, name + '.js'), 'utf8');
	return vm.runInNewContext('(function() {' + code + '\n})()', {
		view: { extend: v => v }, _: s => s, ...globals
	});
}
const available = { kmod_available: true, bpf_available: false };
function DeviceSelect() {}
DeviceSelect.prototype.renderWidget = function(section, index, value) {
	return { optional: this.optional || this.rmempty, value };
};
const inputAttributes = {};
function Value() {}
Value.prototype.renderWidget = function() {
	return { querySelector: () => ({ setAttribute(name, value) { inputAttributes[name] = value; } }) };
};
const formView = loadView('config', {
	form: { Map: FormMap, Value },
	widgets: { DeviceSelect },
	uci: { set(...args) { writes.push(args); } }
});

function element(tag, attrs, children) {
	if (!attrs || typeof attrs !== 'object' || Array.isArray(attrs) || attrs.tag) {
		children = attrs;
		attrs = {};
	}
	return { tag, ...attrs, children: Array.isArray(children) ? children : [children], textContent: '' };
}
function find(node, predicate) {
	if (!node || typeof node !== 'object') return null;
	if (predicate(node)) return node;
	for (const child of node.children || []) {
		const found = find(child, predicate);
		if (found) return found;
	}
	return null;
}

(async () => {
	await formView.render([null, ['eth0', 'br-lan', 'pppoe-wan', 'eth1.10', 'lo'].map(name => ({ getName: () => name })), available]);
	for (const name of ['max_age', 'uid', 'port', 'icmp_id']) {
		assert.match(options.get(name).datatype, /^and\(uinteger,range\(/);
		options.get(name).write('peer1', '042');
		assert.equal(writes.at(-1)[3], '42');
	}
	assert.equal(options.get('port').datatype, 'and(uinteger,range(1,65535))');
	assert.equal(options.get('interfaces').validate('main', 'eth0'), true);
	const interfaces = options.get('interfaces');
	assert.equal(interfaces.type, DeviceSelect);
	assert.equal(interfaces.multiple, true);
	assert.equal(interfaces.noaliases, true);
	assert.equal(interfaces.nocreate, true);
	assert.equal(interfaces.rmempty, false);
	const originalOptional = interfaces.optional;
	const deviceWidget = interfaces.renderWidget('main', 0, ['br-lan']);
	assert.equal(deviceWidget.optional, true, 'Allow deselecting the last device while editing.');
	assert.equal(interfaces.optional, originalOptional, 'Keep the form field required when saving.');
	const originalRender = DeviceSelect.prototype.renderWidget;
	DeviceSelect.prototype.renderWidget = () => { throw new Error('Render failed'); };
	assert.throws(() => interfaces.renderWidget('main', 0, ['br-lan']), /Render failed/);
	assert.equal(interfaces.optional, originalOptional);
	DeviceSelect.prototype.renderWidget = originalRender;
	for (const devices of [['eth0'], ['br-lan', 'eth1.10'], ['br-lan', 'pppoe-wan'], ['pppoe-wan']])
		assert.equal(interfaces.validate('main', devices), true);
	for (const devices of ['', [], null, ['lo'], ['eth0', 'missing'], 'eth0;reboot'])
		assert.notEqual(interfaces.validate('main', devices), true);
	assert.equal(options.get('backend').validate.call({ map: new FormMap() }, 'main', 'kmod'), true);
	assert.notEqual(options.get('backend').validate.call({ map: new FormMap() }, 'main', 'bpf'), true);
	assert.equal(options.get('xor_key').password, true);
	assert.equal(options.get('xor_key').datatype, 'string');
	assert.equal(options.get('xor_key').rmempty, true);
	options.get('xor_key').renderWidget('peer1', 0, '00a1');
	assert.equal(inputAttributes.inputmode, 'text');
	assert.equal(options.get('xor_key').dependencies[0][0], 'tutuicmptunnel.main.backend');
	for (const key of ['', 'ab', 'FF', '0f', 'a1', '00a1', 'aAbB', 'ff'.repeat(64)])
		assert.equal(options.get('xor_key').validate('peer1', key), true);
	for (const key of ['a', 'abc', '12345', 'zz', 'ff'.repeat(65), 'aa;reboot'])
		assert.notEqual(options.get('xor_key').validate('peer1', key), true);
	assert.match(options.get('xor_key').validate('peer1', 'abc'), /even number of characters/);
	assert.match(options.get('xor_key').validate('peer1', 'zz'), /0-9, A-F/);
	assert.equal(options.get('icmp_id').dependencies[0][0], 'tutuicmptunnel.main.role');

	let writable = true, pollFn, failStatus = false, failAction = false;
	const calls = [], notifications = [];
	const info = { active: true, backend: 'kmod', module_loaded: true, status: '<script>unsafe</script>', log: '' };
	const statusView = loadView('status', {
		E: element, L: { hasViewPermission: () => writable },
		poll: { add(fn) { pollFn = fn; } },
		ui: {
			createHandlerFn(ctx, fn, arg) { return ev => fn.call(ctx, arg, ev); },
			addNotification(...args) { notifications.push(args); }
		},
		fs: { exec(command, args) {
			calls.push([command, args]);
			if (command.endsWith('-status')) {
				if (failStatus) return Promise.reject(new Error('Permission denied'));
				return Promise.resolve({ code: 0, stdout: JSON.stringify(info) });
			}
			return Promise.resolve({ code: failAction ? 1 : 0 });
		} }
	});
	const tree = statusView.render(info);
	const status = find(tree, el => el.role === 'status');
	assert.equal(status.textContent, 'Configuration applied');
	assert.equal(find(tree, el => el.tag === 'pre').textContent, '<script>unsafe</script>');
	const stop = find(tree, el => el.tag === 'button' && el.children[0] === 'Stop');
	await stop.click({});
	assert(calls.some(([cmd, args]) => cmd === '/etc/init.d/tutuicmptunnel' && args[0] === 'stop'));
	failAction = true;
	await stop.click({});
	assert.equal(notifications.length, 1);
	info.active = false;
	await pollFn();
	assert.equal(status.textContent, 'Stopped or not applied');
	failStatus = true;
	await pollFn();
	assert.equal(find(tree, el => el.role === 'alert').hidden, false);
	writable = false;
	assert.equal(find(statusView.render(info), el => el.tag === 'button').disabled, true);

	const acl = JSON.parse(fs.readFileSync(path.join(pkg, 'root/usr/share/rpcd/acl.d/luci-app-tutuicmptunnel.json')));
	const permissions = acl['luci-app-tutuicmptunnel'];
	assert.deepEqual(Object.keys(permissions.read.file), ['/usr/libexec/tutuicmptunnel-status']);
	assert.deepEqual(Object.keys(permissions.write.file).sort(), [
		'/etc/init.d/tutuicmptunnel reload', '/etc/init.d/tutuicmptunnel start', '/etc/init.d/tutuicmptunnel stop'
	]);
	JSON.parse(fs.readFileSync(path.join(pkg, 'root/usr/share/luci/menu.d/luci-app-tutuicmptunnel.json')));
	console.log('LuCI view, validation, controls and ACL tests passed (LuCI runtime mocked).');
})().catch(err => { console.error(err); process.exitCode = 1; });
