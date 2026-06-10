# Deploying DSX Streaming on Cloud GPU Instances

This guide covers three issues that prevent the DSX streaming app from working
out of the box on common cloud GPU instances (H100/H200 clusters, providers
with 1:1 NAT), how to diagnose each one, and the fixes included in this repo.

## TL;DR quick start

```bash
# 1. Build (see README). If the build can't resolve extensions, check that the
#    public extension registries in repo.toml are uncommented.

# 2. GPU without NVENC (H100 / H200 / GH200)? Install the software encoder:
tools/setup_software_encoder.sh

# 3. Cloud NAT drops inbound UDP? Set up the TURN-over-TCP relay:
sudo apt-get install -y coturn   # if not installed
tools/setup_turn_relay.sh        # writes web/.env.local, starts coturn on TCP 3480

# 4. Launch (software encoding is auto-enabled on Hopper GPUs):
./run_streaming.sh

# 5. Web client:
cd web && npm install && npm run dev -- --host
# open http://<PUBLIC_IP>:8081/?server=<PUBLIC_IP>
```

## Issue 1: extension registries disabled in `repo.toml`

The repo ships with the public extension registries commented out
(`# PUBLIC REGISTRIES - UNCOMMENT BEFORE STAGING TO GITHUB`), so a fresh clone
cannot resolve Kit extensions during precache/build. This branch enables them.

## Issue 2: no NVENC on Hopper datacenter GPUs (H100/H200/GH200)

**Symptom:** the WebRTC connection fully establishes (DTLS, data channels) but
the session is torn down about a second later. The Kit log shows:

```
NvEnc12VideoEncoder: Failed to open CUDA encoding session (NV_ENC_ERR_UNSUPPORTED_DEVICE)
VideoPipeline: Failed to start the video encoder.
Termination: NVST_DISCONN_SERVER_VIDEO_ENCODER_INIT_CUDA_ENCODE_OPEN_FAILED (0x800E840C)
```

**Cause:** Hopper datacenter GPUs ship without NVENC video-encode hardware, so
the default hardware encoder can never initialize.

**Fix:** StreamSDK includes an OpenH264 software-encode fallback, but the codec
library is not bundled (Cisco's binary license requires end users to download
it from Cisco directly). Run `tools/setup_software_encoder.sh` once after
building — it downloads OpenH264 2.3.1 (the version StreamSDK was built
against) and installs it next to `libNvStreamServer.so`, where the runtime's
`dlopen("libopenh264.so")` finds it via the `$ORIGIN` RUNPATH. The
`OPENH264_DLL` environment variable is **not** honored on Linux.

`run_streaming.sh` detects Hopper GPUs and sets
`STREAMSDK_USE_SOFTWARE_ENCODE=1` automatically; on other NVENC-less GPUs set
it manually.

## Issue 3: cloud NAT drops unsolicited inbound UDP

**Symptom:** signaling connects (TCP 49100), the SDP exchange completes, but
the stream never starts and each session dies ~16 s later with:

```
NvscStreamingSess ... Got stop event while waiting for client connection
```

**Cause:** Kit's livestream is an ice-lite endpoint that only offers host
candidates on the UDP media port (`streamPort`, default **47998**). Browser
media packets must reach that UDP port from the internet. Many cloud
providers' 1:1 NAT (e.g. Nebius public IPs) forwards inbound TCP but silently
drops unsolicited inbound UDP, so media can never arrive.

**Fix:** run a TURN relay *on the streaming host itself* and force the browser
to use it over TCP: `tools/setup_turn_relay.sh` starts coturn listening on TCP
(default port 3480; open that TCP port in your cloud firewall) and writes
`VITE_TURN_URL` / `VITE_TURN_USERNAME` / `VITE_TURN_CREDENTIAL` into
`web/.env.local`. When those are set, the web client
(`web/src/main.tsx`) forces `iceTransportPolicy: "relay"`, so media flows
browser → TCP → coturn → local UDP → Kit. The settings can also be supplied
per-session via `?turnUrl=&turnUser=&turnPass=` query parameters.

> **Warning — do not use Kit's `publicIp` setting for NAT traversal.**
> Setting `/exts/omni.kit.livestream.app/primaryStream/publicIp` (or the
> deprecated `/app/livestream/publicEndpointAddress`) in
> omni.kit.livestream.app 9.0.0 corrupts the SDP it generates — the ICE
> candidate address is replaced with binary garbage, signaling fails with
> "JSON Exception: invalid UTF-8" / "Signaling handshake timedout", and no
> client can connect at all.

## Bonus fix: infinite loading spinner on connection failure

The web client previously only reacted to stream *start* events; if the
session stopped or terminated before connecting (e.g. due to either issue
above), the loading spinner spun forever instead of showing the error screen.
`web/src/providers/OmniverseApiProvider.tsx` now maps stop/terminate events
that occur before a successful connection to the error state.

Also note: the default UI mode ("site") renders the ArcGIS globe **above** the
video stream — seeing the globe does not mean the stream is connected; watch
for the loading spinner to disappear.

## Verifying a deployment

1. `./run_streaming.sh` log should show
   `NvEncodeAPI Not Supported, falling back to software encode` (on Hopper)
   and **no** `Failed to start the primary stream server`.
2. Browser devtools console should log
   `[TURN relay] forcing WebRTC media through turn:<host>:3480?transport=tcp`
   (when the TURN relay is configured).
3. The Kit log (`~/.nvidia-omniverse/logs/Kit/DSX Streaming/...`) for a
   successful session shows a remote candidate with `typ relay`, a completed
   DTLS handshake, and no `Got stop event while waiting for client connection`.
