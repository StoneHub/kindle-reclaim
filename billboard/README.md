# Kindle Billboard

Minimal Kindle-side client for a jailbroken Kindle that:

- fetches a raster image from a URL
- renders it full-screen with `fbink` or `eips`
- optionally loops with suspend/wake between refreshes
- skips refreshes when the fetched image has not changed
- bounds fetch time and retries so Wi-Fi hiccups do not hang the loop

## Verified

Verified on `2026-04-12` on:

- Kindle `(7th Generation)` / `KT2, BASIC`
- firmware `5.12.2.2`
- codename `Bourbon/Wario`

Live proof completed:

- Kindle fetched `http://<host-ip>:8765/billboard-test.png` over Wi-Fi
- Kindle rendered it with `fbink`

## Files

- `show-url.sh`: one-shot fetch + render
- `poll-url.sh`: repeated refresh loop, with RTC suspend when available
- `start-poller.sh`: safe background launcher with PID/log handling
- `stop-poller.sh`: clean stop helper
- `restart-poller.sh`: restart helper
- `render-once.sh`: draw the current card now, even if it hasn't changed
- `common.sh`: settings, defaults and poller lookup shared by the scripts
- `status.sh`: print local runtime state
- `config.env.example`: default on-device config template

## Runtime Behavior

The hardened default behavior is:

- fetch timeout: `30s`
- fetch retries: `2`
- render only on change: enabled

This reduces unnecessary e-ink refreshes and keeps the poller from hanging on a bad HTTP request.

- A card counts as shown only after it was drawn. If drawing fails, the next poll tries again.
- After a start or restart, the first two polls always draw, because the Kindle's home screen can paint over the card while KUAL closes.
- After waking, the poller retries for a minute, because Wi-Fi takes a while to come back.
- If the Kindle refuses to suspend, the poller stays awake and carries on.
- Any value missing from `config.env` gets its default.

If something else paints over the card later, the poller leaves it until the card changes. `Render Current Once` puts it back.

## Usage

One-shot:

```sh
/mnt/us/billboard/show-url.sh http://your-host:8765/image.png
```

Loop:

```sh
cp /mnt/us/billboard/config.env.example /mnt/us/billboard/config.env
# edit BILLBOARD_URL if needed
/mnt/us/billboard/start-poller.sh
```

Stop a running loop cleanly:

```sh
/mnt/us/billboard/stop-poller.sh
```

Status:

```sh
/mnt/us/billboard/status.sh
```

## KUAL

The repo also includes a KUAL extension under `kual/kindle-billboard`.

Install it to:

```sh
/mnt/us/extensions/kindle-billboard
```

Menu actions:

- `Start Poller`
- `Render Current Once`
- `Restart Poller`
- `Stop Poller`

## Deploy

See [the main README](../README.md#kindle-workflow).

## Important limits

- `PNG/JPEG/GIF/BMP/PNM`: yes
- `PDF`: no on-device rasterization here; convert server-side first
- Modern `HTTPS`: may fail on old Kindle `curl`/`wget` because of TLS age
- `Tailscale`: the Kindle is not joining your tailnet in this setup; expose the content on a LAN IP, or through a subnet router/proxy reachable from local Wi-Fi

## Recommendation

For your use case:

1. server/agent renders `600x800` grayscale PNG
2. Kindle pulls it over local Wi-Fi
3. use `start-poller.sh` or the KUAL launcher for day-to-day operation
4. if you want a more elaborate scheduler/HTTPS handling, adapt `kindle-dash` rather than reflashing the OS
