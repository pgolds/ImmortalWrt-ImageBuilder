'use strict';
'require view';
'require fs';
'require ui';
'require poll';

function readStatus() {
	return fs.exec('/usr/libexec/tutuicmptunnel-status').then(function(res) {
		return JSON.parse(res.stdout);
	});
}

return view.extend({
	load: readStatus,

	render: function(data) {
		var state = E('strong', { 'role': 'status' });
		var backend = E('span');
		var moduleState = E('span');
		var details = E('pre', { 'style': 'white-space:pre-wrap;overflow-wrap:anywhere' });
		var logs = E('pre', { 'style': 'white-space:pre-wrap;overflow-wrap:anywhere' });
		var error = E('p', { 'role': 'alert', 'hidden': true });
		var buttons = [];

		function update(info) {
			state.textContent = info.active ? _('Configuration applied') : _('Stopped or not applied');
			backend.textContent = info.backend === 'kmod' ? _('Kernel Module') :
				info.backend === 'bpf' ? _('eBPF') : _('None');
			moduleState.textContent = info.module_loaded ? _('Loaded') : _('Not loaded');
			details.textContent = info.status || _('No runtime configuration');
			logs.textContent = info.log || _('No log entries');
			error.hidden = true;
		}

		function action(command, ev) {
			buttons.forEach(function(button) { button.disabled = true; });
			return fs.exec('/etc/init.d/tutuicmptunnel', [ command ]).then(function(res) {
				if (res.code !== 0)
					ui.addNotification(null, E('p', _('Operation failed. Check the service log.')), 'error');
				return readStatus().then(update);
			}).catch(function(err) {
				ui.addNotification(null, E('p', err.message), 'error');
			}).finally(function() {
				buttons.forEach(function(button) { button.disabled = !L.hasViewPermission(); });
			});
		}

		[
			[ 'start', _('Start'), 'cbi-button-apply' ],
			[ 'reload', _('Restart'), 'cbi-button-action' ],
			[ 'stop', _('Stop'), 'cbi-button-reset' ]
		].forEach(function(item) {
			buttons.push(E('button', {
				'type': 'button',
				'class': 'cbi-button ' + item[2],
				'disabled': !L.hasViewPermission(),
				'click': ui.createHandlerFn(null, action, item[0])
			}, item[1]));
		});

		update(data);
		poll.add(function() {
			return readStatus().then(update).catch(function(err) {
				error.textContent = _('Status unavailable') + ': ' + err.message;
				error.hidden = false;
			});
		}, 5);

		return E('div', [
			E('h2', 'tutuicmptunnel'),
			E('div', { 'class': 'cbi-section' }, [
				E('p', state),
				E('p', [ _('Backend'), ': ', backend ]),
				E('p', [ _('Kernel Module'), ': ', moduleState ]),
				E('div', { 'class': 'cbi-page-actions' }, buttons),
				error
			]),
			E('h3', _('Runtime Status')),
			details,
			E('h3', _('Service Log')),
			logs
		]);
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
