/* VYRO project site: device detection, versions from latest.json, downloads. */
(function () {
  'use strict';

  var REPO_RELEASES = 'https://github.com/TheWiche/vyro/releases';
  var PLATFORMS = {
    android: { name: 'Android', device: 'tu teléfono Android', short: 'Android', ext: 'apk',
      blurb: 'Teléfonos y tablets con Android 7 o superior.' },
    tv: { name: 'Android TV', device: 'tu Android TV', short: 'Android TV', ext: 'apk',
      blurb: 'Android TV, Google TV y Fire TV. Se maneja con el control remoto.' },
    windows: { name: 'Windows', device: 'tu PC con Windows', short: 'Windows', ext: 'exe',
      blurb: 'Windows 10 y 11, 64 bits. Instalador con actualizaciones dentro de la app.' }
  };

  /* ---------- Device detection ---------- */

  function detectPlatform() {
    var ua = navigator.userAgent || '';
    var tv = /Android.*(\bTV\b|BRAVIA|SMART-TV|SmartTV|Chromecast|GoogleTV|AFT[A-Z0-9]+|MiBOX|SHIELD|Philips|AOSP on)|\bFire TV\b|\bCrKey\b/i.test(ua) ||
      /\bAFT[A-Z]+\b/.test(ua);
    if (tv) return 'tv';
    if (/Android/i.test(ua)) return 'android';
    if (/Windows NT/i.test(ua) && !/Windows Phone/i.test(ua)) return 'windows';
    return 'other';
  }

  /** 'arm64-v8a' | 'armeabi-v7a' | 'x86_64' | null when the browser will not say. */
  function detectAbi() {
    var data = navigator.userAgentData;
    if (!data || !data.getHighEntropyValues) return Promise.resolve(null);
    return data.getHighEntropyValues(['architecture', 'bitness']).then(function (v) {
      var arch = (v.architecture || '').toLowerCase();
      var bits = String(v.bitness || '');
      if (arch === 'arm' && bits === '64') return 'arm64-v8a';
      if (arch === 'arm' && bits === '32') return 'armeabi-v7a';
      if (arch === 'x86' && bits === '64') return 'x86_64';
      return null;
    }).catch(function () { return null; });
  }

  /* ---------- Small helpers ---------- */

  function el(tag, attrs) {
    var node = document.createElement(tag);
    attrs = attrs || {};
    Object.keys(attrs).forEach(function (k) {
      if (k === 'text') node.textContent = attrs[k];
      else if (k === 'class') node.className = attrs[k];
      else node.setAttribute(k, attrs[k]);
    });
    for (var i = 2; i < arguments.length; i++) {
      var child = arguments[i];
      if (child == null) continue;
      node.appendChild(typeof child === 'string' ? document.createTextNode(child) : child);
    }
    return node;
  }

  function mb(bytes) { return bytes ? Math.round(bytes / 1048576) + ' MB' : ''; }

  function fmtDate(iso) {
    var d = new Date(iso);
    if (isNaN(d)) return '';
    return d.toLocaleDateString('es', { day: 'numeric', month: 'long', year: 'numeric' });
  }

  /** Release notes (Markdown subset) -> { summary, sections: [{title, items}] }. */
  function parseNotes(md) {
    var out = { summary: '', sections: [] };
    var current = null;
    (md || '').split(/\r?\n/).forEach(function (raw) {
      var line = raw.trim();
      if (!line) return;
      var h = /^#{1,4}\s+(.*)$/.exec(line);
      if (h) {
        var title = h[1].trim();
        if (/descarg|download|changelog/i.test(title)) { current = { skip: true }; return; }
        current = { title: title, items: [] };
        out.sections.push(current);
        return;
      }
      var b = /^[-*]\s+(.*)$/.exec(line);
      if (b) {
        if (current && !current.skip) current.items.push(b[1].replace(/\*\*/g, ''));
        return;
      }
      if (!current && !out.summary) out.summary = line.replace(/\*\*/g, '');
    });
    out.sections = out.sections.filter(function (s) { return s.items.length; });
    return out;
  }

  function notesList(release, limit) {
    var parsed = parseNotes(release.notes);
    var items = [];
    parsed.sections.forEach(function (s) { s.items.forEach(function (t) { items.push(t); }); });
    return { summary: parsed.summary, items: items, limit: limit };
  }

  function pickAsset(channel, platform, abi) {
    var assets = channel.assets || [];
    if (!assets.length) return null;
    function byAbi(a) { return assets.filter(function (x) { return x.abi === a; })[0]; }
    if (channel.key === 'windows') return assets[0];
    var wanted = null;
    if (platform === channel.key) wanted = abi ? byAbi(abi) : null;
    return wanted || byAbi('universal') || assets[0];
  }

  /* ---------- Rendering ---------- */

  var state = { manifest: null, platform: 'other', abi: null };

  function recommendLabel(channelKey, asset, isYours) {
    if (!asset) return 'Descargar';
    if (channelKey === 'windows') return 'Descargar instalador';
    return isYours ? 'Descargar para tu dispositivo' : 'Descargar ' + (asset.abi === 'universal' ? 'versión universal' : asset.abi);
  }

  function renderBand(channel, isYours) {
    var info = PLATFORMS[channel.key];
    var primary = pickAsset(channel, state.platform, state.abi);
    var notes = notesList(channel);
    var band = el('article', { class: 'band' + (isYours ? ' is-yours' : ''), id: 'band-' + channel.key });

    var id = el('div', { class: 'band-id' },
      el('h3', { text: info.name }),
      isYours ? el('span', { class: 'badge', text: 'Para tu dispositivo' }) : null,
      el('p', { class: 'ver', text: 'Versión ' + channel.version + ' · ' + fmtDate(channel.publishedAt) }),
      el('p', { text: info.blurb })
    );

    var nb = el('div', { class: 'band-notes' });
    nb.appendChild(el('h4', { text: 'Novedades de esta versión' }));
    if (notes.summary) nb.appendChild(el('p', { text: notes.summary, style: 'margin-bottom:14px' }));
    var ul = el('ul');
    notes.items.forEach(function (t, i) {
      ul.appendChild(el('li', { class: i >= 5 ? 'hidden-li' : '', text: t }));
    });
    nb.appendChild(ul);
    if (notes.items.length > 5) {
      var more = el('button', { class: 'more', type: 'button', 'aria-expanded': 'false', text: 'Ver todo (' + notes.items.length + ')' });
      more.addEventListener('click', function () {
        var open = nb.classList.toggle('open');
        more.setAttribute('aria-expanded', String(open));
        more.textContent = open ? 'Ver menos' : 'Ver todo (' + notes.items.length + ')';
      });
      nb.appendChild(more);
    }

    var dl = el('div', { class: 'band-dl' });
    if (primary) {
      dl.appendChild(el('a', { class: 'btn', href: primary.url, text: recommendLabel(channel.key, primary, isYours) }));
      dl.appendChild(el('small', { text: primary.name + ' · ' + mb(primary.size) }));
      var rest = (channel.assets || []).filter(function (a) { return a !== primary; });
      if (rest.length) {
        var others = el('div', { class: 'others' }, el('small', { text: 'Otras versiones' }));
        rest.forEach(function (a) {
          others.appendChild(el('a', { class: 'link', href: a.url, text: (a.abi === 'universal' ? 'Universal' : a.abi) + ' · ' + mb(a.size) }));
        });
        dl.appendChild(others);
      }
      if (primary.sha256) {
        dl.appendChild(el('details', { class: 'verify' },
          el('summary', { text: 'Verificar la descarga (SHA-256)' }),
          el('code', { text: primary.sha256 })));
      }
    } else {
      dl.appendChild(el('a', { class: 'btn', href: channel.htmlUrl || REPO_RELEASES, text: 'Ver en GitHub' }));
    }

    band.appendChild(id); band.appendChild(nb); band.appendChild(dl);
    return band;
  }

  function renderBands() {
    var box = document.getElementById('bands');
    if (!box) return;
    box.textContent = '';
    var keys = ['android', 'tv', 'windows'].filter(function (k) { return state.manifest.channels[k]; });
    keys.sort(function (a, b) { return (b === state.platform) - (a === state.platform); });
    keys.forEach(function (k) {
      var ch = state.manifest.channels[k]; ch.key = k;
      box.appendChild(renderBand(ch, k === state.platform));
    });
  }

  function renderHero() {
    var cta = document.getElementById('hero-cta');
    var note = document.getElementById('hero-note');
    var line = document.getElementById('detect-line');
    var m = state.manifest;
    if (!m) { if (note) note.textContent = 'Todas las versiones están en GitHub.'; return; }
    var key = state.platform;
    if (key === 'other') {
      note.textContent = 'VYRO está disponible para Android, Android TV y Windows.';
      return;
    }
    var ch = m.channels[key];
    if (!ch) return;
    ch.key = key;
    var asset = pickAsset(ch, state.platform, state.abi);
    if (asset) {
      cta.textContent = 'Descargar para ' + PLATFORMS[key].short;
      cta.href = asset.url;
      note.textContent = 'Versión ' + ch.version + ' · ' + mb(asset.size) + ' · ' + (asset.abi === 'universal' ? 'sirve en cualquier equipo' : asset.abi === 'x64' ? '64 bits' : asset.abi);
    }
    if (line) line.textContent = 'Detectamos ' + PLATFORMS[key].device + '. Su versión va primero; las otras plataformas están debajo.';
  }

  function renderTv() {
    var tv = state.manifest && state.manifest.channels.tv;
    var url = document.getElementById('tv-url');
    if (!url) return;
    var arm = tv && (tv.assets || []).filter(function (a) { return a.abi === 'arm64-v8a'; })[0];
    var uni = tv && (tv.assets || []).filter(function (a) { return a.abi === 'universal'; })[0];
    var link = (arm && arm.stableUrl) || url.getAttribute('data-fallback');
    url.textContent = '';
    link.replace(/^https?:\/\//, '').split('/').forEach(function (part, i, all) {
      url.appendChild(document.createTextNode(part + (i < all.length - 1 ? '/' : '')));
      if (i < all.length - 1) url.appendChild(document.createElement('wbr'));
    });
    url.dataset.full = link;
    var u = document.getElementById('tv-universal');
    if (u && uni && uni.stableUrl) u.href = uni.stableUrl;
  }

  function renderWindowsHash() {
    var w = state.manifest && state.manifest.channels.windows;
    var node = document.getElementById('win-hash');
    if (!node || !w || !w.assets || !w.assets[0]) return;
    node.textContent = w.assets[0].sha256 || '—';
  }

  function renderHistory() {
    var list = document.getElementById('history-list');
    if (!list || !state.manifest) return;
    ['android', 'tv', 'windows'].forEach(function (k) {
      var ch = state.manifest.channels[k];
      if (!ch) return;
      var entries = [ch].concat(ch.history || []);
      var group = el('details', { class: 'history-group' });
      group.appendChild(el('summary', {}, PLATFORMS[k].name, el('span', { text: 'desde ' + entries[entries.length - 1].version + ' hasta ' + ch.version })));
      entries.forEach(function (e) {
        var n = notesList(e);
        var item = el('div', { class: 'hist-item' },
          el('h4', {}, 'Versión ' + e.version, el('small', { text: fmtDate(e.publishedAt) })));
        if (n.summary) item.appendChild(el('p', { text: n.summary }));
        if (n.items.length) {
          var ul = el('ul');
          n.items.slice(0, 6).forEach(function (t) { ul.appendChild(el('li', { text: t })); });
          item.appendChild(ul);
        }
        item.appendChild(el('a', { class: 'link', href: e.htmlUrl || REPO_RELEASES, text: 'Ver esta versión en GitHub' }));
        group.appendChild(item);
      });
      list.appendChild(group);
    });
  }

  function renderFailure() {
    var box = document.getElementById('bands');
    if (box) {
      box.textContent = '';
      box.appendChild(el('div', { class: 'section-head' },
        el('p', { class: 'lead', text: 'No pudimos cargar las versiones ahora mismo. Puedes descargarlas directamente desde GitHub.' }),
        el('a', { class: 'btn', href: REPO_RELEASES, text: 'Abrir GitHub Releases' })));
    }
    var cta = document.getElementById('hero-cta');
    if (cta) cta.href = REPO_RELEASES;
    renderHero();
  }

  /* ---------- Interactions ---------- */

  function setupCopy() {
    var btn = document.getElementById('copy-tv');
    var url = document.getElementById('tv-url');
    if (!btn || !url) return;
    btn.addEventListener('click', function () {
      var text = url.dataset.full || url.getAttribute('data-fallback');
      function done() {
        btn.textContent = '¡Copiada!';
        setTimeout(function () { btn.textContent = 'Copiar dirección'; }, 1800);
      }
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, done);
      } else {
        var t = document.createElement('textarea');
        t.value = text; document.body.appendChild(t); t.select();
        try { document.execCommand('copy'); } catch (e) { /* ignore */ }
        document.body.removeChild(t); done();
      }
    });
  }

  function setupReveal() {
    var nodes = Array.prototype.slice.call(document.querySelectorAll('.rise'));
    if (!('IntersectionObserver' in window) || window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      nodes.forEach(function (n) { n.classList.add('in'); });
      return;
    }
    nodes.forEach(function (n) {
      var siblings = Array.prototype.filter.call(n.parentNode.children, function (c) { return c.classList.contains('rise'); });
      n.style.setProperty('--d', siblings.indexOf(n) * 80 + 'ms');
    });
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target); }
      });
    }, { rootMargin: '0px 0px -8% 0px', threshold: 0.08 });
    nodes.forEach(function (n) { io.observe(n); });
    // Safety net: never leave content hidden.
    setTimeout(function () { nodes.forEach(function (n) { n.classList.add('in'); }); }, 4000);
  }

  /* ---------- Boot ---------- */

  function loadManifest() {
    var stamp = Math.floor(Date.now() / 60000);
    return fetch('latest.json?t=' + stamp, { cache: 'no-cache' }).then(function (r) {
      if (!r.ok) throw new Error('manifest ' + r.status);
      return r.json();
    });
  }

  state.platform = detectPlatform();
  setupCopy();
  setupReveal();

  Promise.all([loadManifest(), detectAbi()]).then(function (res) {
    state.manifest = res[0];
    state.abi = res[1];
    if (!state.manifest || !state.manifest.channels) throw new Error('bad manifest');
    renderBands();
    renderHero();
    renderTv();
    renderWindowsHash();
    renderHistory();
  }).catch(renderFailure);
})();
