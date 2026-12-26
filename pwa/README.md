# VYRO web (prototipo)

Reproductor tipo YouTube Music como PWA. Tu PC busca y baja el audio; el
telefono guarda las canciones y precarga las siguientes.

## Usarlo

Necesitas Python 3.10+, Node (lo usa yt-dlp) y
[cloudflared](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/).

```bash
cd pwa
python -m venv .venv
.venv/bin/pip install -r requirements.txt     # Windows: .venv\Scripts\pip
.venv/bin/python server.py                    # muestra la clave
```

En otra terminal:

```bash
cloudflared tunnel --url http://localhost:8787
```

Abre en el telefono la direccion `https://….trycloudflare.com`, escribe la
clave y agrega la pagina a la pantalla de inicio.

## Que probar en iPhone

Toca una cancion, espera unos segundos, bloquea la pantalla y deja que pasen
tres canciones. Prueba tambien anterior/siguiente desde la pantalla bloqueada.

## Limites

- La direccion de `trycloudflare.com` cambia en cada arranque, y lo guardado en
  el telefono queda atado a la direccion. Para que dure hace falta un tunel con
  dominio propio.
- YouTube bloquea la descarga desde servidores en la nube; usar en casa.
- Descargar audio de YouTube va contra sus terminos. Uso personal.

## Probar sin YouTube

`VYRO_DEMO=1 python server.py` genera tonos de 4 s con ffmpeg.
