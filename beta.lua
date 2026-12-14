(() => {
  if (window.__probeCopy) window.__probeCopy.stop();
  if (window.__inspectFishing) delete window.__inspectFishing;
  if (window.__diagStop) window.__diagStop();
  if (window.__tokenReuseTest) window.__tokenReuseTest.stop();
  if (window.__autoCast) window.__autoCast.stop();
  if (window.__consoleCast) window.__consoleCast.stop();

  const CFG = {
    biteDelayMs: 1,
    loopMs: 16,
    castDelayMs: 1,
    castSpeedMul: 2.0,
    fixedWaitSec: 5,
    afterSaveMs: 60,
    afterOkMs: 1,
    afterNoMs: 90,
    timeoutMs: 2400,
    levelCloseCooldownMs: 120,
    hideCatchPopup: true,
    hideReelAnim: false,
    hideEventBanner: false,
    animSpeed: 1.0,
    turboAnim: false,
    nativeAuto: true,
    keepNativeAuto: true,
    autoSave: true,
    autoCloseLevelUp: true,
    pauseOutside: true,
    keepWakeLock: true,
    showUi: true,
    quiet: false
  };

  let tapId = null;
  let stopped = false;
  let ticking = false;
  let paused = false;
  let manualPause = false;
  let minimized = false;
  let activeTab = 'main';
  let selectedMapId = '';
  let lastReason = null;
  let lastPhase = 'IDLE';
  let lastCast = 0;
  let lastSave = 0;
  let lastAlert = 0;
  let lastVisualScan = 0;
  let lastBagCheck = 0;
  let lastSaveScan = 0;
  let lastWsCheck = 0;
  let lastLevelClose = 0;
  let lastUiRender = 0;
  let lastAutoSync = 0;
  let lastEventSig = '';
  let lastTpStatus = '';
  const runStartMs = performance.now();
  let bagText = null;
  let bagCount = null;
  let bagElCache = null;
  let saveBtnCache = null;
  let hookedWs = null;
  let wakeLock = null;
  let uiEl = null;
  let styleEl = null;
  let uiPos = { left: null, top: 68 };

  let waiting = false;
  let waitStart = 0;
  let lastOk = 0;
  let lastNo = 0;
  let pendingCatch = { id: '?', name: '?', rarity: '?', rarIdx: null };
  const stat = { ok: 0, fishno: 0, timeout: 0, total: 0, levelClosed: 0, popupHidden: 0, tpCount: 0 };
  const byRarity = {};
  const undos = [];

  const log = (...args) => { if (!CFG.quiet) console.log('[CONSOLE]', ...args); };
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  const fmtRuntime = (ms) => {
    const totalSec = Math.max(0, Math.floor((Number(ms) || 0) / 1000));
    const hh = String(Math.floor(totalSec / 3600)).padStart(2, '0');
    const mm = String(Math.floor((totalSec % 3600) / 60)).padStart(2, '0');
    const ss = String(totalSec % 60).padStart(2, '0');
    return `${hh}:${mm}:${ss}`;
  };

  const getFishing = () => window.G?.Fishing || null;

  const isCatchPopupEl = (el) => {
    if (!el || el === uiEl || el.id === 'kund1-mini-ui' || el.closest?.('#kund1-mini-ui')) return false;
    const txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
    if (!txt || txt.length > 420) return false;
    const hasSave = /simpan ke tas|simpan|ambil/i.test(txt);
    const hasCatchStats = /peluang\s*1\s*dari|\+\s*\d+\s*xp|peti harta|\bkg\b/i.test(txt);
    return hasSave && hasCatchStats;
  };

  const isReelBarEl = (el) => {
    if (!el || el === uiEl || el.id === 'kund1-mini-ui' || el.closest?.('#kund1-mini-ui')) return false;
    if (el.id === 'btn-cast' || el.closest?.('#btn-cast')) return false;
    const txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
    const cls = String(el.className || '');
    const id = String(el.id || '');
    if (txt.length > 70) return false;
    if (/ketuk\s*cepat|tap\s*cepat|fast\s*tap/i.test(txt)) return true;
    if (/\b(reel[-_]?bar|tug[-_]?bar|tap[-_]?bar|ketuk[-_]?bar|tension[-_]?bar|gauge[-_]?bar)\b/i.test(`${id} ${cls}`)) {
      return true;
    }
    return false;
  };

  const isEventBannerEl = (el) => {
    if (!el || el === uiEl || el.id === 'kund1-mini-ui' || el.closest?.('#kund1-mini-ui')) return false;
    const txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
    const cls = String(el.className || '');
    const id = String(el.id || '');
    if (!txt || txt.length > 110) return false;
    if (/\bmulai\s+\d{1,2}:\d{2}(:\d{2})?\b/i.test(txt) && !txt.includes('>')) return true;
    if (/ev-banner|event-banner|event-toast|ev-toast|event-ticker|ev-alert/i.test(`${id} ${cls}`)) return true;
    return false;
  };

  const shouldHideEl = (el) => {
    if (CFG.hideCatchPopup && isCatchPopupEl(el)) return true;
    if (CFG.hideReelAnim && isReelBarEl(el)) return true;
    if (CFG.hideEventBanner && isEventBannerEl(el)) return true;
    return false;
  };

  const ensureHideStyle = () => {
    if (!styleEl) {
      styleEl = document.createElement('style');
      styleEl.id = 'kund1-hide-visual-style';
      styleEl.textContent = `
        [data-kund1-hidden-ui="1"] {
          opacity: 0 !important;
          pointer-events: none !important;
          transition: none !important;
          animation: none !important;
        }
        [data-kund1-hidden-ui="1"] * {
          transition: none !important;
          animation: none !important;
        }
      `;
      document.head.appendChild(styleEl);
    }
  };

  const applyVisualHides = (now = performance.now(), forceScan = false) => {
    if (!CFG.hideCatchPopup && !CFG.hideReelAnim && !CFG.hideEventBanner) {
      removeVisualHides();
      return;
    }
    ensureHideStyle();
    if (!forceScan && now - lastVisualScan < 450) return;
    lastVisualScan = now;

    const nodes = document.querySelectorAll('div, section, article, aside, span, p, dialog, [role="dialog"]');
    for (let i = 0; i < nodes.length; i++) {
      const n = nodes[i];
      if (n === uiEl || n.id === 'kund1-mini-ui' || n.closest?.('#kund1-mini-ui')) continue;
      if (shouldHideEl(n)) {
        if (n.getAttribute('data-kund1-hidden-ui') !== '1') {
          n.setAttribute('data-kund1-hidden-ui', '1');
          n.style.setProperty('opacity', '0', 'important');
          n.style.setProperty('pointer-events', 'none', 'important');
          stat.popupHidden++;
        }
      } else if (n.getAttribute('data-kund1-hidden-ui') === '1') {
        n.removeAttribute('data-kund1-hidden-ui');
        n.style.removeProperty('opacity');
        n.style.removeProperty('pointer-events');
      }
    }
  };

  const removeVisualHides = () => {
    const nodes = document.querySelectorAll('[data-kund1-hidden-ui="1"]');
    for (let i = 0; i < nodes.length; i++) {
      nodes[i].removeAttribute('data-kund1-hidden-ui');
      nodes[i].style.removeProperty('opacity');
      nodes[i].style.removeProperty('pointer-events');
    }
    if (styleEl && styleEl.parentNode) {
      styleEl.parentNode.removeChild(styleEl);
    }
    styleEl = null;
  };

  const hookCastSpeed = () => {
    const f = getFishing();
    if (!f || typeof f.update !== 'function' || f.update.__kund1Cast) return;
    const origUpdate = f.update;
    const wrappedUpdate = function (dt, ...rest) {
      if (!stopped && !manualPause && !paused) {
        const mul = Number(CFG.castSpeedMul);
        if (Number.isFinite(mul) && mul > 0 && mul !== 1 && (this.state === 'charge' || this.state === 'cast')) {
          return origUpdate.call(this, dt * mul, ...rest);
        }
      }
      return origUpdate.call(this, dt, ...rest);
    };
    wrappedUpdate.__kund1Cast = true;
    f.update = wrappedUpdate;
    undos.push(() => {
      if (f.update === wrappedUpdate) f.update = origUpdate;
    });
  };

  const hookFixedWait = () => {
    const f = getFishing();
    if (!f) return;

    if (typeof f.land === 'function' && !f.land.__kund1Wait5) {
      const origLand = f.land;
      const wrappedLand = function (...args) {
        const res = origLand.apply(this, args);
        const waitSec = Number(CFG.fixedWaitSec);
        if (!stopped && !manualPause && !paused && Number.isFinite(waitSec) && waitSec > 0) {
          this.waitT = waitSec;
        }
        return res;
      };
      wrappedLand.__kund1Wait5 = true;
      f.land = wrappedLand;
      undos.push(() => {
        if (f.land === wrappedLand) f.land = origLand;
      });
    }

    const net = window.G?.Net;
    if (net && typeof net.ask === 'function' && !net.ask.__kund1RollSync) {
      const origAsk = net.ask.bind(net);
      const wrappedAsk = function (payload, ...rest) {
        const p = origAsk(payload, ...rest);
        if (payload && payload.t === 'roll' && p && typeof p.then === 'function') {
          p.then((d) => {
            const fish = getFishing();
            const waitSec = Number(CFG.fixedWaitSec);
            if (!stopped && !manualPause && !paused && fish && fish.state === 'wait' && Number.isFinite(waitSec) && waitSec > 0) {
              const srvWait = typeof d?.w === 'number' && Number.isFinite(d.w) ? Math.max(0.15, d.w) : waitSec;
              fish.waitT = Math.min(waitSec, srvWait);
            }
          }).catch(() => {});
        }
        return p;
      };
      wrappedAsk.__kund1RollSync = true;
      net.ask = wrappedAsk;
      undos.push(() => {
        if (net.ask === wrappedAsk) net.ask = origAsk;
      });
    }
  };

  const applyFixedWaitSec = (rawVal, minVal = 0.5, maxVal = 45) => {
    const num = Number(rawVal);
    if (!Number.isFinite(num) || num <= 0) return false;
    const clamped = Math.min(maxVal, Math.max(minVal, num));
    const cleanVal = Math.round(clamped * 10) / 10;
    CFG.fixedWaitSec = cleanVal;
    const f = getFishing();
    if (f && String(f.state ?? '').toLowerCase() === 'wait' && !stopped && !manualPause && !paused) {
      f.waitT = Math.min(Number(f.waitT) || cleanVal, cleanVal);
    }
    log('CFG fixedWaitSec ->', CFG.fixedWaitSec);
    return true;
  };

  const applyCastSpeedMul = (rawVal, minVal = 0.5, maxVal = 10) => {
    const num = Number(rawVal);
    if (!Number.isFinite(num) || num <= 0) return false;
    const clamped = Math.min(maxVal, Math.max(minVal, num));
    const cleanVal = Math.round(clamped * 10) / 10;
    CFG.castSpeedMul = cleanVal;
    log('CFG castSpeedMul ->', CFG.castSpeedMul);
    return true;
  };

  const fmtDurationMs = (ms) => {
    const s = Math.max(0, Math.floor((Number(ms) || 0) / 1000));
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    const rem = s % 60;
    if (h > 0) return `${h}j ${m}m ${rem}s`;
    return m > 0 ? `${m}m ${rem}s` : `${rem}s`;
  };

  const fmtClockTs = (ts) => {
    if (typeof ts !== 'number' || !Number.isFinite(ts) || ts <= 0) return null;
    try {
      const d = new Date(ts);
      if (Number.isNaN(d.getTime())) return null;
      const hh = String(d.getHours()).padStart(2, '0');
      const mm = String(d.getMinutes()).padStart(2, '0');
      const ss = String(d.getSeconds()).padStart(2, '0');
      return `${hh}:${mm}:${ss}`;
    } catch (_) {
      return null;
    }
  };

  const getEventNowMs = (ev) => {
    try {
      if (ev && typeof ev.now === 'function') {
        const n = ev.now();
        if (typeof n === 'number' && Number.isFinite(n) && n > 0) return n;
      }
    } catch (_) {}
    return Date.now();
  };

  const getRawEvents = () => {
    const ev = window.G?.Event;
    let rawList = [];
    if (ev) {
      try {
        if (typeof ev.list === 'function') {
          const l = ev.list();
          if (Array.isArray(l) && l.length) rawList = l;
        }
      } catch (_) {}
      if (!rawList.length) {
        try {
          if (typeof ev.live === 'function') {
            const lv = ev.live();
            if (lv) rawList = Array.isArray(lv) ? lv : [lv];
          }
        } catch (_) {}
      }
    }
    return rawList.filter((e) => e && typeof e === 'object');
  };

  const getSortedEvents = () => {
    const ev = window.G?.Event;
    const kindsMap = window.G?.EV_KINDS || {};
    const nowMs = getEventNowMs(ev);
    const candidates = [];

    getRawEvents().forEach((e, idx) => {
      const kindKey = String(e.kind || e.type || e.id || `ev#${idx}`);
      const kindMeta = kindsMap[kindKey] || {};
      const name = String(kindMeta.name || e.name || kindKey);

      const hasStart = typeof e.start === 'number' && Number.isFinite(e.start) && e.start > 0;
      const startClock = hasStart ? fmtClockTs(e.start) : null;
      const diffStartMs = hasStart ? (e.start - nowMs) : null;

      let timeLabel = '-';
      let sortMetric = Number.MAX_SAFE_INTEGER;

      if (hasStart) {
        if (diffStartMs > 0) {
          timeLabel = `${startClock} (${fmtDurationMs(diffStartMs)})`;
          sortMetric = diffStartMs;
        } else {
          let remActiveMs = null;
          if (typeof e.until === 'number' && Number.isFinite(e.until) && e.until > nowMs) {
            remActiveMs = e.until - nowMs;
          } else {
            try {
              if (ev && typeof ev.left === 'function') {
                const lft = ev.left(e);
                if (typeof lft === 'number' && Number.isFinite(lft) && lft > 0) remActiveMs = lft;
              }
            } catch (_) {}
          }
          timeLabel = remActiveMs !== null
            ? `Mulai ${startClock} · Sisa ${fmtDurationMs(remActiveMs)}`
            : `Mulai ${startClock}`;
          sortMetric = Math.abs(diffStartMs);
        }
      } else {
        try {
          if (ev && typeof ev.toStart === 'function') {
            const ts = ev.toStart(e);
            if (typeof ts === 'number' && Number.isFinite(ts) && ts >= 0) {
              timeLabel = fmtDurationMs(ts);
              sortMetric = ts;
            }
          }
        } catch (_) {}
      }

      candidates.push({
        idx,
        id: e.id ?? null,
        kind: kindKey,
        name,
        area: e.area ?? null,
        x: typeof e.x === 'number' ? e.x : null,
        y: typeof e.y === 'number' ? e.y : null,
        time: timeLabel,
        sortMetric,
        raw: e
      });
    });

    candidates.sort((a, b) => a.sortMetric - b.sortMetric);
    return candidates;
  };

  const getEventLines = () => {
    const sorted = getSortedEvents();
    if (!sorted.length) {
      return [{ name: 'Event Terdekat', time: '-' }];
    }
    return [{ name: sorted[0].name, time: sorted[0].time }];
  };

  const getMapList = () => {
    const g = window.G || {};
    const src = g.AREAS || g.MAPS || g.Map || g.Areas || g.World?.areas || g.S?.areas || [];
    if (!Array.isArray(src)) return [];
    return src
      .map((item, idx) => {
        const meta =
          item && typeof item.name === 'object' && item.name !== null
            ? item.name
            : item && typeof item.id === 'object' && item.id !== null
            ? item.id
            : item || {};
        const id = String(meta.id ?? item?.id ?? '').trim();
        const name = String(typeof meta.name === 'string' ? meta.name : (meta.short || item?.short || id));
        const lvl = Number(meta.lvl ?? item?.lvl ?? 1);
        const cost = Number(meta.cost ?? item?.cost ?? 0);
        return {
          idx: typeof meta.idx === 'number' ? meta.idx : idx,
          id,
          name,
          lvl: Number.isFinite(lvl) ? lvl : 1,
          cost: Number.isFinite(cost) ? cost : 0
        };
      })
      .filter((m) => Boolean(m.id));
  };

  const teleportToMap = async (selector) => {
    const w = window.G?.World;
    if (!w) {
      lastTpStatus = 'World belum siap';
      log('[TP-MAP] G.World tidak tersedia.');
      renderUi(true);
      return false;
    }

    const maps = getMapList();
    let target = null;

    if (typeof selector === 'number') {
      target = maps.find((m) => m.idx === selector) || maps[selector] || null;
    } else if (typeof selector === 'string' && selector.trim()) {
      const q = selector.trim().toLowerCase();
      target =
        maps.find((m) => m.id.toLowerCase() === q) ||
        maps.find((m) => m.name.toLowerCase() === q) ||
        maps.find((m) => m.name.toLowerCase().includes(q) || m.id.toLowerCase().includes(q)) ||
        { id: selector.trim(), name: selector.trim(), lvl: 1, cost: 0 };
    }

    if (!target || !target.id) {
      lastTpStatus = 'Map tidak dipilih';
      log('[TP-MAP] Target map tidak valid:', selector);
      renderUi(true);
      return false;
    }

    stopTap();
    lastPhase = 'TP_MAP';

    try {
      if (typeof w.enterArea === 'function') {
        w.enterArea(target.id);
        await sleep(90);
      } else if (window.G?.S) {
        window.G.S.area = target.id;
      }

      if (typeof w.safe === 'function') {
        try { w.safe(); } catch (_) {}
      }
      if (typeof w.updateCam === 'function') {
        try { w.updateCam(0, true); } catch (_) {}
      }
      if (window.G?.Net) {
        window.G.Net.lastPos = null;
        window.G.Net.sendT = 0;
      }

      stat.tpCount++;
      selectedMapId = target.id;
      lastTpStatus = `${target.name} (${target.id})`;
      log(`[TP-MAP] Pindah ke ${target.name} [${target.id}]`);
      renderUi(true);
      return true;
    } catch (err) {
      lastTpStatus = `Gagal TP: ${err?.message || err}`;
      log('[TP-MAP] Gagal teleport:', err);
      renderUi(true);
      return false;
    }
  };

  const teleportToEvent = async (selector = 0) => {
    const w = window.G?.World;
    if (!w) {
      lastTpStatus = 'World belum siap';
      log('[TP] G.World tidak tersedia.');
      return false;
    }

    const sorted = getSortedEvents();
    if (!sorted.length) {
      lastTpStatus = 'Tidak ada event';
      log('[TP] Tidak ada event ditemukan.');
      return false;
    }

    let target = sorted[0];
    if (typeof selector === 'number') {
      const found = sorted.find((x) => x.idx === selector) || sorted[selector];
      if (found) target = found;
    } else if (typeof selector === 'string' && selector.trim()) {
      const q = selector.trim().toLowerCase();
      const found = sorted.find((x) =>
        String(x.id || '').toLowerCase() === q ||
        String(x.kind || '').toLowerCase().includes(q) ||
        String(x.name || '').toLowerCase().includes(q) ||
        String(x.area || '').toLowerCase() === q
      );
      if (found) target = found;
    }

    const areaId = target.area || window.G?.S?.area || w.aid;
    const px = typeof target.x === 'number' && Number.isFinite(target.x) ? target.x : null;
    const py = typeof target.y === 'number' && Number.isFinite(target.y) ? target.y : null;

    if (!areaId) {
      lastTpStatus = 'Area event kosong';
      log('[TP] Area event tidak ditemukan:', target);
      return false;
    }

    stopTap();
    lastPhase = 'TP_EVENT';

    try {
      if (w.aid !== areaId || window.G?.S?.area !== areaId) {
        if (typeof w.enterArea === 'function') {
          w.enterArea(areaId);
          await sleep(90);
        } else {
          window.G.S.area = areaId;
        }
      }

      if (px !== null && py !== null && typeof w.placeSafe === 'function') {
        w.placeSafe(px, py);
      } else if (px !== null && py !== null && w.player) {
        w.player.x = px;
        w.player.y = py;
        if (typeof w.savePos === 'function') w.savePos();
        if (typeof w.updateCam === 'function') w.updateCam(0, true);
        if (window.G?.Net) {
          window.G.Net.lastPos = null;
          window.G.Net.sendT = 0;
        }
      }

      if (typeof w.updateCam === 'function') w.updateCam(0, true);
      stat.tpCount++;
      lastTpStatus = `${areaId}${px !== null && py !== null ? ` (${px},${py})` : ''}`;
      log(`[TP] Pindah ke ${target.name} -> area=${areaId}, x=${px}, y=${py}`);
      renderUi(true);
      return true;
    } catch (err) {
      lastTpStatus = `Gagal TP: ${err?.message || err}`;
      log('[TP] Gagal teleport:', err);
      renderUi(true);
      return false;
    }
  };

  const logEventChanges = (lines) => {
    const sig = JSON.stringify(lines);
    if (sig !== lastEventSig) {
      lastEventSig = sig;
      log('EVENT START TERDEKAT:', lines.map((x) => `${x.name} > ${x.time}`));
    }
  };

  const setNativeAuto = (enable, force = false) => {
    const f = getFishing();
    if (!f) return false;
    try {
      if (enable) {
        if (force || !f.auto) {
          if (typeof f.setAuto === 'function') f.setAuto(true);
          else f.auto = true;
          if (!force && typeof f.resumeAuto === 'function') {
            try { f.resumeAuto(); } catch (_) {}
          }
        }
        if (typeof f.keepAuto === 'function') {
          try { f.keepAuto(); } catch (_) {}
        }
      } else {
        if (force || f.auto) {
          if (typeof f.setAuto === 'function') f.setAuto(false);
          else f.auto = false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  };

  const stopTap = () => {
    if (tapId) { clearInterval(tapId); tapId = null; }
  };

  const isReelPhase = () => {
    const f = getFishing();
    const fState = String(f?.state ?? '').toLowerCase();
    return fState === 'reel' || fState === 'tap';
  };

  const startTap = (forceRestart = false) => {
    if (paused || manualPause || stopped) return;
    if (tapId && !forceRestart) return;
    stopTap();
    const intervalMs = Math.max(1, Number(CFG.biteDelayMs) || 1);
    tapId = setInterval(() => {
      if (stopped || paused || manualPause) return stopTap();
      const f = getFishing();
      if (!isReelPhase()) return stopTap();

      if (typeof f?.tap === 'function') {
        try { f.tap(); } catch (_) {}
      }
    }, intervalMs);
  };

  const applyManualCfgMs = (key, rawVal, minVal = 0, maxVal = 10000) => {
    if (!(key in CFG)) return false;
    const num = Number(rawVal);
    if (!Number.isFinite(num) || num < minVal) return false;
    const cleanVal = Math.min(maxVal, Math.max(minVal, Math.round(num)));
    CFG[key] = cleanVal;

    if (key === 'biteDelayMs' && isReelPhase()) {
      startTap(true);
    }

    log('CFG', key, '->', CFG[key]);
    return true;
  };

  const getRarityStat = (rar) => {
    const key = String(rar || '?').trim() || '?';
    if (!byRarity[key]) byRarity[key] = { total: 0, ok: 0, fishno: 0, timeout: 0 };
    return byRarity[key];
  };

  const resolveRarityName = (rarIdx, isSss = false) => {
    if (isSss) return 'SSS+ Secret';
    if (typeof rarIdx === 'number' && !Number.isNaN(rarIdx)) {
      const entry = window.G?.RARITY?.[rarIdx];
      if (entry?.name) return String(entry.name);
      if (entry?.id) return String(entry.id);
      return `Tier#${rarIdx}`;
    }
    if (typeof rarIdx === 'string' && rarIdx.trim()) {
      const num = Number(rarIdx);
      if (!Number.isNaN(num) && window.G?.RARITY?.[num]?.name) {
        return String(window.G.RARITY[num].name);
      }
      return rarIdx.trim();
    }
    return '?';
  };

  const extractCatchMeta = (c) => {
    const id = String(c?.id || c?.fishId || c?.key || '?');
    const fishDef = id !== '?' ? window.G?.FISH?.[id] : null;

    let name = fishDef?.name || c?.name || c?.title || id;
    if (id !== '?' && typeof window.G?.fishN === 'function') {
      try {
        const fn = window.G.fishN(id, c?.mut);
        if (typeof fn === 'string' && fn.trim()) name = fn.trim();
      } catch (_) {}
    }

    const rarIdx = fishDef?.r ?? c?.r ?? c?.rarity ?? null;
    const isSss = Boolean(fishDef?.sss || c?.sss);
    const rarity = resolveRarityName(rarIdx, isSss);

    return { id, name: String(name), rarity, rarIdx };
  };

  const clampUiPos = () => {
    if (!uiEl) return;
    const rect = uiEl.getBoundingClientRect();
    const w = rect.width || 276;
    const h = rect.height || 80;
    const maxL = Math.max(6, window.innerWidth - w - 6);
    const maxT = Math.max(6, window.innerHeight - h - 6);
    if (uiPos.left === null) {
      uiPos.left = Math.max(6, Math.round((window.innerWidth - w) * 0.5));
    }
    uiPos.left = Math.min(maxL, Math.max(6, uiPos.left));
    uiPos.top = Math.min(maxT, Math.max(6, uiPos.top));
    uiEl.style.left = `${Math.round(uiPos.left)}px`;
    uiEl.style.top = `${Math.round(uiPos.top)}px`;
    uiEl.style.right = 'auto';
  };

  const attachDrag = (handle) => {
    if (!handle || !uiEl) return;
    let dragging = false;
    let moved = false;
    let startX = 0;
    let startY = 0;
    let origL = 0;
    let origT = 0;

    handle.addEventListener('pointerdown', (ev) => {
      if (ev.target.closest('button, input, select')) return;
      dragging = true;
      moved = false;
      startX = ev.clientX;
      startY = ev.clientY;
      const r = uiEl.getBoundingClientRect();
      origL = r.left;
      origT = r.top;
      try { handle.setPointerCapture(ev.pointerId); } catch (_) {}
      ev.stopPropagation();
    });

    handle.addEventListener('pointermove', (ev) => {
      if (!dragging) return;
      const dx = ev.clientX - startX;
      const dy = ev.clientY - startY;
      if (Math.abs(dx) > 3 || Math.abs(dy) > 3) moved = true;
      uiPos.left = origL + dx;
      uiPos.top = origT + dy;
      clampUiPos();
      ev.stopPropagation();
    });

    const endDrag = (ev) => {
      if (!dragging) return;
      dragging = false;
      try { handle.releasePointerCapture(ev.pointerId); } catch (_) {}
      if (moved) clampUiPos();
      ev.stopPropagation();
    };

    handle.addEventListener('pointerup', endDrag);
    handle.addEventListener('pointercancel', endDrag);
  };

  const removeUi = () => {
    if (uiEl && uiEl.parentNode) uiEl.parentNode.removeChild(uiEl);
    uiEl = null;
  };

  const renderUi = (force = false, now = performance.now()) => {
    if (!CFG.showUi || stopped) return removeUi();
    if (!force && uiEl && uiEl.contains(document.activeElement) && /^(INPUT|SELECT)$/.test(document.activeElement.tagName)) {
      return;
    }
    if (!force && now - lastUiRender < 250) return;
    lastUiRender = now;

    if (!uiEl || !uiEl.isConnected) {
      uiEl = document.createElement('div');
      uiEl.id = 'kund1-mini-ui';
      Object.assign(uiEl.style, {
        position: 'fixed',
        top: `${uiPos.top}px`,
        left: uiPos.left !== null ? `${uiPos.left}px` : '50%',
        zIndex: '2147483647',
        background: 'linear-gradient(180deg, rgba(16, 11, 11, 0.97) 0%, rgba(10, 7, 7, 0.98) 100%)',
        color: '#f5f2f2',
        border: '1.3px solid rgba(255, 36, 36, 0.88)',
        borderRadius: '14px',
        padding: '9px 10px',
        fontFamily: 'system-ui, -apple-system, Segoe UI, Roboto, sans-serif',
        fontSize: '11.5px',
        lineHeight: '1.3',
        boxShadow: '0 0 14px rgba(255, 25, 25, 0.4), inset 0 0 8px rgba(255, 25, 25, 0.12)',
        width: 'min(296px, calc(100vw - 20px))',
        pointerEvents: 'auto',
        userSelect: 'none'
      });
      document.body.appendChild(uiEl);
    }

    const f = getFishing();
    const fishState = f?.state ?? '-';
    const nativeAutoFlag = Boolean(f?.auto);
    const wsState = window.G?.Net?.ws?.readyState ?? '-';
    const reasonText = manualPause ? 'manual_pause' : (lastReason || lastPhase || '-');
    const stateLabel = manualPause ? 'PAUSED' : paused ? 'PAUSE' : waiting ? 'SYNC' : 'RUNNING';
    const runtimeStr = fmtRuntime(now - runStartMs);
    const autoEnabled = !manualPause;

    const currentArea = window.G?.World?.aid || window.G?.S?.area || '-';
    const mapList = getMapList();
    if (!selectedMapId && mapList.length) {
      selectedMapId = mapList.some((m) => m.id === currentArea) ? currentArea : mapList[0].id;
    }
    const mapOptionsHtml = mapList
      .map((m) => `<option value="${m.id}" ${m.id === selectedMapId ? 'selected' : ''}>${m.name} (Lv.${m.lvl})</option>`)
      .join('');

    const totalCatch = stat.ok;
    const totalMis = stat.fishno + stat.timeout;

    const rarRows = Object.entries(byRarity).map(
      ([k, v]) => {
        const rCatch = v.ok;
        const rMis = v.fishno + v.timeout;
        return `<div style="display:flex;justify-content:space-between;gap:6px;padding:1.5px 0;"><span>${k}</span><span><b style="color:#7ef29d;">Catch ${rCatch}</b> / <b style="color:#ff6b6b;">Mis ${rMis}</b></span></div>`;
      }
    ).join('');

    const eventLines = getEventLines();
    logEventChanges(eventLines);
    const nearestEvent = eventLines[0];
    const eventHtml = `<div style="display:flex;align-items:center;justify-content:space-between;gap:6px;padding:1px 0;font-size:10.5px;color:#f5ecec;">
      <span style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;" title="${nearestEvent.name} > ${nearestEvent.time}">${nearestEvent.name} &gt; <b style="color:#ffd166;">${nearestEvent.time}</b></span>
      <button data-act="tpNearest" style="flex-shrink:0;background:linear-gradient(180deg, #b81414 0%, #7d0909 100%);color:#fff;border:1px solid #ff3b3b;border-radius:6px;padding:2px 7px;font-size:10px;font-weight:700;cursor:pointer;">TP Event</button>
    </div>`;

    const hookSvg = `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12a4 4 0 0 1-8 0v-2"/><path d="M12 6l3-3"/><path d="M12 6l-3-3"/></svg>`;
    const pulseSvg = `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="2 12 6.5 12 9 5 13.5 19 16.5 12 22 12"/></svg>`;
    const pinSvg = `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s7-6.2 7-12a7 7 0 1 0-14 0c0 5.8 7 12 7 12z"/><circle cx="12" cy="10" r="2.5"/></svg>`;
    const gamepadSvg = `<svg width="13" height="13" viewBox="0 0 24 24" fill="currentColor"><path d="M6 7h12a5 5 0 0 1 5 5v2a4 4 0 0 1-7.4 2.1L13.5 14h-3l-2.1 2.1A4 4 0 0 1 1 14v-2a5 5 0 0 1 5-5zm2 3v2H6v2h2v2h2v-2h2v-2h-2v-2H8zm8.5 1a1.25 1.25 0 1 0 0 2.5 1.25 1.25 0 0 0 0-2.5zm2-2a1.25 1.25 0 1 0 0 2.5 1.25 1.25 0 0 0 0-2.5z"/></svg>`;
    const shieldSvg = `<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor"><path d="M12 2 4 5.5v6.2c0 5.2 3.4 9.9 8 11.3 4.6-1.4 8-6.1 8-11.3V5.5L12 2z"/></svg>`;

    if (minimized) {
      uiEl.innerHTML = `
        <div data-drag="1" style="display:flex;align-items:center;gap:6px;cursor:grab;touch-action:none;">
          <span style="font-weight:800;font-size:12px;color:#fff;">#KUND1 - <span style="color:#ff2626;">BETA</span></span>
          <span style="font-size:10px;color:#ff8585;font-weight:700;">${stateLabel}</span>
          <button data-act="toggleMin" style="margin-left:auto;width:22px;height:22px;border-radius:6px;background:#1c1111;color:#fff;border:1.2px solid #ff2626;font-size:13px;line-height:1;cursor:pointer;">+</button>
        </div>
      `;
    } else {
      const mainTabContent = `
        <div style="border:1.1px solid rgba(255, 36, 36, 0.85);border-radius:11px;padding:8px 9px;background:rgba(16, 8, 8, 0.72);box-shadow:inset 0 0 8px rgba(255, 25, 25, 0.1);">
          <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:8px;">
            <div style="display:flex;align-items:center;gap:6px;color:#ff2626;font-weight:700;font-size:12px;">
              ${hookSvg}
              <span style="color:#f5f0f0;">Auto Fhising</span>
            </div>
            <button data-act="togglePause" style="position:relative;width:36px;height:19px;border-radius:999px;border:1px solid ${autoEnabled ? '#ff3838' : '#5e3434'};background:${autoEnabled ? '#2d0c0c' : '#261a1a'};cursor:pointer;padding:0;transition:all 0.15s;">
              <span style="position:absolute;top:1.5px;${autoEnabled ? 'left:18px;' : 'left:2px;'}width:14px;height:14px;border-radius:50%;background:${autoEnabled ? '#ff2424' : '#9c7878'};box-shadow:${autoEnabled ? '0 0 6px rgba(255,36,36,0.85)' : 'none'};transition:all 0.15s;"></span>
            </button>
          </div>

          <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:6px;">
            <span style="color:#e9e2e2;font-size:11px;min-width:72px;">Mode :</span>
            <select id="kund1-mode-select" style="flex:1;max-width:118px;background:#160c0c;color:#f5f0f0;border:1px solid rgba(255,45,45,0.65);border-radius:6px;padding:3px 6px;font-size:11px;font-weight:600;outline:none;">
              <option value="AKTIF" ${!manualPause ? 'selected' : ''}>AKTIF</option>
              <option value="PAUSE" ${manualPause ? 'selected' : ''}>PAUSE</option>
            </select>
          </div>

          <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:6px;">
            <span style="color:#e9e2e2;font-size:11px;min-width:72px;">Bite Delay :</span>
            <input id="kund1-bitedelay-input" type="number" min="0" max="5000" step="1" value="${CFG.biteDelayMs}" style="width:82px;background:#160c0c;color:#f5f0f0;border:1px solid rgba(255,45,45,0.65);border-radius:6px;padding:3px 6px;font-size:11px;outline:none;" />
            <button data-act="setBiteDelay" style="background:linear-gradient(180deg, #b81414 0%, #7d0909 100%);color:#fff;border:1px solid #ff3b3b;border-radius:6px;padding:3px 9px;font-size:10.5px;font-weight:700;cursor:pointer;">Set</button>
          </div>

          <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:6px;">
            <span style="color:#e9e2e2;font-size:11px;min-width:72px;">Cast Delay :</span>
            <input id="kund1-cast-input" type="number" min="0" max="10000" step="1" value="${CFG.castDelayMs}" style="width:82px;background:#160c0c;color:#f5f0f0;border:1px solid rgba(255,45,45,0.65);border-radius:6px;padding:3px 6px;font-size:11px;outline:none;" />
            <button data-act="setCast" style="background:linear-gradient(180deg, #b81414 0%, #7d0909 100%);color:#fff;border:1px solid #ff3b3b;border-radius:6px;padding:3px 9px;font-size:10.5px;font-weight:700;cursor:pointer;">Set</button>
          </div>

          <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:6px;">
            <span style="color:#e9e2e2;font-size:11px;min-width:72px;">Cast Speed :</span>
            <input id="kund1-castspeed-input" type="number" min="0.5" max="10" step="0.1" value="${CFG.castSpeedMul}" style="width:82px;background:#160c0c;color:#f5f0f0;border:1px solid rgba(255,45,45,0.65);border-radius:6px;padding:3px 6px;font-size:11px;outline:none;" />
            <button data-act="setCastSpeed" style="background:linear-gradient(180deg, #b81414 0%, #7d0909 100%);color:#fff;border:1px solid #ff3b3b;border-radius:6px;padding:3px 9px;font-size:10.5px;font-weight:700;cursor:pointer;">Set</button>
          </div>

          <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:8px;">
            <span style="color:#e9e2e2;font-size:11px;min-width:72px;">Wait Sec :</span>
            <input id="kund1-fixedwait-input" type="number" min="0.5" max="45" step="0.5" value="${CFG.fixedWaitSec}" style="width:82px;background:#160c0c;color:#f5f0f0;border:1px solid rgba(255,45,45,0.65);border-radius:6px;padding:3px 6px;font-size:11px;outline:none;" />
            <button data-act="setFixedWait" style="background:linear-gradient(180deg, #b81414 0%, #7d0909 100%);color:#fff;border:1px solid #ff3b3b;border-radius:6px;padding:3px 9px;font-size:10.5px;font-weight:700;cursor:pointer;">Set</button>
          </div>

          <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px;">
            <button data-act="nativeAutoToggle" style="display:flex;align-items:center;justify-content:center;gap:4px;background:#150b0b;color:#f5f0f0;border:1.1px solid rgba(255,36,36,0.85);border-radius:7px;padding:4.5px 5px;font-size:10px;font-weight:600;cursor:pointer;white-space:nowrap;">
              <span style="color:#ff2626;display:flex;">${gamepadSvg}</span>
              <span>Auto Game : <b style="color:${CFG.nativeAuto ? '#ff2b2b' : '#9c8686'};">${CFG.nativeAuto ? 'ON' : 'OFF'}</b></span>
            </button>
            <button data-act="keepAutoToggle" style="display:flex;align-items:center;justify-content:center;gap:4px;background:#150b0b;color:#f5f0f0;border:1.1px solid rgba(255,36,36,0.85);border-radius:7px;padding:4.5px 5px;font-size:10px;font-weight:600;cursor:pointer;white-space:nowrap;">
              <span style="color:#ff2626;display:flex;">${shieldSvg}</span>
              <span>Keep Auto : <b style="color:${CFG.keepNativeAuto ? '#ff2b2b' : '#9c8686'};">${CFG.keepNativeAuto ? 'ON' : 'OFF'}</b></span>
            </button>
          </div>
        </div>
      `;

      const statusTabContent = `
        <div style="border:1.1px solid rgba(255, 36, 36, 0.85);border-radius:11px;padding:6px 9px;margin-bottom:6px;background:rgba(16, 8, 8, 0.78);">
          ${eventHtml}
        </div>
        <div style="border:1.1px solid rgba(255, 36, 36, 0.85);border-radius:11px;padding:7px 9px;margin-bottom:6px;background:rgba(16, 8, 8, 0.78);">
          <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:5px;">
            <span style="font-weight:700;font-size:11px;color:#ff4545;">Live Status</span>
            <span style="font-size:10px;padding:1px 6px;border-radius:999px;border:1px solid rgba(255,50,50,0.6);color:#ff8585;background:#240b0b;">${stateLabel}</span>
          </div>
          <div style="font-size:10.5px;line-height:1.42;color:#eee6e6;">
            <div>Runtime: <b style="color:#ffd166;">${runtimeStr}</b></div>
            <div>State: <b>${fishState}</b> · AUTO: <b>${nativeAutoFlag ? 'TRUE' : 'FALSE'}</b></div>
            <div><b style="color:#7ef29d;">Catch : ${totalCatch}</b> · <b style="color:#ff6b6b;">Mis : ${totalMis}</b></div>
            <div>LVL: <b>${stat.levelClosed}</b> · Tas: <b>${bagText ?? '-'}</b> · WS: <b>${wsState}</b></div>
            <div style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;" title="${reasonText}">Info: <b style="color:#ff9494;">${reasonText}</b></div>
            <div style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;" title="${pendingCatch.name} [${pendingCatch.rarity}]">Ikan: <b style="color:#ffd1d1;">${pendingCatch.name} [${pendingCatch.rarity}]</b></div>
          </div>
        </div>
        <div style="border:1.1px solid rgba(255, 36, 36, 0.75);border-radius:11px;padding:6px 8px;background:rgba(15, 8, 8, 0.72);max-height:76px;overflow-y:auto;font-size:10px;">
          ${rarRows || '<div style="text-align:center;color:#9e8e8e;padding:6px 0;">Belum ada data rarity</div>'}
        </div>
      `;

      const teleportTabContent = `
        <div style="border:1.1px solid rgba(255, 36, 36, 0.85);border-radius:11px;padding:8px 9px;background:rgba(16, 8, 8, 0.76);box-shadow:inset 0 0 8px rgba(255, 25, 25, 0.1);">
          <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:7px;">
            <span style="font-weight:700;font-size:11.5px;color:#ff4545;">Teleport Map</span>
            <span style="font-size:10px;color:#ffd166;">Area: <b>${currentArea}</b></span>
          </div>

          <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:8px;">
            <select id="kund1-map-select" style="flex:1;min-width:0;background:#160c0c;color:#f5f0f0;border:1px solid rgba(255,45,45,0.65);border-radius:6px;padding:4px 6px;font-size:11px;font-weight:600;outline:none;">
              ${mapOptionsHtml || `<option value="${currentArea}">${currentArea}</option>`}
            </select>
            <button data-act="tpMap" style="flex-shrink:0;background:linear-gradient(180deg, #b81414 0%, #7d0909 100%);color:#fff;border:1px solid #ff3b3b;border-radius:6px;padding:4px 10px;font-size:10.5px;font-weight:700;cursor:pointer;">TP Map</button>
          </div>

          <div style="font-size:10.5px;line-height:1.45;color:#e9e2e2;border-top:1px solid rgba(255,40,40,0.28);padding-top:6px;">
            <div>Total TP : <b>${stat.tpCount}x</b></div>
            <div style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;" title="${lastTpStatus || '-'}">Status : <b style="color:#9be7ff;">${lastTpStatus || '-'}</b></div>
          </div>
        </div>
      `;

      uiEl.innerHTML = `
        <div data-drag="1" style="display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:7px;cursor:grab;touch-action:none;">
          <div style="font-weight:800;font-size:13.5px;color:#ffffff;">
            #KUND1 - <span style="color:#ff2626;">BETA</span>
          </div>
          <div style="display:flex;align-items:center;gap:5px;">
            <button data-act="toggleMin" title="Minimize" style="width:24px;height:22px;border-radius:6px;background:#190e0e;color:#fff;border:1.2px solid #ff2626;font-size:13px;font-weight:700;line-height:1;cursor:pointer;display:flex;align-items:center;justify-content:center;">–</button>
            <button data-act="stop" title="Tutup" style="width:24px;height:22px;border-radius:6px;background:#240c0c;color:#ff2b2b;border:1.2px solid #ff2626;font-size:13px;font-weight:700;line-height:1;cursor:pointer;display:flex;align-items:center;justify-content:center;">✕</button>
          </div>
        </div>

        <div style="display:grid;grid-template-columns:1fr 1fr 1fr;gap:5px;margin-bottom:7px;">
          <button data-tab="main" style="display:flex;align-items:center;justify-content:center;gap:4px;padding:5px 4px;border-radius:8px;font-size:10.5px;font-weight:700;cursor:pointer;transition:all 0.15s;white-space:nowrap;${
            activeTab === 'main'
              ? 'background:rgba(165, 16, 16, 0.34);color:#ffffff;border:1.2px solid #ff2b2b;box-shadow:0 0 9px rgba(255,35,35,0.3);'
              : 'background:#140b0b;color:#b5aaaa;border:1px solid rgba(255,40,40,0.35);'
          }">
            <span style="color:${activeTab === 'main' ? '#ffffff' : '#ff2b2b'};display:flex;">${hookSvg}</span>
            <span>Main</span>
          </button>

          <button data-tab="live status" style="display:flex;align-items:center;justify-content:center;gap:4px;padding:5px 4px;border-radius:8px;font-size:10.5px;font-weight:700;cursor:pointer;transition:all 0.15s;white-space:nowrap;${
            activeTab === 'live status'
              ? 'background:rgba(165, 16, 16, 0.34);color:#ffffff;border:1.2px solid #ff2b2b;box-shadow:0 0 9px rgba(255,35,35,0.3);'
              : 'background:#140b0b;color:#b5aaaa;border:1px solid rgba(255,40,40,0.35);'
          }">
            <span style="color:${activeTab === 'live status' ? '#ffffff' : '#b5aaaa'};display:flex;">${pulseSvg}</span>
            <span>Status</span>
          </button>

          <button data-tab="teleport" style="display:flex;align-items:center;justify-content:center;gap:4px;padding:5px 4px;border-radius:8px;font-size:10.5px;font-weight:700;cursor:pointer;transition:all 0.15s;white-space:nowrap;${
            activeTab === 'teleport'
              ? 'background:rgba(165, 16, 16, 0.34);color:#ffffff;border:1.2px solid #ff2b2b;box-shadow:0 0 9px rgba(255,35,35,0.3);'
              : 'background:#140b0b;color:#b5aaaa;border:1px solid rgba(255,40,40,0.35);'
          }">
            <span style="color:${activeTab === 'teleport' ? '#ffffff' : '#ff2b2b'};display:flex;">${pinSvg}</span>
            <span>Teleport</span>
          </button>
        </div>

        ${activeTab === 'main' ? mainTabContent : activeTab === 'teleport' ? teleportTabContent : statusTabContent}
      `;
    }

    clampUiPos();
    attachDrag(uiEl.querySelector('[data-drag="1"]'));

    const mapSel = uiEl.querySelector('#kund1-map-select');
    if (mapSel) {
      mapSel.onchange = (ev) => {
        ev.stopPropagation();
        selectedMapId = mapSel.value;
      };
    }

    const modeSel = uiEl.querySelector('#kund1-mode-select');
    if (modeSel) {
      modeSel.onchange = (ev) => {
        ev.stopPropagation();
        const wantPause = modeSel.value === 'PAUSE';
        manualPause = wantPause;
        if (manualPause) {
          stopTap();
          if (CFG.nativeAuto) setNativeAuto(false, true);
        } else if (CFG.nativeAuto) {
          setNativeAuto(true, true);
        }
        log(manualPause ? 'Mode -> PAUSE' : 'Mode -> AKTIF');
        renderUi(true);
      };
    }

    const bindEnterInput = (selector, onApply) => {
      const inp = uiEl.querySelector(selector);
      if (!inp) return;
      inp.onkeydown = (ev) => {
        ev.stopPropagation();
        if (ev.key === 'Enter') {
          ev.preventDefault();
          if (onApply(inp.value)) {
            inp.blur();
            renderUi(true);
          }
        }
      };
    };

    bindEnterInput('#kund1-bitedelay-input', (v) => applyManualCfgMs('biteDelayMs', v, 0, 5000));
    bindEnterInput('#kund1-cast-input', (v) => applyManualCfgMs('castDelayMs', v, 0, 10000));
    bindEnterInput('#kund1-castspeed-input', (v) => applyCastSpeedMul(v, 0.5, 10));
    bindEnterInput('#kund1-fixedwait-input', (v) => applyFixedWaitSec(v, 0.5, 45));

    uiEl.onclick = (ev) => {
      const tabBtn = ev.target?.closest('button[data-tab]');
      if (tabBtn) {
        ev.stopPropagation();
        activeTab = tabBtn.getAttribute('data-tab') || 'main';
        renderUi(true);
        return;
      }

      const actBtn = ev.target?.closest('button[data-act]');
      if (!actBtn) return;
      ev.stopPropagation();
      const act = actBtn.getAttribute('data-act');

      if (act === 'toggleMin') {
        minimized = !minimized;
        renderUi(true);
      } else if (act === 'tpNearest') {
        teleportToEvent(0);
      } else if (act === 'tpMap') {
        const sel = uiEl.querySelector('#kund1-map-select');
        const targetId = sel?.value || selectedMapId;
        if (targetId) teleportToMap(targetId);
      } else if (act === 'togglePause') {
        manualPause = !manualPause;
        if (manualPause) {
          stopTap();
          if (CFG.nativeAuto) setNativeAuto(false, true);
        } else if (CFG.nativeAuto) {
          setNativeAuto(true, true);
        }
        log(manualPause ? 'Manual pause.' : 'Manual resume.');
        renderUi(true);
      } else if (act === 'setBiteDelay') {
        const inp = uiEl.querySelector('#kund1-bitedelay-input');
        if (inp && applyManualCfgMs('biteDelayMs', inp.value, 0, 5000)) {
          inp.blur();
          renderUi(true);
        }
      } else if (act === 'setCast') {
        const inp = uiEl.querySelector('#kund1-cast-input');
        if (inp && applyManualCfgMs('castDelayMs', inp.value, 0, 10000)) {
          inp.blur();
          renderUi(true);
        }
      } else if (act === 'setCastSpeed') {
        const inp = uiEl.querySelector('#kund1-castspeed-input');
        if (inp && applyCastSpeedMul(inp.value, 0.5, 10)) {
          inp.blur();
          renderUi(true);
        }
      } else if (act === 'setFixedWait') {
        const inp = uiEl.querySelector('#kund1-fixedwait-input');
        if (inp && applyFixedWaitSec(inp.value, 0.5, 45)) {
          inp.blur();
          renderUi(true);
        }
      } else if (act === 'nativeAutoToggle') {
        CFG.nativeAuto = !CFG.nativeAuto;
        setNativeAuto(CFG.nativeAuto && !manualPause, true);
        log('CFG nativeAuto ->', CFG.nativeAuto);
        renderUi(true);
      } else if (act === 'keepAutoToggle') {
        CFG.keepNativeAuto = !CFG.keepNativeAuto;
        log('CFG keepNativeAuto ->', CFG.keepNativeAuto);
        renderUi(true);
      } else if (act === 'stop') {
        window.__consoleCast?.stop();
      }
    };
  };

  const onResize = () => clampUiPos();
  window.addEventListener('resize', onResize);
  undos.push(() => window.removeEventListener('resize', onResize));

  const requestWake = async () => {
    if (!CFG.keepWakeLock || wakeLock || !navigator.wakeLock?.request) return;
    try {
      wakeLock = await navigator.wakeLock.request('screen');
      wakeLock.addEventListener('release', () => { wakeLock = null; });
      log('WakeLock aktif.');
    } catch (_) {}
  };

  const releaseWake = async () => {
    if (wakeLock) {
      try { await wakeLock.release(); } catch (_) {}
      wakeLock = null;
    }
  };

  const vis = (el, allowHidden = false) => {
    if (!el || !el.isConnected) return false;
    const r = el.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) return false;
    const s = getComputedStyle(el);
    if (s.display === 'none' || s.visibility === 'hidden') return false;
    if (!allowHidden && parseFloat(s.opacity) === 0) return false;
    return true;
  };

  const clickEl = (el, allowHidden = false) => {
    if (!el || !vis(el, allowHidden)) return;
    const r = el.getBoundingClientRect();
    const cx = r.left + r.width * 0.5;
    const cy = r.top + r.height * 0.5;
    if (typeof PointerEvent === 'function') {
      el.dispatchEvent(new PointerEvent('pointerdown', {
        bubbles: true, cancelable: true, composed: true,
        clientX: cx, clientY: cy, button: 0, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 1
      }));
      el.dispatchEvent(new PointerEvent('pointerup', {
        bubbles: true, cancelable: true, composed: true,
        clientX: cx, clientY: cy, button: 0, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 0
      }));
    }
    if (typeof el.click === 'function') {
      el.click();
    } else {
      el.dispatchEvent(new MouseEvent('click', {
        bubbles: true, cancelable: true, composed: true, clientX: cx, clientY: cy, button: 0
      }));
    }
  };

  const resolveWait = (type, now = performance.now()) => {
    if (!waiting) return;
    waiting = false;
    const rStat = getRarityStat(pendingCatch.rarity);
    const label = `${pendingCatch.name} [${pendingCatch.rarity}]`;

    if (type === 'ok') {
      lastOk = now;
      lastPhase = 'OK';
      stat.ok++;
      rStat.ok++;
      log(`OK ${label} (+${CFG.afterOkMs}ms) | Catch=${stat.ok} Mis=${stat.fishno + stat.timeout}`);
    } else if (type === 'fishno') {
      lastNo = now;
      lastPhase = 'FISHNO';
      stat.fishno++;
      rStat.fishno++;
      log(`FISHNO ${label} (+${CFG.afterNoMs}ms) | Catch=${stat.ok} Mis=${stat.fishno + stat.timeout}`);
    } else {
      lastNo = now;
      lastPhase = 'TIMEOUT';
      stat.timeout++;
      rStat.timeout++;
      log(`TIMEOUT ${label} | Catch=${stat.ok} Mis=${stat.fishno + stat.timeout}`);
    }
    renderUi(true, now);
  };

  const hookGame = (now = performance.now()) => {
    hookCastSpeed();
    hookFixedWait();
    const g = window.G?.Game;
    if (g && typeof g.addCatch === 'function' && !g.addCatch.__cc) {
      const orig = g.addCatch.bind(g);
      g.addCatch = function (c, ...a) {
        stat.total++;
        pendingCatch = extractCatchMeta(c);
        getRarityStat(pendingCatch.rarity).total++;
        waiting = true;
        waitStart = performance.now();
        lastPhase = 'WAITING_SERVER';
        log(`Tangkap #${stat.total}: ${pendingCatch.name} [${pendingCatch.rarity}]`);
        const res = orig(c, ...a);
        applyVisualHides(performance.now(), true);
        return res;
      };
      g.addCatch.__cc = true;
      undos.push(() => { g.addCatch = orig; });
    }
    if (g && typeof g.fishNo === 'function' && !g.fishNo.__cc) {
      const orig = g.fishNo.bind(g);
      g.fishNo = function (...a) {
        const r = orig(...a);
        resolveWait('fishno');
        return r;
      };
      g.fishNo.__cc = true;
      undos.push(() => { g.fishNo = orig; });
    }

    if (now - lastWsCheck > 200) {
      lastWsCheck = now;
      const ws = window.G?.Net?.ws;
      if (ws && ws !== hookedWs && ws.readyState <= 1) {
        hookedWs = ws;
        const origMsg = ws.onmessage;
        ws.onmessage = function (ev) {
          try {
            if (typeof ev.data === 'string' && ev.data) {
              const d = JSON.parse(ev.data);
              if (d?.t === 'xp' || d?.t === 'bagsync' || d?.t === 'invs') resolveWait('ok');
              else if (d?.t === 'fishno') resolveWait('fishno');
            }
          } catch (_) {}
          return typeof origMsg === 'function' ? origMsg.call(this, ev) : undefined;
        };
      }
    }
  };

  const syncBag = (now) => {
    if (now - lastBagCheck < 900) return;
    lastBagCheck = now;

    const bagItems = window.G?.S?.bag;
    if (Array.isArray(bagItems)) {
      const n = bagItems.length;
      if (bagCount !== null && n > bagCount) lastSave = now;
      bagCount = n;
      bagText = String(n);
    }

    if (bagElCache && bagElCache.isConnected) {
      const t = (bagElCache.textContent || '').trim();
      const m = t.match(/^(\d+)\s*\/\s*(\d+)$/);
      if (m && t.length <= 10) {
        const n = Number(m[1]);
        if (bagCount !== null && n > bagCount) lastSave = now;
        bagCount = n;
        bagText = `${m[1]}/${m[2]}`;
        return;
      }
      bagElCache = null;
    }

    const els = document.querySelectorAll('span, div, p, b, strong');
    for (let i = 0; i < els.length; i++) {
      const el = els[i];
      if (!el.children.length) {
        const t = (el.textContent || '').trim();
        const m = t.match(/^(\d+)\s*\/\s*(\d+)$/);
        if (m && t.length <= 10) {
          const n = Number(m[1]);
          if (bagCount !== null && n > bagCount) lastSave = now;
          bagCount = n;
          bagText = `${m[1]}/${m[2]}`;
          bagElCache = el;
          return;
        }
      }
    }
  };

  const isSaveActionText = (t) => {
    return /simpan|ambil|klaim|lanjut/i.test(t) && !/toko|jual|kota|pulau|map|peta|upgrade|bantuan|ternak|menu|duduk/i.test(t);
  };

  const getSaveBtn = (now) => {
    if (saveBtnCache && vis(saveBtnCache, true)) {
      const ct = (saveBtnCache.textContent || '').trim();
      if (isSaveActionText(ct)) return saveBtnCache;
    }
    if (now - lastSaveScan < 90) return null;
    lastSaveScan = now;
    const btns = document.querySelectorAll('button, [role="button"], .btn');
    for (let i = 0; i < btns.length; i++) {
      const b = btns[i];
      if (b.id === 'btn-cast' || b.closest?.('#kund1-mini-ui') || !vis(b, true)) continue;
      const t = (b.textContent || '').trim();
      if (!t || t.length > 40) continue;
      if (/^tas$/i.test(t) || /toko|jual|kota|pulau|map|peta|upgrade|bantuan|ternak|menu|duduk/i.test(t)) continue;
      if (isSaveActionText(t)) {
        saveBtnCache = b;
        return b;
      }
    }
    saveBtnCache = null;
    return null;
  };

  const isLevelUpText = (txt) => {
    const clean = (txt || '').replace(/\s+/g, ' ').trim();
    if (!clean || clean.length > 260) return false;
    return /\b(level\s*up|naik\s*level|level\s*baru|new\s*level)\b/i.test(clean);
  };

  const closeLevelUpPopup = (now) => {
    if (!CFG.autoCloseLevelUp || now - lastLevelClose < CFG.levelCloseCooldownMs) return false;

    const candidates = document.querySelectorAll('[role="dialog"], .modal, .popup, .overlay, .toast, [class*="modal"], [class*="popup"], [class*="level"]');
    for (let i = 0; i < candidates.length; i++) {
      const box = candidates[i];
      if (!vis(box)) continue;
      const boxText = (box.textContent || '').trim();
      if (!isLevelUpText(boxText)) continue;

      const btns = box.querySelectorAll('button, [role="button"], .btn, [class*="close"]');
      let fallbackBtn = null;
      for (let j = 0; j < btns.length; j++) {
        const b = btns[j];
        if (b.id === 'btn-cast' || !vis(b)) continue;
        const bt = (b.textContent || '').trim();
        const aria = (b.getAttribute('aria-label') || '').trim();
        const cls = b.className || '';
        const label = `${bt} ${aria} ${cls}`.trim();
        if (isSaveActionText(bt)) continue;

        if (/tutup|close|ok|oke|mengerti|lanjutkan|selesai|×|✕|✖/i.test(label) || /close|dismiss|btn-close/i.test(cls)) {
          lastLevelClose = now;
          stat.levelClosed++;
          lastPhase = 'CLOSE_LEVELUP';
          clickEl(b);
          log(`Tutup popup naik level (#${stat.levelClosed}).`);
          return true;
        }
        if (!fallbackBtn && bt.length > 0 && bt.length <= 20) {
          fallbackBtn = b;
        }
      }

      if (fallbackBtn) {
        lastLevelClose = now;
        stat.levelClosed++;
        lastPhase = 'CLOSE_LEVELUP';
        clickEl(fallbackBtn);
        log(`Konfirmasi popup naik level (#${stat.levelClosed}).`);
        return true;
      }
    }

    return false;
  };

  const blockReason = (now) => {
    if (!CFG.pauseOutside) return null;
    if (CFG.autoSave && getSaveBtn(now)) return null;
    const f = getFishing();
    const fState = String(f?.state ?? '').toLowerCase();
    if (f?.auto || /idle|charge|cast|wait|bite|hook|reel|show/i.test(fState)) return null;

    const btn = document.querySelector('#btn-cast');
    if (!btn || !vis(btn, true)) return 'no_btn';
    const txt = (btn.textContent || '').trim();
    const cls = btn.className || '';
    if (!/lempar|sentak|tap!|tarik|tunggu|menunggu/i.test(txt) && !/\b(tap|alert|reel|cast|wait|charge)\b/i.test(cls)) {
      return `ui:${txt || cls || fState || 'other'}`;
    }
    return null;
  };

  const tick = async () => {
    if (stopped || ticking) return;
    ticking = true;
    try {
      const now = performance.now();
      hookGame(now);
      applyVisualHides(now, false);
      syncBag(now);
      renderUi(false, now);

      if (manualPause) {
        stopTap();
        return;
      }

      if (closeLevelUpPopup(now)) return;
      if (waiting && now - waitStart >= CFG.timeoutMs) resolveWait('timeout', now);

      if (CFG.autoSave) {
        const sb = getSaveBtn(now);
        if (sb) {
          paused = false;
          lastReason = null;
          lastPhase = 'AUTO_SAVE';
          if (now - lastSave > 55) {
            lastSave = now;
            clickEl(sb, true);
          }
          return;
        }
      }

      const br = blockReason(now);
      if (br) {
        if (!paused || lastReason !== br) {
          paused = true;
          lastReason = br;
          lastPhase = br;
          stopTap();
          log('Pause:', br);
        }
        return;
      }
      if (paused) {
        paused = false;
        lastReason = null;
        lastPhase = 'RESUME';
        log('Resume.');
      }

      const f = getFishing();
      const fState = String(f?.state ?? '').toLowerCase();

      if (CFG.nativeAuto && CFG.keepNativeAuto && !waiting && now - lastAutoSync > 150) {
        lastAutoSync = now;
        if (!f?.auto && fState !== 'show') {
          setNativeAuto(true, false);
        }
      }

      if (isReelPhase()) {
        lastPhase = 'REEL_TAP';
        startTap(false);
        return;
      }
      stopTap();

      if (waiting) return;
      if (now - lastOk < CFG.afterOkMs) {
        lastPhase = 'COOLDOWN_OK';
        return;
      }
      if (now - lastNo < CFG.afterNoMs) {
        lastPhase = 'COOLDOWN_NO';
        return;
      }
      if (now - lastSave < CFG.afterSaveMs) {
        lastPhase = 'COOLDOWN_SAVE';
        return;
      }

      if (!CFG.nativeAuto) {
        const biteInterval = Math.max(1, Number(CFG.biteDelayMs) || 1);
        if (fState === 'bite' && typeof f?.hook === 'function') {
          lastPhase = 'SENTAK';
          if (now - lastAlert > biteInterval) {
            lastAlert = now;
            try { f.hook(); } catch (_) {}
          }
          return;
        }

        const btn = document.querySelector('#btn-cast');
        const txt = (btn?.textContent || '').trim();
        const cls = btn?.className || '';
        if (/SENTAK/i.test(txt) || /\balert\b/i.test(cls)) {
          lastPhase = 'SENTAK';
          if (now - lastAlert > biteInterval) {
            lastAlert = now;
            clickEl(btn, true);
          }
        } else if (/LEMPAR/i.test(txt) && !/charge|wait|alert|reel|dim/i.test(cls) && fState !== 'wait' && fState !== 'cast') {
          if (now - lastCast > CFG.castDelayMs) {
            lastCast = now;
            lastPhase = 'LEMPAR';
            clickEl(btn, true);
          }
        } else {
          lastPhase = fState.toUpperCase() || 'WAIT';
        }
      } else {
        lastPhase = fState ? fState.toUpperCase() : (f?.auto ? 'NATIVE_AUTO' : 'IDLE');
      }
    } finally {
      ticking = false;
    }
  };

  const onVisChange = () => {
    if (document.visibilityState === 'visible') requestWake();
  };
  document.addEventListener('visibilitychange', onVisChange);
  undos.push(() => document.removeEventListener('visibilitychange', onVisChange));
  undos.push(() => {
    if (CFG.nativeAuto) setNativeAuto(false, true);
  });
  undos.push(removeVisualHides);
  undos.push(removeUi);

  (async () => {
    hookGame();
    applyVisualHides(performance.now(), true);
    if (CFG.nativeAuto) setNativeAuto(true, true);
    renderUi(true);
    await requestWake();
    log('Aktif di Konsol + UI #1KUND1 - BETA.');
    while (!stopped) {
      await tick();
      await sleep(Math.max(10, Number(CFG.loopMs) || 16));
    }
  })();

  window.__consoleCast = {
    maps: () => getMapList(),
    tpToMap: (sel) => teleportToMap(sel),
    events: () => getSortedEvents().map(({ raw, ...rest }) => rest),
    tpToEvent: (sel = 0) => teleportToEvent(sel),
    status: () => {
      const f = getFishing();
      const ws = window.G?.Net?.ws;
      return {
        running: !stopped,
        paused: paused || manualPause,
        waiting,
        runtime: fmtRuntime(performance.now() - runStartMs),
        lastPhase,
        lastReason,
        nativeAuto: Boolean(f?.auto),
        fishState: f?.state ?? null,
        wsState: ws ? ws.readyState : null,
        bagCount,
        bagText,
        lastCatch: { ...pendingCatch },
        nearestEvent: getEventLines()[0],
        lastTpStatus,
        stat: { ...stat },
        byRarity: JSON.parse(JSON.stringify(byRarity)),
        CFG: { ...CFG }
      };
    },
    set: (k, v) => {
      if (k in CFG) {
        if (k === 'castSpeedMul') {
          applyCastSpeedMul(v, 0.5, 10);
          renderUi(true);
          return;
        }
        if (k === 'fixedWaitSec') {
          applyFixedWaitSec(v, 0.5, 45);
          renderUi(true);
          return;
        }
        CFG[k] = v;
        if (k === 'hideCatchPopup' || k === 'hideReelAnim' || k === 'hideEventBanner') applyVisualHides(performance.now(), true);
        if (k === 'keepWakeLock') v ? requestWake() : releaseWake();
        if (k === 'showUi') v ? renderUi(true) : removeUi();
        if (k === 'nativeAuto') setNativeAuto(Boolean(v) && !manualPause, true);
        if (k === 'biteDelayMs') applyManualCfgMs('biteDelayMs', v, 0, 5000);
        if (k === 'castDelayMs') applyManualCfgMs('castDelayMs', v, 0, 10000);
        if (k === 'afterOkMs') applyManualCfgMs('afterOkMs', v, 0, 10000);
        if (k === 'loopMs') applyManualCfgMs('loopMs', v, 10, 1000);
        log('CFG', k, '->', v);
        renderUi(true);
      }
    },
    stop: async () => {
      stopped = true;
      stopTap();
      if (CFG.nativeAuto) setNativeAuto(false, true);
      removeVisualHides();
      removeUi();
      await releaseWake();
      while (undos.length) { try { undos.pop()(); } catch (_) {} }
      log('Stop.', { stat, byRarity });
    }
  };
})();
