import ReactDOM from "react-dom/client";
import { useEffect, useState } from "react";
import { MantineProvider } from "@mantine/core";
import { OVDSXStreamApp } from "./OVDSXStreamApp";
import HeaderLocal from "./components/HeaderLocal";

const params = new URLSearchParams(window.location.search);

const querySignalingServer = params.get("signalingServer");
const querySignalingPath = params.get("signalingPath");
const querySignalingPort = params.get("signalingPort");

// Optional NAT workaround for cloud hosts whose NAT/firewall drops unsolicited
// inbound UDP (common on cloud VMs), which prevents direct WebRTC media from
// reaching Kit's livestream port (UDP 47998). When a TURN relay is configured
// (see tools/setup_turn_relay.sh), all media is forced through it.
// Configure via ?turnUrl=&turnUser=&turnPass= query params or VITE_TURN_URL /
// VITE_TURN_USERNAME / VITE_TURN_CREDENTIAL env vars. A "{host}" placeholder in
// the URL is replaced with the resolved streaming server host.
// Do NOT use Kit's livestream `publicIp` setting for NAT traversal instead —
// livestream.app 9.0.0 emits corrupted SDP ICE candidates when it is set.
{
  const turnUrlRaw = params.get("turnUrl") || import.meta.env.VITE_TURN_URL;
  if (turnUrlRaw) {
    const serverHost =
      params.get("server") ||
      querySignalingServer ||
      import.meta.env.VITE_OMNIVERSE_SERVER ||
      window.location.hostname;
    const turnUrl = turnUrlRaw.replace("{host}", serverHost);
    const username =
      params.get("turnUser") || import.meta.env.VITE_TURN_USERNAME || "";
    const credential =
      params.get("turnPass") || import.meta.env.VITE_TURN_CREDENTIAL || "";
    const NativePC = window.RTCPeerConnection;
    const PatchedPC = function (
      this: RTCPeerConnection,
      config?: RTCConfiguration
    ) {
      const cfg: RTCConfiguration = {
        ...(config ?? {}),
        iceServers: [{ urls: turnUrl, username, credential }],
        iceTransportPolicy: "relay",
      };
      console.log("[TURN relay] forcing WebRTC media through", turnUrl);
      return new NativePC(cfg);
    } as unknown as typeof RTCPeerConnection;
    PatchedPC.prototype = NativePC.prototype;
    Object.setPrototypeOf(PatchedPC, NativePC);
    window.RTCPeerConnection = PatchedPC;
  }
}

export default function App() {
  const [fullScreen, setFullScreen] = useState(false);

  useEffect(() => {
    const sync = () => setFullScreen(document.fullscreenElement != null);
    document.addEventListener("fullscreenchange", sync);
    return () => document.removeEventListener("fullscreenchange", sync);
  }, []);

  async function toggleFullScreen() {
    if (document.fullscreenElement) {
      await document.exitFullscreen();
    } else {
      await document.documentElement.requestFullscreen();
    }
  }

  function terminate() {
    if (confirm("Are you sure you want to close the streaming session?")) {
      window.close();
      window.location.href = "/";
    }
  }

  return (
    <MantineProvider forceColorScheme="dark">
      <div style={{ width: "100vw", height: "100vh", background: "black", overflow: "hidden", display: "flex", flexDirection: "column" }}>
        {!fullScreen && (
          <div style={{ position: "relative", overflow: "hidden", zIndex: 100 }}>
            <HeaderLocal
              fullScreen={fullScreen}
              onToggleFullScreen={() => void toggleFullScreen()}
              onClose={() => void terminate()}
            />
          </div>
        )}
        <OVDSXStreamApp
          signalingServer={querySignalingServer || undefined}
          signalingPath={querySignalingPath || undefined}
          signalingPort={querySignalingPort ? Number(querySignalingPort) : undefined}
        />
      </div>
    </MantineProvider>
  );
}

ReactDOM.createRoot(document.getElementById("root")!).render(<App />);
