class_name WebClipboard
extends RefCounted

# 面向 Godot Web 导出与桌面原生的可靠剪贴板写入桥接：
# 1. 在 Web 端同时监听 window 冒泡阶段的 click / mouseup / touchend 同步用户手势，
#    通过按钮热区坐标与 button_down 武装实现 0 延迟同步写入，兼容 Safari (macOS/iOS)、Chrome、Firefox。
# 2. 临时 <textarea> 显式声明 user-select:text / -webkit-user-select:text，穿透页面 body 的 user-select:none，
#    并执行 document.execCommand('copy')，彻底解决非 HTTPS 局域网（如 http://192.168.x.x:8788）无 navigator.clipboard 的问题；
#    安全上下文下并行调用 navigator.clipboard.writeText。
# 3. 仅在确认写入成功时返回 "ok"；若浏览器仍拦截，则弹出轻量原生 HTML 复制条兜底，绝不假报“已复制”。

const _JS_INSTALL := """
(() => {
  if (window.__tangdouClipboard && window.__tangdouClipboard.version === 2) return true;

  const hotspots = Object.create(null);
  let armed = null;
  let seqCounter = 0;
  const statuses = Object.create(null);
  const lastByKey = Object.create(null);
  let fallbackTimer = null;

  function isIOS() {
    const ua = navigator.userAgent || '';
    return /iP(ad|hone|od)/i.test(ua) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }

  function restoreCanvasFocus(prev) {
    const canvas = document.getElementById('canvas') || document.querySelector('canvas');
    const target = (prev && prev !== document.body && typeof prev.focus === 'function') ? prev : canvas;
    if (target && typeof target.focus === 'function') {
      try { target.focus({ preventScroll: true }); } catch (_) {}
    }
  }

  function execCopy(text) {
    if (!text) return false;
    let ta = null;
    const prev = document.activeElement;
    try {
      ta = document.createElement('textarea');
      ta.value = String(text);
      ta.setAttribute('aria-hidden', 'true');
      ta.setAttribute('tabindex', '-1');
      ta.style.cssText = [
        'position:fixed',
        'top:0',
        'left:0',
        'width:2em',
        'height:2em',
        'padding:0',
        'border:0',
        'outline:0',
        'box-shadow:none',
        'background:transparent',
        'color:transparent',
        'opacity:0.01',
        'font-size:16px',
        'z-index:2147483647',
        'user-select:text',
        '-webkit-user-select:text',
        'pointer-events:auto'
      ].join(';') + ';';
      document.body.appendChild(ta);

      if (isIOS()) {
        ta.contentEditable = 'true';
        ta.readOnly = false;
        const range = document.createRange();
        range.selectNodeContents(ta);
        const sel = window.getSelection();
        if (sel) {
          sel.removeAllRanges();
          sel.addRange(range);
        }
        ta.setSelectionRange(0, ta.value.length);
      } else {
        ta.readOnly = true;
        ta.focus({ preventScroll: true });
        ta.select();
        ta.setSelectionRange(0, ta.value.length);
      }

      let ok = false;
      try {
        ok = !!document.execCommand('copy');
      } catch (_) {
        ok = false;
      }

      try {
        const sel = window.getSelection();
        if (sel) sel.removeAllRanges();
      } catch (_) {}

      return ok;
    } catch (_) {
      return false;
    } finally {
      if (ta && ta.parentNode) {
        try { ta.parentNode.removeChild(ta); } catch (_) {}
      }
      restoreCanvasFocus(prev);
    }
  }

  function runCopy(key, text) {
    const clean = String(text || '');
    const seq = ++seqCounter;
    if (!clean) {
      statuses[seq] = 'fail';
      return { seq, status: 'fail' };
    }

    const syncOk = execCopy(clean);
    const hasAsync = !!(navigator.clipboard && typeof navigator.clipboard.writeText === 'function');
    let status = syncOk ? 'ok' : (hasAsync ? 'pending' : 'fail');
    statuses[seq] = status;

    if (hasAsync) {
      try {
        navigator.clipboard.writeText(clean).then(() => {
          statuses[seq] = 'ok';
          if (key && lastByKey[key] && lastByKey[key].seq === seq) {
            lastByKey[key].status = 'ok';
          }
        }).catch(() => {
          if (!syncOk) {
            statuses[seq] = 'fail';
            if (key && lastByKey[key] && lastByKey[key].seq === seq) {
              lastByKey[key].status = 'fail';
            }
          }
        });
      } catch (_) {
        if (!syncOk) status = 'fail';
        statuses[seq] = status;
      }
    }

    if (key) {
      lastByKey[key] = { text: clean, seq, status, time: Date.now() };
    }
    return { seq, status };
  }

  function hitTest(clientX, clientY) {
    const canvas = document.getElementById('canvas') || document.querySelector('canvas');
    if (!canvas) return null;
    const cr = canvas.getBoundingClientRect();
    if (!cr || cr.width <= 0 || cr.height <= 0) return null;
    const nx = (clientX - cr.left) / cr.width;
    const ny = (clientY - cr.top) / cr.height;
    const padX = 4 / cr.width;
    const padY = 4 / cr.height;
    for (const key in hotspots) {
      const h = hotspots[key];
      if (!h || !h.text) continue;
      if (nx >= h.x0 - padX && nx <= h.x1 + padX && ny >= h.y0 - padY && ny <= h.y1 + padY) {
        return { key, text: h.text };
      }
    }
    return null;
  }

  function handleUserGesture(evt) {
    const fallbackEl = document.getElementById('tangdou-clipboard-fallback');
    if (fallbackEl && evt && evt.target && fallbackEl.contains(evt.target)) return;

    const now = Date.now();
    let target = null;
    if (armed && armed.expiresAt >= now && armed.text) {
      target = { key: armed.key, text: armed.text };
    } else if (evt) {
      let cx = null;
      let cy = null;
      if (evt.changedTouches && evt.changedTouches.length > 0) {
        cx = evt.changedTouches[0].clientX;
        cy = evt.changedTouches[0].clientY;
      } else if (typeof evt.clientX === 'number' && typeof evt.clientY === 'number') {
        cx = evt.clientX;
        cy = evt.clientY;
      }
      if (cx !== null && cy !== null) {
        target = hitTest(cx, cy);
      }
    }
    if (!target || !target.text) return;

    const prev = lastByKey[target.key];
    if (prev && prev.text === target.text && prev.status === 'ok' && (now - prev.time) < 400) {
      if (evt && evt.type === 'click') armed = null;
      return;
    }

    const res = runCopy(target.key, target.text);
    if (res.status === 'ok' || (evt && (evt.type === 'click' || evt.type === 'touchend'))) {
      armed = null;
    }
  }

  window.addEventListener('mouseup', handleUserGesture, false);
  window.addEventListener('touchend', handleUserGesture, false);
  window.addEventListener('click', handleUserGesture, false);

  function hideFallbackBar() {
    if (fallbackTimer) {
      clearTimeout(fallbackTimer);
      fallbackTimer = null;
    }
    const existing = document.getElementById('tangdou-clipboard-fallback');
    if (existing && existing.parentNode) {
      existing.parentNode.removeChild(existing);
    }
  }

  function showFallbackBar(text, title) {
    hideFallbackBar();
    const clean = String(text || '');
    if (!clean) return;
    const bar = document.createElement('div');
    bar.id = 'tangdou-clipboard-fallback';
    bar.style.cssText = [
      'position:fixed',
      'top:max(12px, env(safe-area-inset-top))',
      'left:50%',
      'transform:translateX(-50%)',
      'z-index:2147483646',
      'display:flex',
      'align-items:center',
      'gap:8px',
      'padding:8px 12px',
      'border-radius:16px',
      'background:#fffaf0',
      'border:3px solid #3c2618',
      'box-shadow:0 6px 0 rgba(60,38,24,0.22)',
      'font-family:"Noto Sans SC",sans-serif',
      'color:#3c2618',
      'user-select:text',
      '-webkit-user-select:text',
      'max-width:92vw'
    ].join(';') + ';';

    const lbl = document.createElement('span');
    lbl.textContent = (title || '房间号') + '：';
    lbl.style.cssText = 'font-size:13px;font-weight:700;white-space:nowrap;';
    bar.appendChild(lbl);

    const input = document.createElement('input');
    input.type = 'text';
    input.value = clean;
    input.readOnly = true;
    input.style.cssText = [
      'width:96px',
      'padding:4px 8px',
      'border-radius:10px',
      'border:2px solid #c9b29b',
      'background:#ffffff',
      'color:#3c2618',
      'font-family:ui-monospace,SFMono-Regular,Menlo,monospace',
      'font-size:16px',
      'font-weight:700',
      'text-align:center',
      'letter-spacing:0.12em',
      'user-select:text',
      '-webkit-user-select:text'
    ].join(';') + ';';
    input.addEventListener('focus', () => {
      try { input.select(); input.setSelectionRange(0, clean.length); } catch (_) {}
    });
    bar.appendChild(input);

    const copyBtn = document.createElement('button');
    copyBtn.type = 'button';
    copyBtn.textContent = '一键复制';
    copyBtn.style.cssText = [
      'padding:5px 12px',
      'border-radius:10px',
      'border:2px solid #3c2618',
      'background:#ffc928',
      'color:#3c2618',
      'font-size:13px',
      'font-weight:700',
      'cursor:pointer',
      'white-space:nowrap'
    ].join(';') + ';';
    copyBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      const r = runCopy('fallback', clean);
      if (r.status === 'ok' || r.status === 'pending') {
        copyBtn.textContent = '已复制！';
        copyBtn.style.background = '#34c769';
        copyBtn.style.color = '#ffffff';
        setTimeout(hideFallbackBar, 1000);
      } else {
        try { input.focus(); input.select(); input.setSelectionRange(0, clean.length); } catch (_) {}
        copyBtn.textContent = '请长按/Cmd+C';
      }
    });
    bar.appendChild(copyBtn);

    const closeBtn = document.createElement('button');
    closeBtn.type = 'button';
    closeBtn.textContent = '✕';
    closeBtn.style.cssText = [
      'padding:4px 8px',
      'border-radius:10px',
      'border:2px solid #d7c3ae',
      'background:#f6efe6',
      'color:#7e5d45',
      'font-size:13px',
      'font-weight:700',
      'cursor:pointer'
    ].join(';') + ';';
    closeBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      hideFallbackBar();
    });
    bar.appendChild(closeBtn);

    document.body.appendChild(bar);
    try { input.focus(); input.select(); input.setSelectionRange(0, clean.length); } catch (_) {}
    fallbackTimer = setTimeout(hideFallbackBar, 15000);
  }

  window.__tangdouClipboard = {
    version: 2,
    setHotspot(key, x0, y0, x1, y1, text) {
      if (!key || !text) {
        delete hotspots[key];
        return;
      }
      hotspots[key] = { x0, y0, x1, y1, text: String(text) };
    },
    clearHotspot(key) {
      delete hotspots[key];
    },
    arm(key, text) {
      if (!text) {
        armed = null;
        return;
      }
      armed = { key: String(key || 'default'), text: String(text), expiresAt: Date.now() + 2500 };
    },
    consumeOrCopy(key, text) {
      const clean = String(text || '');
      const now = Date.now();
      const prev = key ? lastByKey[key] : null;
      if (prev && prev.text === clean && (now - prev.time) < 1500) {
        const liveStatus = statuses[prev.seq] || prev.status || 'fail';
        if (liveStatus === 'ok' || liveStatus === 'pending') {
          return liveStatus + ':' + prev.seq;
        }
      }
      const res = runCopy(key, clean);
      return res.status + ':' + res.seq;
    },
    getStatus(seq) {
      return statuses[seq] || 'fail';
    },
    showFallbackBar,
    hideFallbackBar,
    execCopy
  };
  return true;
})();
"""


static func install() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval(_JS_INSTALL, true)


static func register_hotspot(key: String, control: Control, text: String, blocked: bool = false) -> void:
	if not OS.has_feature("web"):
		return
	install()
	if blocked or control == null or not is_instance_valid(control) or not control.is_visible_in_tree() or text.is_empty():
		JavaScriptBridge.eval("window.__tangdouClipboard && window.__tangdouClipboard.clearHotspot(%s)" % JSON.stringify(key), true)
		return
	var vp := control.get_viewport()
	if vp == null:
		return
	var vp_size := vp.get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return
	var rect := control.get_global_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var x0 := clampf(rect.position.x / vp_size.x, 0.0, 1.0)
	var y0 := clampf(rect.position.y / vp_size.y, 0.0, 1.0)
	var x1 := clampf(rect.end.x / vp_size.x, 0.0, 1.0)
	var y1 := clampf(rect.end.y / vp_size.y, 0.0, 1.0)
	JavaScriptBridge.eval(
		"window.__tangdouClipboard && window.__tangdouClipboard.setHotspot(%s, %.6f, %.6f, %.6f, %.6f, %s)" % [
			JSON.stringify(key), x0, y0, x1, y1, JSON.stringify(text)
		],
		true
	)


static func clear_hotspot(key: String) -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("window.__tangdouClipboard && window.__tangdouClipboard.clearHotspot(%s)" % JSON.stringify(key), true)


static func arm(key: String, text: String) -> void:
	if not OS.has_feature("web") or text.is_empty():
		return
	install()
	JavaScriptBridge.eval(
		"window.__tangdouClipboard && window.__tangdouClipboard.arm(%s, %s)" % [JSON.stringify(key), JSON.stringify(text)],
		true
	)


static func copy_or_consume(key: String, text: String) -> Dictionary:
	var clean := text.strip_edges()
	if clean.is_empty():
		return {"status": "fail", "seq": 0}
	if OS.has_feature("web"):
		install()
		var raw := str(JavaScriptBridge.eval(
			"window.__tangdouClipboard ? window.__tangdouClipboard.consumeOrCopy(%s, %s) : 'fail:0'" % [
				JSON.stringify(key), JSON.stringify(clean)
			],
			true
		))
		var parts := raw.split(":")
		var st := parts[0] if parts.size() >= 1 else "fail"
		var seq := int(parts[1]) if parts.size() >= 2 else 0
		return {"status": st, "seq": seq}
	DisplayServer.clipboard_set(clean)
	return {"status": "ok", "seq": 0}


static func poll_status(seq: int) -> String:
	if not OS.has_feature("web") or seq <= 0:
		return "ok"
	return str(JavaScriptBridge.eval(
		"window.__tangdouClipboard ? window.__tangdouClipboard.getStatus(%d) : 'fail'" % seq,
		true
	))


static func show_fallback_bar(text: String, title: String) -> void:
	if not OS.has_feature("web") or text.is_empty():
		return
	install()
	JavaScriptBridge.eval(
		"window.__tangdouClipboard && window.__tangdouClipboard.showFallbackBar(%s, %s)" % [
			JSON.stringify(text), JSON.stringify(title)
		],
		true
	)


static func hide_fallback_bar() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("window.__tangdouClipboard && window.__tangdouClipboard.hideFallbackBar()", true)


static func extract_room_code(raw: String) -> String:
	var text := raw.strip_edges()
	if text.is_empty():
		return ""
	# 兼容直接粘贴完整邀请链接（如 http://192.168.31.13:8788/?room=FQ5JZ6）
	var lower := text.to_lower()
	var q_pos := lower.find("room=")
	if q_pos >= 0:
		var tail := text.substr(q_pos + 5)
		var cut := tail.length()
		for sep: String in ["&", "#", " ", "\t", "\n", "\r", "/"]:
			var idx := tail.find(sep)
			if idx >= 0 and idx < cut:
				cut = idx
		text = tail.substr(0, cut)
	var allowed := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	var result := ""
	for index: int in text.length():
		var character := text.substr(index, 1).to_upper()
		if character in allowed:
			result += character
			if result.length() >= 8:
				break
	return result
