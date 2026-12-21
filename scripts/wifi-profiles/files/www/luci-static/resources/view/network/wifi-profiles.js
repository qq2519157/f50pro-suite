'use strict';
'require view';
'require rpc';
'require ui';
'require dom';
'require poll';

/* F50 Pro — 已记忆上级 Wi-Fi 档案 + 自动选网（ubus object: f50pro-wifi-profiles） */

var callStatus = rpc.declare({ object: 'f50pro-wifi-profiles', method: 'status' });
var callSave = rpc.declare({ object: 'f50pro-wifi-profiles', method: 'save', params: ['ssid', 'key', 'encryption', 'band', 'priority', 'enabled', 'name'] });
var callRemove = rpc.declare({ object: 'f50pro-wifi-profiles', method: 'remove', params: ['ssid'] });
var callCapture = rpc.declare({ object: 'f50pro-wifi-profiles', method: 'capture_current', params: ['name'] });
var callSelect = rpc.declare({ object: 'f50pro-wifi-profiles', method: 'select', params: ['ssid', 'force'] });
var callSetAuto = rpc.declare({ object: 'f50pro-wifi-profiles', method: 'set_auto', params: ['enabled'] });
var callScan = rpc.declare({ object: 'f50pro-wifi-profiles', method: 'scan' });

var CSS = [
	'.f50p-wrap { max-width: 1100px; margin: 0 auto; display: flex; flex-direction: column; gap: 16px; }',
	'.f50p-card { background: var(--background-color-high, #fff); color: var(--text-color-high, #141a33); border: 1px solid var(--border-color-low, #e6ecf5); border-radius: 20px; padding: 16px; }',
	'.f50p-head { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 10px; margin-bottom: 10px; }',
	'.f50p-title { margin: 0; font-size: 16px; font-weight: 600; }',
	'.f50p-sub { font-size: 13px; color: var(--text-color-medium, #535c72); margin: 4px 0 0; line-height: 1.5; }',
	'.f50p-badge { display: inline-flex; align-items: center; gap: 6px; padding: 3px 10px; border-radius: 999px; font-size: 12px; font-weight: 600; }',
	'.f50p-badge.ok { background: #eaf5ed; color: #25653c; }',
	'.f50p-badge.warn { background: #fff3da; color: #785311; }',
	'.f50p-badge.off { background: #f1f3f8; color: #535c72; }',
	'.f50p-grid3 { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; }',
	'.f50p-stat { background: var(--background-color-low, #f1f3f8); border: 1px solid var(--border-color-low, #e6ecf5); border-radius: 12px; padding: 12px 14px; }',
	'.f50p-stat-k { font-size: 12px; color: var(--text-color-medium, #535c72); margin-bottom: 4px; }',
	'.f50p-stat-v { font-size: 15px; font-weight: 600; word-break: break-word; }',
	'.f50p-stat-m { font-size: 12px; color: var(--text-color-medium, #535c72); margin-top: 4px; white-space: pre-line; }',
	'.f50p-actions { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 12px; align-items: center; }',
	'.f50p-btn { min-height: 34px; padding: 0 14px; border-radius: 999px; border: 1px solid var(--border-color-low, #e6ecf5); background: var(--background-color-low, #f1f3f8); color: var(--text-color-high, inherit); font-size: 13px; font-weight: 500; cursor: pointer; display: inline-flex; align-items: center; gap: 6px; }',
	'.f50p-btn.primary { background: var(--brand, #141a33); color: #fff; border-color: transparent; font-weight: 600; }',
	'.f50p-btn.danger { background: #fbefef; color: #9e293f; border-color: transparent; }',
	'.f50p-btn:disabled { opacity: .48; cursor: not-allowed; }',
	'.f50p-row { display: grid; grid-template-columns: 1.3fr 2fr .6fr .6fr .9fr auto; gap: 8px; align-items: center; padding: 10px 12px; border: 1px solid var(--border-color-low, #e6ecf5); border-radius: 12px; margin-bottom: 8px; }',
	'.f50p-row.active { border-color: #c5cef5; background: #eceeff; }',
	'.f50p-row .mono { font-family: ui-monospace, Menlo, Consolas, monospace; font-size: 13px; word-break: break-all; }',
	'.f50p-row .muted { color: var(--text-color-medium, #535c72); font-size: 12px; }',
	'.f50p-form { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; margin-top: 12px; }',
	'.f50p-field { display: flex; flex-direction: column; gap: 6px; min-width: 0; }',
	'.f50p-label { font-size: 12.5px; color: var(--text-color-medium, #535c72); }',
	'.f50p-input, .f50p-select { width: 100%; min-height: 34px; border-radius: 10px; border: 1px solid var(--border-color-low, #e6ecf5); background: var(--background-color-low, #fff); color: var(--text-color-high, inherit); padding: 0 10px; font-size: 13px; }',
	'.f50p-list { display: flex; flex-direction: column; gap: 8px; max-height: 360px; overflow-y: auto; margin-top: 12px; }',
	'.f50p-scan { display: flex; align-items: center; justify-content: space-between; gap: 10px; padding: 9px 12px; border: 1px solid var(--border-color-low, #e6ecf5); border-radius: 12px; }',
	'.f50p-scan.known { border-color: #c5cef5; background: #eceeff; }',
	'@media (max-width: 760px) { .f50p-grid3, .f50p-form { grid-template-columns: 1fr; } .f50p-row { grid-template-columns: 1fr 1fr; } }'
];

function h_el(sel, cls, text) {
	var e = E(sel, { 'class': cls || '' });
	if (text != null) e.textContent = text;
	return e;
}

function badge(text, kind) {
	return h_el('span', 'f50p-badge ' + (kind || 'off'), text);
}

function fmtTime(ts) {
	if (!ts) return '-';
	var d = new Date(ts * 1000);
	return '%04d-%02d-%02d %02d:%02d'.format(d.getFullYear(), d.getMonth() + 1, d.getDate(), d.getHours(), d.getMinutes());
}

var pollActive = null;

return view.extend({
	handleSaveApply: null,
	handleSave: null,

	load: function() {
		return L.resolveDefault(callStatus(), {}).then(function(s) { return { status: s || {} }; });
	},

	render: function(state) {
		var container = E('div', { 'class': 'f50p-wrap' });
		dom.content(document.head, E('style', {}, CSS.join('\n')));

		/* ---------------- status card ---------------- */
		var st = state.status || {};
		var sta = st.sta || {};
		var agent = st.agent || {};
		var last = agent.last_switch || null;
		var modeLabel = { wifi_first: 'Wi-Fi 优先 · 蜂窝兜底', cell_first: '蜂窝优先 · Wi-Fi 兜底', wifi_only: '仅 Wi-Fi 中继', cell_only: '仅蜂窝' }[st.route_mode] || (st.route_mode || '-');

		var autoBtn = E('button', { 'class': 'f50p-btn ' + (st.auto_select ? 'primary' : ''), 'click': function(ev) {
			ev.target.disabled = true;
			callSetAuto(!st.auto_select).then(function() { return ui.showModal(_('已更新'), [ E('p', {}, st.auto_select ? _('自动选网已关闭：掉线后只会尝试当前保存的上级 Wi-Fi。') : _('自动选网已开启：掉线且当前 Wi-Fi 不在空中时，自动切换到信号最好的已记忆网络。')) ]); }).then(function() { location.reload(); });
		} }, st.auto_select ? '自动选网：已开启' : '自动选网：已关闭');

		var statusCard = E('div', { 'class': 'f50p-card' }, [
			E('div', { 'class': 'f50p-head' }, [
				E('div', {}, [
					E('h3', { 'class': 'f50p-title' }, _('已记忆上级 Wi-Fi · 自动选网')),
					E('p', { 'class': 'f50p-sub' }, _('在家自动连家里路由、在公司自动连公司 Wi-Fi、都没有就走 5G。掉线后约 20～60 秒内自动切换；当前处于「仅蜂窝」模式时不做任何动作。'))
				]),
				badge(agent.running ? '守护运行中' : '守护未运行', agent.running ? 'ok' : 'warn')
			]),
			E('div', { 'class': 'f50p-grid3' }, [
				E('div', { 'class': 'f50p-stat' }, [ E('div', { 'class': 'f50p-stat-k' }, _('当前上级 Wi-Fi')), E('div', { 'class': 'f50p-stat-v' }, sta.ssid || '未配置'), E('div', { 'class': 'f50p-stat-m' }, (sta.connected ? '已连接' : '未连接') + (sta.signal != null ? (' · ' + sta.signal + ' dBm') : '') + ' · ' + (sta.band || '')) ]),
				E('div', { 'class': 'f50p-stat' }, [ E('div', { 'class': 'f50p-stat-k' }, _('出口策略')), E('div', { 'class': 'f50p-stat-v' }, modeLabel), E('div', { 'class': 'f50p-stat-m' }, st.route_mode == 'cell_only' ? '仅蜂窝：自动选网已暂停' : '自动选网可用') ]),
				E('div', { 'class': 'f50p-stat' }, [ E('div', { 'class': 'f50p-stat-k' }, _('最近一次切换')), E('div', { 'class': 'f50p-stat-v' }, last ? ((last.from || '-') + ' → ' + (last.to || '-')) : '无'), E('div', { 'class': 'f50p-stat-m' }, last ? (fmtTime(last.ts) + ' · ' + (last.source == 'auto' ? '自动' : '手动') + (last.result == 'error' ? (' · 失败：' + (last.error || '')) : '')) : '') ])
			]),
			E('div', { 'class': 'f50p-actions' }, [
				autoBtn,
				E('button', { 'class': 'f50p-btn', 'click': function(ev) {
				ev.target.disabled = true;
				var known = (st.profiles || []).filter(function(p) { return p.ssid == sta.ssid; })[0];
				var note = E('input', { 'class': 'f50p-input', 'style': 'margin:10px 0 14px', 'placeholder': _('备注（可留空，如：家 / 公司）'), 'value': known ? (known.name || '') : '' });
				ui.showModal(_('记住当前上级 Wi-Fi「%s」').format(sta.ssid || ''), [
					E('p', { 'class': 'f50p-sub' }, known ? _('该 Wi-Fi 已在档案中：只同步当前密码与加密方式，备注和优先级保持不变。') : _('保存当前上级 Wi-Fi 的名称、密码与加密方式；以后到这里掉线会自动回到它。')),
					note,
					E('div', { 'class': 'f50p-actions', 'style': 'margin-top:0;justify-content:flex-end' }, [
						E('button', { 'class': 'f50p-btn', 'click': function() { ui.hideModal(); ev.target.disabled = false; } }, _('取消')),
						E('button', { 'class': 'f50p-btn primary', 'click': function() {
							var name = (note.value || '').trim();
							ui.hideModal();
							callCapture(name || undefined).then(function(r) { return ui.showModal(_('已记忆当前 Wi-Fi'), [ E('p', {}, r && r.ok ? (known ? _('已更新「%s」的档案。').format((r.profile || {}).ssid || '') : _('已把当前上级 Wi-Fi「%s」保存为档案。').format((r.profile || {}).ssid || '')) : _('失败：' + ((r && r.error) || '未知错误'))) ]); }).then(function() { location.reload(); });
						} }, _('记住'))
					])
				]);
			} }, '把当前上级 Wi-Fi 记住'),
				E('button', { 'class': 'f50p-btn', 'click': function() { location.reload(); } }, '刷新')
			])
		]);
		container.appendChild(statusCard);

		/* ---------------- profiles ---------------- */
		var profCard = E('div', { 'class': 'f50p-card' }, [
			E('div', { 'class': 'f50p-head' }, [
				E('div', {}, [ E('h3', { 'class': 'f50p-title' }, _('已记忆网络')), E('p', { 'class': 'f50p-sub' }, _('按优先级从小到大尝试；同优先级取信号最强者。切换到某个档案后 2 分钟内不再自动切换；失败的档案会按 2→4→8…分钟退避。')) ])
			])
		]);
		var list = E('div', {});
		var profiles = st.profiles || [];
		if (!profiles.length)
			list.appendChild(E('p', { 'class': 'f50p-sub' }, _('还没有档案。点上方「把当前上级 Wi-Fi 记住」，或在下方表单里添加。')));

		/* Manual switch: the router first checks that the SSID is visible; when it is not, ask before
		 * dropping the uplink (25 s fail-safe AP + recovery) and only then force the switch. */
		var requestSelect = function(p, btn) {
			btn.disabled = true;
			callSelect(p.ssid).then(function(r) {
				if (r && r.ok == 1) { ui.addNotification(null, E('p', {}, _('正在切换到「%s」…').format(p.ssid))); return; }
				if (r && r.code == 'not_visible') {
					/* ui.showModal(title, children, ...classes): buttons live inside children (LuCI >= 23) */
					ui.showModal(_('「%s」当前不在范围').format(p.ssid), [
						E('p', {}, r.error),
						E('p', { 'class': 'f50p-sub' }, _('如果只是暂时搜不到，或你确定要切过去，可以点「仍要切换」。')),
						E('div', { 'class': 'button-row' }, [
							E('button', { 'class': 'btn', 'click': function() { ui.hideModal(); btn.disabled = false; } }, _('取消')),
							E('button', { 'class': 'btn cbi-button-positive', 'click': function() {
								ui.hideModal();
								callSelect(p.ssid, true).then(function(r2) { ui.addNotification(null, E('p', {}, r2 && r2.ok ? _('正在切换到「%s」…').format(p.ssid) : _('切换失败：' + ((r2 && r2.error) || '')))); });
							} }, _('仍要切换'))
						])
					]);
					return;
				}
				ui.addNotification(null, E('p', {}, _('切换失败：' + ((r && r.error) || ''))));
				btn.disabled = false;
			}, function() { btn.disabled = false; });
		};

		/* Fill the form from a profile / scan entry (editing keeps the stored key when left blank). */
		var editing = null;
		var fillForm = function(p, hasKey) {
			editing = p.ssid;
			fSsid.value = p.ssid;
			fName.value = p.name || '';
			fEnc.value = p.encryption || 'psk2';
			fBand.value = p.band || 'any';
			fPrio.value = (p.priority != null) ? p.priority : 100;
			fKey.value = '';
			fKey.placeholder = hasKey ? '留空保持已保存的密码' : '密码 8~63 位';
			submitBtn.textContent = hasKey ? '保存修改' : '添加 / 更新档案';
			window.scrollTo({ top: profCard.offsetTop - 10, behavior: 'smooth' });
			fKey.focus();
		};

		profiles.forEach(function(p) {
			var isActive = (p.ssid == sta.ssid);
			list.appendChild(E('div', { 'class': 'f50p-row' + (isActive ? ' active' : '') }, [
				E('div', {}, [ E('div', { 'class': 'mono' }, p.ssid), E('div', { 'class': 'muted' }, (p.name || '无备注') + (isActive ? ' · 当前使用' : '')) ]),
				E('div', { 'class': 'muted' }, (p.encryption == 'none' ? '开放' : (p.encryption.indexOf('sae') >= 0 ? 'WPA2/WPA3' : 'WPA2')) + ' · ' + (p.band == 'any' ? '自动频段' : (p.band == '5g' ? '5 GHz' : '2.4 GHz')) + (p.enabled ? '' : ' · 已停用')),
				E('div', { 'class': 'mono' }, 'P' + p.priority),
				isActive ? badge('使用中', 'ok') : (p.enabled ? badge('已记忆') : badge('停用')),
				E('div', { 'class': 'muted' }, isActive ? '-' : ''),
				E('div', { 'class': 'f50p-actions', 'style': 'margin:0' }, [
					E('button', Object.assign({ 'class': 'f50p-btn primary', 'click': function(ev) { requestSelect(p, ev.target); } }, isActive ? { 'disabled': 'disabled' } : {}), '切换'),
					E('button', { 'class': 'f50p-btn', 'click': function() { fillForm(p, p.has_key); } }, '编辑'),
					E('button', { 'class': 'f50p-btn', 'click': function(ev) { ev.target.disabled = true; callSave({ ssid: p.ssid, enabled: !p.enabled }).then(function() { location.reload(); }); } }, p.enabled ? '停用' : '启用'),
					E('button', { 'class': 'f50p-btn danger', 'click': function(ev) { ev.target.disabled = true; ui.showModal(_('删除档案'), [ E('p', {}, _('确定忘记「%s」？只删除档案，不影响当前连接。').format(p.ssid)), E('div', { 'class': 'button-row' }, [ E('button', { 'class': 'btn', 'click': function() { ui.hideModal(); ev.target.disabled = false; } }, _('取消')), E('button', { 'class': 'btn cbi-button-negative', 'click': function() { ui.hideModal(); callRemove(p.ssid).then(function() { location.reload(); }); } }, _('删除')) ]) ]); } }, '忘记')
				])
			]));
		});
		profCard.appendChild(list);

		/* add form */
		var fSsid = E('input', { 'class': 'f50p-input', 'placeholder': 'Wi-Fi 名称 (SSID)', 'maxlength': 32 });
		var fKey = E('input', { 'class': 'f50p-input', 'type': 'password', 'placeholder': '密码 8~63 位', 'maxlength': 63 });
		var fName = E('input', { 'class': 'f50p-input', 'placeholder': '备注（如：家 / 公司）', 'maxlength': 24 });
		var fEnc = E('select', { 'class': 'f50p-select' }, [ E('option', { 'value': 'psk2' }, 'WPA2'), E('option', { 'value': 'sae-mixed' }, 'WPA2/WPA3'), E('option', { 'value': 'sae' }, 'WPA3'), E('option', { 'value': 'psk-mixed' }, 'WPA/WPA2'), E('option', { 'value': 'none' }, '开放') ]);
		var fBand = E('select', { 'class': 'f50p-select' }, [ E('option', { 'value': 'any' }, '自动频段'), E('option', { 'value': '5g' }, '5 GHz'), E('option', { 'value': '2g' }, '2.4 GHz') ]);
		var fPrio = E('input', { 'class': 'f50p-input', 'type': 'number', 'value': '100', 'min': 0, 'max': 9999 });
		profCard.appendChild(E('div', { 'class': 'f50p-form' }, [
			E('div', { 'class': 'f50p-field' }, [ E('label', { 'class': 'f50p-label' }, 'Wi-Fi 名称'), fSsid ]),
			E('div', { 'class': 'f50p-field' }, [ E('label', { 'class': 'f50p-label' }, '密码'), fKey ]),
			E('div', { 'class': 'f50p-field' }, [ E('label', { 'class': 'f50p-label' }, '备注'), fName ]),
			E('div', { 'class': 'f50p-field' }, [ E('label', { 'class': 'f50p-label' }, '加密'), fEnc ]),
			E('div', { 'class': 'f50p-field' }, [ E('label', { 'class': 'f50p-label' }, '频段'), fBand ]),
			E('div', { 'class': 'f50p-field' }, [ E('label', { 'class': 'f50p-label' }, '优先级（小者优先）'), fPrio ])
		]));
		var submitBtn = E('button', { 'class': 'f50p-btn primary', 'click': function(ev) {
				ev.target.disabled = true;
				callSave({ ssid: fSsid.value.trim(), key: fKey.value, encryption: fEnc.value, band: fBand.value, priority: fPrio.value, name: fName.value.trim(), enabled: true })
					.then(function(r) { if (!(r && r.ok)) { ui.addNotification(null, E('p', {}, _('保存失败：' + ((r && r.error) || '')))); ev.target.disabled = false; return; } location.reload(); });
			} }, '添加 / 更新档案');
		profCard.appendChild(E('div', { 'class': 'f50p-actions' }, [ submitBtn ]));
		container.appendChild(profCard);

		/* ---------------- scan ---------------- */
		var scanList = E('div', { 'class': 'f50p-list' }, E('p', { 'class': 'f50p-sub' }, '点「扫描」查看周围 Wi-Fi；已记忆的会高亮，可一键填入上方表单。'));
		var scanBtn = E('button', { 'class': 'f50p-btn', 'click': function(ev) {
			ev.target.disabled = true;
			ev.target.textContent = '扫描中…';
			callScan().then(function(r) {
				ev.target.disabled = false;
				ev.target.textContent = '扫描';
				dom.content(scanList);
				var results = (r && r.results) || [];
				results.forEach(function(s) {
					var meta = (s.enc_label || '') + ' · ' + (s.band == '5g' ? '5 GHz' : '2.4 GHz') + ' · ch' + s.channel + ' · ' + s.signal + ' dBm';
					if (s.known) meta += ' · 已记忆' + (s.profile_name ? ('（' + s.profile_name + '）') : '');
					var fill = E('button', { 'class': 'f50p-btn', 'click': function() {
						var kp = profiles.filter(function(x) { return x.ssid == s.ssid; })[0];
						/* known SSID: edit the stored profile (name/band/priority kept), type a new key to update it;
						 * unknown: pre-fill what the scan saw */
						fillForm(kp || { ssid: s.ssid, encryption: s.encryption || 'psk2', band: s.band || 'any', priority: s.profile_priority }, !!(kp && kp.has_key));
					} }, (function() { var k = profiles.filter(function(x) { return x.ssid == s.ssid; })[0]; return k ? '编辑 / 更新密码' : '填入表单'; })());
					scanList.appendChild(E('div', { 'class': 'f50p-scan' + (s.known ? ' known' : '') }, [
						E('div', {}, [ E('div', { 'class': 'mono' }, s.ssid), E('div', { 'class': 'muted' }, meta) ]),
						fill
					]));
				});
				if (r && r.ok && results.length == 0)
					scanList.appendChild(E('p', { 'class': 'f50p-sub' }, '没有扫描到网络（中继忙或 radio 被占用），稍后再试。'));
			});
		} }, '扫描');
		var scanCard = E('div', { 'class': 'f50p-card' }, [
			E('div', { 'class': 'f50p-head' }, [
				E('div', {}, [ E('h3', { 'class': 'f50p-title' }, _('扫描周围 Wi-Fi')) ]),
				scanBtn
			]),
			scanList
		]);
		container.appendChild(scanCard);

		var pollFn = function() {
			callStatus().then(function(s) {
				if (!s) return;
				dom.content(container.querySelector('.f50p-grid3'), [
					E('div', { 'class': 'f50p-stat' }, [ E('div', { 'class': 'f50p-stat-k' }, '当前上级 Wi-Fi'), E('div', { 'class': 'f50p-stat-v' }, (s.sta || {}).ssid || '未配置'), E('div', { 'class': 'f50p-stat-m' }, ((s.sta || {}).connected ? '已连接' : '未连接') + ((s.sta || {}).signal != null ? (' · ' + s.sta.signal + ' dBm') : '')) ]),
					E('div', { 'class': 'f50p-stat' }, [ E('div', { 'class': 'f50p-stat-k' }, '出口策略'), E('div', { 'class': 'f50p-stat-v' }, modeLabel), E('div', { 'class': 'f50p-stat-m' }, s.route_mode == 'cell_only' ? '仅蜂窝：自动选网已暂停' : '自动选网可用') ]),
					E('div', { 'class': 'f50p-stat' }, [ E('div', { 'class': 'f50p-stat-k' }, '最近一次切换'), E('div', { 'class': 'f50p-stat-v' }, (s.agent || {}).last_switch ? (((s.agent.last_switch).from || '-') + ' → ' + ((s.agent.last_switch).to || '-')) : '无'), E('div', { 'class': 'f50p-stat-m' }, (s.agent || {}).last_result && s.agent.last_result.reason ? ('最近判断：' + s.agent.last_result.reason + ' · 候选 ' + (s.agent.last_result.candidates || 0)) : '') ])
				]);
			});
		};
		poll.add(pollFn, 5);
		pollActive = pollFn;

		return container;
	},

	unload: function() {
		if (pollActive) { poll.remove(pollActive); pollActive = null; }
	}
});
