'use strict';
'require view';
'require form';
'require fs';
'require network';
'require uci';

function numberOption(section, name, label, min, max) {
	var o = section.option(form.Value, name, label);
	o.datatype = 'and(uinteger,range(' + min + ',' + max + '))';
	o.rmempty = false;
	o.write = function(sectionId, value) {
		uci.set('tutuicmptunnel', sectionId, name, String(Number(value)));
	};
	return o;
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('tutuicmptunnel'),
			network.getDevices(),
			fs.exec('/usr/libexec/tutuicmptunnel-status').then(function(res) {
				return JSON.parse(res.stdout);
			})
		]);
	},

	render: function(data) {
		var m = new form.Map('tutuicmptunnel', 'tutuicmptunnel');
		var s = m.section(form.NamedSection, 'main', 'global', _('General Settings'));
		var available = data[2];
		var o;
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'backend', _('Backend'));
		o.value('kmod', available.kmod_available ? _('Kernel Module') : _('Kernel Module (not installed)'));
		o.value('bpf', available.bpf_available ? _('eBPF') : _('eBPF (not installed)'));
		o.default = 'kmod';
		o.validate = function(section, value) {
			var enabled = this.map.lookupOption('enabled', 'main')[0].formvalue('main');
			return enabled !== '1' || available[value + '_available'] ||
				_('The selected controller is not installed.');
		};

		o = s.option(form.ListValue, 'role', _('Role'));
		o.value('client', _('Client'));
		o.value('server', _('Server'));
		o.default = 'client';

		o = s.option(form.DynamicList, 'interfaces', _('Network Devices'));
		data[1].forEach(function(dev) {
			if (dev.getName() !== 'lo')
				o.value(dev.getName());
		});
		o.validate = function(section, value) {
			return data[1].some(function(dev) { return dev.getName() === value; }) ||
				_('Select an existing network device.');
		};
		o.depends('enabled', '1');
		o.rmempty = false;
		o.retain = true;

		o = numberOption(s, 'max_age', _('Session Timeout (seconds)'), 1, 4294967295);
		o.default = '60';
		o.rmempty = false;
		o.retain = true;
		o.depends('role', 'server');

		s = m.section(form.TypedSection, 'peer', _('Peers'));
		s.addremove = true;
		s.anonymous = true;
		s.nodescriptions = true;
		s.sectiontitle = function(sectionId) {
			return uci.get('tutuicmptunnel', sectionId, 'name') || _('Peer');
		};

		o = s.option(form.Flag, 'enabled', _('Enable'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'name', _('Name'));
		o.datatype = 'maxlength(64)';
		o.rmempty = true;

		o = numberOption(s, 'uid', _('UID'), 0, 255);

		o = s.option(form.Value, 'address', _('Peer Address'));
		o.datatype = 'host';
		o.rmempty = false;

		o = numberOption(s, 'port', _('UDP Destination Port'), 1, 65535);

		o = numberOption(s, 'icmp_id', _('ICMP ID'), 0, 65535);
		o.default = '0';
		o.depends('tutuicmptunnel.main.role', 'server');

		o = s.option(form.Value, 'xor_key', _('XOR Key (hex)'));
		o.password = true;
		o.depends('tutuicmptunnel.main.backend', 'kmod');
		o.validate = function(section, value) {
			return !value || /^(?:[0-9a-fA-F]{2}){1,64}$/.test(value) ||
				_('Use 2 to 128 hexadecimal characters, in pairs.');
		};

		return m.render();
	}
});
