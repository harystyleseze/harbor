import { createPublicClient, createWalletClient, custom, fallback, http } from "viem";
import { ethereumSepolia, reactiveLasna, unichainSepolia } from "./config";

const transport = (urls: readonly string[]) =>
  fallback(urls.map((u) => http(u, { timeout: 12_000, retryCount: 1 })));

export const unichainClient = createPublicClient({
  chain: unichainSepolia,
  transport: transport(unichainSepolia.rpcUrls.default.http),
});

export const sepoliaClient = createPublicClient({
  chain: ethereumSepolia,
  transport: transport(ethereumSepolia.rpcUrls.default.http),
});

export const lasnaClient = createPublicClient({
  chain: reactiveLasna,
  transport: transport(reactiveLasna.rpcUrls.default.http),
});

/**
 * Wait for a tx and REQUIRE on-chain success. viem's `waitForTransactionReceipt` resolves even for
 * reverted transactions (it does not throw), so without this check a reverted deposit/withdraw would
 * be reported as confirmed. Throw on revert so the caller's catch shows the failure honestly.
 */
export async function waitForSuccess(
  client: typeof unichainClient | typeof sepoliaClient | typeof lasnaClient,
  hash: `0x${string}`,
) {
  const receipt = await client.waitForTransactionReceipt({ hash });
  if (receipt.status !== "success") {
    throw new Error(`transaction reverted on-chain (${hash})`);
  }
  return receipt;
}

type WalletChain = typeof unichainSepolia | typeof ethereumSepolia | typeof reactiveLasna;

export function getWalletClient(chain: WalletChain) {
  const eth = (window as any).ethereum;
  if (!eth) return null;
  return createWalletClient({ chain, transport: custom(eth) });
}

/** Ask the injected wallet to switch (or add) the target chain. */
export async function ensureChain(chain: WalletChain) {
  const eth = (window as any).ethereum;
  if (!eth) throw new Error("No wallet found");
  const hexId = `0x${chain.id.toString(16)}`;
  try {
    await eth.request({ method: "wallet_switchEthereumChain", params: [{ chainId: hexId }] });
  } catch (e: any) {
    if (e?.code === 4902) {
      await eth.request({
        method: "wallet_addEthereumChain",
        params: [
          {
            chainId: hexId,
            chainName: chain.name,
            nativeCurrency: chain.nativeCurrency,
            rpcUrls: [...chain.rpcUrls.default.http],
            blockExplorerUrls: chain.blockExplorers ? [chain.blockExplorers.default.url] : [],
          },
        ],
      });
    } else {
      throw e;
    }
  }
}
