'use strict';

const $ = (id) => document.getElementById(id);
const audio = $('audio');
const PRELOAD = 3;

let queue = [];
let index = -1;
let request = 0;
const ready = new Map(); // id -> URL local de la cancion ya descargada
const pending = new Map();

// ---------- almacenamiento ----------
const db = new Promise((resolve, reject) => {
  const open = indexedDB.open('vyro', 1);
  open.onupgradeneeded = () => open.result.createObjectStore('songs', { keyPath: 'id' });
  open.onsuccess = () => resolve(open.result);
  open.onerror = () => reject(open.error);
});

async function store(mode, run) {
  const tx = (await db).transaction('songs', mode);
  const result = run(tx.objectStore('songs'));
  return new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve(result.result);
    tx.onerror = tx.onabort = () => reject(tx.error);
  });
}

// ---------- servidor ----------
async function api(path) {
  const response = await fetch(path, { headers: { 'X-Vyro-Key': localStorage.key_ || '' } });
  if (response.status === 401) $('keyForm').hidden = false;
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    throw new Error(body.error || `Error ${response.status}`);
  }
  return response;
}

function load(track) {
  if (ready.has(track.id)) return Promise.resolve(ready.get(track.id));
  if (!pending.has(track.id)) {
    const job = (async () => {
      let saved = await store('readonly', (s) => s.get(track.id));
      if (!saved) {
        const blob = await (await api(`api/audio?id=${track.id}`)).blob();
        saved = { ...track, blob };
        // Si no queda espacio, igual suena; solo no queda guardada.
        await store('readwrite', (s) => s.put(saved)).catch(() => {});
      }
      const url = URL.createObjectURL(saved.blob);
      ready.set(track.id, url);
      return url;
    })().finally(() => pending.delete(track.id));
    pending.set(track.id, job);
  }
  return pending.get(track.id);
}

async function preload() {
  for (const track of queue.slice(index + 1, index + 1 + PRELOAD)) {
    await load(track).catch(() => {});
  }
}

// ---------- reproduccion ----------
// Si la cancion ya esta en memoria se cambia sin esperar nada: iOS solo deja
// seguir sonando con la pantalla bloqueada si play() llega enseguida.
function play(i) {
  if (i < 0 || i >= queue.length) return;
  index = i;
  const track = queue[i];
  const mine = ++request;
  $('title').textContent = track.title;
  $('artist').textContent = track.artist;
  if ('mediaSession' in navigator) {
    navigator.mediaSession.metadata = new MediaMetadata({
      title: track.title,
      artist: track.artist,
      artwork: [{ src: track.art || 'icon-512.png' }],
    });
  }
  const start = (url) => {
    if (mine !== request) return;
    audio.src = url;
    audio.play().catch(() => { $('status').textContent = 'Toca reproducir.'; });
    $('status').textContent = '';
    preload();
  };
  if (ready.has(track.id)) return start(ready.get(track.id));
  audio.pause();
  $('status').textContent = 'Descargando…';
  load(track).then(start).catch((e) => {
    if (mine === request) $('status').textContent = e.message;
  });
}

async function playWithRadio(track) {
  queue = [track];
  play(0);
  try {
    const more = await (await api(`api/radio?id=${track.id}`)).json();
    if (queue[0] !== track) return;
    queue.push(...more);
    preload();
  } catch (_) { /* sin conexion: suena solo esta */ }
}

function show(tracks, onPick) {
  $('list').replaceChildren(...tracks.map((track, i) => {
    const button = document.createElement('button');
    button.textContent = track.title;
    const artist = document.createElement('small');
    artist.textContent = track.artist;
    button.append(artist);
    button.onclick = () => onPick(track, i);
    const li = document.createElement('li');
    li.append(button);
    return li;
  }));
}

$('searchForm').onsubmit = async (event) => {
  event.preventDefault();
  const q = $('q').value.trim();
  if (!q) return;
  $('status').textContent = 'Buscando…';
  try {
    const tracks = await (await api(`api/search?q=${encodeURIComponent(q)}`)).json();
    show(tracks, playWithRadio);
    $('status').textContent = tracks.length ? '' : 'Sin resultados.';
  } catch (e) {
    $('status').textContent = e.message;
  }
};

$('saved').onclick = async () => {
  const songs = await store('readonly', (s) => s.getAll());
  show(songs, (_, i) => { queue = songs; play(i); });
  $('status').textContent = songs.length ? '' : 'Aún no hay canciones guardadas.';
};

$('keyForm').onsubmit = (event) => {
  event.preventDefault();
  localStorage.key_ = $('key').value.trim();
  $('keyForm').hidden = true;
  $('status').textContent = '';
};
$('keyForm').hidden = Boolean(localStorage.key_);

$('next').onclick = () => play(index + 1);
$('prev').onclick = () => play(index - 1);
audio.onended = () => play(index + 1);

if ('mediaSession' in navigator) {
  navigator.mediaSession.setActionHandler('play', () => audio.play());
  navigator.mediaSession.setActionHandler('pause', () => audio.pause());
  navigator.mediaSession.setActionHandler('previoustrack', () => play(index - 1));
  navigator.mediaSession.setActionHandler('nexttrack', () => play(index + 1));
}
navigator.storage?.persist?.();
navigator.serviceWorker?.register('sw.js');
