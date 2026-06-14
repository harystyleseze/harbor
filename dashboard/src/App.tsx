import { useCallback, useEffect, useRef, useState } from "react";
import type { Address } from "viem";
import { useHarborState } from "./hooks/useHarborState";
import { Landing } from "./components/Landing";
import { Dashboard } from "./components/Dashboard";

type View = "landing" | "dashboard";

const viewFromHash = (): View =>
  window.location.hash === "#/dashboard" ? "dashboard" : "landing";

export default function App() {
  const [account, setAccount] = useState<Address | null>(null);
  // true only after an explicit Connect click — wallets can emit accountsChanged
  // on page load / unlock for previously-permitted sites, and we never autoconnect.
  const userConnected = useRef(false);
  const [view, setView] = useState<View>(viewFromHash);
  const { state, refresh } = useHarborState(account);

  // tiny hash router: #/dashboard <-> landing, back/forward buttons included
  useEffect(() => {
    const onHash = () => setView(viewFromHash());
    window.addEventListener("hashchange", onHash);
    return () => window.removeEventListener("hashchange", onHash);
  }, []);

  const goLanding = useCallback(() => {
    window.location.hash = "";
  }, []);
  const goDashboard = useCallback(() => {
    window.location.hash = "/dashboard";
  }, []);

  const connect = useCallback(async (): Promise<Address | null> => {
    const eth = (window as any).ethereum;
    if (!eth) {
      alert("No injected wallet found. Install MetaMask (or similar) to interact.");
      return null;
    }
    const accounts: string[] = await eth.request({ method: "eth_requestAccounts" });
    if (accounts[0]) {
      userConnected.current = true;
      setAccount(accounts[0] as Address);
      return accounts[0] as Address;
    }
    return null;
  }, []);

  /** Landing CTA: connect, then enter the dashboard on success. */
  const connectAndEnter = useCallback(async () => {
    const a = await connect();
    if (a) goDashboard();
  }, [connect, goDashboard]);

  const disconnect = useCallback(async () => {
    // clear local state first so the UI disconnects even if the wallet call fails
    userConnected.current = false;
    setAccount(null);
    goLanding(); // the dashboard is gated on a connected wallet
    const eth = (window as any).ethereum;
    if (!eth) return;
    try {
      await eth.request({
        method: "wallet_revokePermissions",
        params: [{ eth_accounts: {} }],
      });
    } catch {
      // unsupported on some wallets (EIP-1193 4200) — local disconnect already done
    }
  }, [goLanding]);

  useEffect(() => {
    const eth = (window as any).ethereum;
    if (!eth) return;
    const onAccounts = (a: string[]) => {
      if (!userConnected.current) return; // ignore wallet-initiated events before an explicit connect
      setAccount(a.length > 0 ? (a[0] as Address) : null);
    };
    eth.on?.("accountsChanged", onAccounts);
    return () => eth.removeListener?.("accountsChanged", onAccounts);
  }, []);

  // dashboard requires a connected wallet — direct #/dashboard visits land here instead
  if (view === "dashboard" && account) {
    return (
      <Dashboard
        state={state}
        account={account}
        refresh={refresh}
        onConnect={() => void connect()}
        onDisconnect={() => void disconnect()}
        onLogoClick={goLanding}
      />
    );
  }

  return (
    <Landing
      state={state}
      account={account}
      onConnect={connectAndEnter}
      onEnter={goDashboard}
      onDisconnect={() => void disconnect()}
    />
  );
}
