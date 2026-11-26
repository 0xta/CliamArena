"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { encodeAbiParameters, formatEther, getContractAddress, keccak256, parseEther, toBytes, toHex, type Address } from "viem";
import { Coins, Crown, ExternalLink, Flame, Lock, Megaphone, RefreshCw, ShieldAlert, Swords, Timer, Trophy, Wrench } from "lucide-react";
import { formatTokenAmount, handleTxError, useFlapSdk } from "@/src/sdk";
import { Alert, Button, Card, CardContent, CardHeader, CardTitle, CopyButton, Metric, StatusBadge } from "@/src/ui";
import {
  CLAIM_ARENA_FACTORY_ADDRESS,
  CLAIM_ARENA_VAULT_FACTORY_ADDRESS,
  FactoryABI,
  LauncherABI,
  LockerABI,
  PORTAL_ADDRESS,
  PortalABI,
  TOKEN_IMPL_ADDRESS,
  TOKEN_LOCKER_ADDRESS,
  TokenABI,
  VaultABI,
  X_VERIFIER_ENDPOINT,
} from "./VaultABI";

type Screen = "lobby" | "prelaunch" | "claim" | "shill" | "forge";
type LobbyFilter = "all" | "summoning" | "clock" | "claimed" | "looted";

type ArenaItem = {
  index: number;
  launcher: Address;
  vault: Address | null;
  token: Address | null;
  pool: Address | null;
  name: string;
  symbol: string;
  targetXHandle: string;
  targetRaise: bigint;
  raised: bigint;
  saleDeadline: bigint;
  claimDuration: bigint;
  taxRateBps: number;
  launchFeeBps: number;
  launched: boolean;
  contributorsCount: bigint;
  vaultStatus: number; // 0=CLOCK, 1=CLAIMED, 2=LOOTED
  creatorClaimDeadline: bigint;
  creatorEscrowUsd: bigint;
  shillPoolUsd: bigint;
  platformTotalUsd: bigint;
  lootPendingStableUsd: bigint;
  lootWbnbReady: bigint;
  totalLootDividendsFlushed: bigint;
  totalNativeRecognized: bigint;
  dockReserveBalance: bigint;
  shillRewardUsd: bigint;
  userContribution: bigint;
  userClaimableTokens: bigint;
  userTokenBalance: bigint;
  contributors: Array<{ address: Address; amount: bigint }>;
  shillRecords: Array<{ claimer: Address; xHandle: string; amountUsd: bigint; timestamp: bigint }>;
  expectedCreatorSub: string;
  expectedShillSub: string;
  isDemo?: boolean;
};

type XProveResponse = {
  proof: { tweetId: string | bigint; xHandle: string; xId: string | bigint; substring: string };
  signature: `0x${string}`;
};

const ZERO_ADDR = "0x0000000000000000000000000000000000000000" as Address;
const BSCSCAN_BASE = "https://testnet.bscscan.com";

function shortAddr(addr: string | null | undefined) {
  if (!addr || addr === ZERO_ADDR) return "—";
  return `${addr.slice(0, 6)}..${addr.slice(-4)}`;
}

function formatClock(secondsLeft: number) {
  if (secondsLeft <= 0) return "00:00:00";
  const h = Math.floor(secondsLeft / 3600);
  const m = Math.floor((secondsLeft % 3600) / 60);
  const s = secondsLeft % 60;
  return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
}

function extractTweetId(input: string): string | null {
  const trimmed = input.trim();
  if (/^\d+$/.test(trimmed)) return trimmed;
  const match = trimmed.match(/status\/(\d+)/);
  return match ? match[1] : null;
}

function mineVanitySalt(seedStr: string): { salt: `0x${string}`; expectedToken: Address } {
  // EIP-1167 minimal proxy initcode for TOKEN_IMPL_ADDRESS
  const impl = TOKEN_IMPL_ADDRESS.slice(2).toLowerCase();
  const initCode = `0x3d602d80600a3d3981f3363d3d373d3d3d363d73${impl}5af43d82803e903d91602b57fd5bf3` as `0x${string}`;
  const bytecodeHash = keccak256(initCode);
  const baseSeed = keccak256(toBytes(seedStr));
  for (let i = 0; i < 200_000; i++) {
    const salt = keccak256(encodeAbiParameters([{ type: "bytes32" }, { type: "uint256" }], [baseSeed, BigInt(i)]));
    const predicted = getContractAddress({ opcode: "CREATE2", from: PORTAL_ADDRESS, salt, bytecodeHash });
    if (predicted.toLowerCase().endsWith("7777")) {
      return { salt, expectedToken: predicted };
    }
  }
  return { salt: toHex(1n, { size: 32 }), expectedToken: ZERO_ADDR };
}

function buildDemoArenas(nowSec: number): ArenaItem[] {
  return [
    {
      index: 0,
      launcher: "0x1111111111111111111111111111111111110001",
      vault: "0x2222222222222222222222222222222222220001",
      token: "0x3333333333333333333333333333333333337777",
      pool: "0x4444444444444444444444444444444444440001",
      name: "ClaimCZ",
      symbol: "CAZ",
      targetXHandle: "cz_demo",
      targetRaise: parseEther("0.5"),
      raised: parseEther("0.5"),
      saleDeadline: BigInt(nowSec + 3600),
      claimDuration: 120n,
      taxRateBps: 500,
      launchFeeBps: 200,
      launched: true,
      contributorsCount: 14n,
      vaultStatus: 0,
      creatorClaimDeadline: BigInt(nowSec + 108),
      creatorEscrowUsd: parseEther("1248.5"),
      shillPoolUsd: parseEther("480.2"),
      platformTotalUsd: parseEther("192.08"),
      lootPendingStableUsd: 0n,
      lootWbnbReady: 0n,
      totalLootDividendsFlushed: 0n,
      totalNativeRecognized: parseEther("3.2"),
      dockReserveBalance: parseEther("150000"),
      shillRewardUsd: parseEther("10"),
      userContribution: parseEther("0.15"),
      userClaimableTokens: parseEther("105000"),
      userTokenBalance: parseEther("125000"),
      contributors: [
        { address: "0x91aF0000000000000000000000000000000032E2", amount: parseEther("0.20") },
        { address: "0x7a9C000000000000000000000000000000004F21", amount: parseEther("0.15") },
        { address: "0x44bD00000000000000000000000000000000881A", amount: parseEther("0.15") },
      ],
      shillRecords: [
        { claimer: "0x5555000000000000000000000000000000001111", xHandle: "bnb_hunter", amountUsd: parseEther("10"), timestamp: BigInt(nowSec - 30) },
        { claimer: "0x6666000000000000000000000000000000002222", xHandle: "meme_raider", amountUsd: parseEther("10"), timestamp: BigInt(nowSec - 15) },
      ],
      expectedCreatorSub: "claimarena:0x2222222222222222222222222222222222220001:0x7a9c...4f21",
      expectedShillSub: "shill:0x2222222222222222222222222222222222220001:0x7a9c...4f21",
      isDemo: true,
    },
    {
      index: 1,
      launcher: "0x1111111111111111111111111111111111110002",
      vault: null,
      token: null,
      pool: null,
      name: "Vitalik Bounty",
      symbol: "VITA",
      targetXHandle: "vitalik_test",
      targetRaise: parseEther("0.5"),
      raised: parseEther("0.42"),
      saleDeadline: BigInt(nowSec + 520),
      claimDuration: 120n,
      taxRateBps: 500,
      launchFeeBps: 200,
      launched: false,
      contributorsCount: 11n,
      vaultStatus: 0,
      creatorClaimDeadline: 0n,
      creatorEscrowUsd: 0n,
      shillPoolUsd: 0n,
      platformTotalUsd: 0n,
      lootPendingStableUsd: 0n,
      lootWbnbReady: 0n,
      totalLootDividendsFlushed: 0n,
      totalNativeRecognized: 0n,
      dockReserveBalance: 0n,
      shillRewardUsd: parseEther("10"),
      userContribution: parseEther("0.12"),
      userClaimableTokens: 0n,
      userTokenBalance: 0n,
      contributors: [
        { address: "0x91aF0000000000000000000000000000000032E2", amount: parseEther("0.18") },
        { address: "0x7a9C000000000000000000000000000000004F21", amount: parseEther("0.12") },
        { address: "0x44bD00000000000000000000000000000000881A", amount: parseEther("0.12") },
      ],
      shillRecords: [],
      expectedCreatorSub: "",
      expectedShillSub: "",
      isDemo: true,
    },
    {
      index: 2,
      launcher: "0x1111111111111111111111111111111111110003",
      vault: "0x2222222222222222222222222222222222220003",
      token: "0x3333333333333333333333333333333333347777",
      pool: "0x4444444444444444444444444444444444440003",
      name: "Elon Loot",
      symbol: "ELON",
      targetXHandle: "elon_mock",
      targetRaise: parseEther("0.5"),
      raised: parseEther("0.5"),
      saleDeadline: BigInt(nowSec - 1200),
      claimDuration: 120n,
      taxRateBps: 500,
      launchFeeBps: 200,
      launched: true,
      contributorsCount: 22n,
      vaultStatus: 2,
      creatorClaimDeadline: BigInt(nowSec - 600),
      creatorEscrowUsd: 0n,
      shillPoolUsd: parseEther("110"),
      platformTotalUsd: parseEther("444"),
      lootPendingStableUsd: parseEther("2890"),
      lootWbnbReady: parseEther("4.8"),
      totalLootDividendsFlushed: parseEther("2.1"),
      totalNativeRecognized: parseEther("7.4"),
      dockReserveBalance: parseEther("150000"),
      shillRewardUsd: parseEther("10"),
      userContribution: parseEther("0.20"),
      userClaimableTokens: 0n,
      userTokenBalance: parseEther("200000"),
      contributors: [
        { address: "0x7a9C000000000000000000000000000000004F21", amount: parseEther("0.20") },
      ],
      shillRecords: [],
      expectedCreatorSub: "claimarena:0x2222222222222222222222222222222222220003:0x7a9c...4f21",
      expectedShillSub: "shill:0x2222222222222222222222222222222222220003:0x7a9c...4f21",
      isDemo: true,
    },
  ];
}

export default function Component() {
  const sdk = useFlapSdk({ chainId: 97 });
  const { wallet, notify } = sdk;

  const [screen, setScreen] = useState<Screen>("lobby");
  const [filter, setFilter] = useState<LobbyFilter>("all");
  const [arenas, setArenas] = useState<ArenaItem[]>(() => buildDemoArenas(Math.floor(Date.now() / 1000)));
  const [selectedIndex, setSelectedIndex] = useState<number>(0);
  const [nowSec, setNowSec] = useState<number>(() => Math.floor(Date.now() / 1000));
  const [loading, setLoading] = useState<boolean>(false);
  const [busy, setBusy] = useState<boolean>(false);
  const [isLiveChain, setIsLiveChain] = useState<boolean>(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  // Inputs
  const [tweetInput, setTweetInput] = useState<string>("");
  const [shillTweetInput, setShillTweetInput] = useState<string>("");
  const [lockAmount, setLockAmount] = useState<string>("50000");
  const [forgeHandle, setForgeHandle] = useState<string>("vitalik_demo");
  const [forgeName, setForgeName] = useState<string>("Vitalik Bounty");
  const [forgeSymbol, setForgeSymbol] = useState<string>("VITA");
  const [forgeTarget, setForgeTarget] = useState<string>("0.1");
  const [forgeSaleSec, setForgeSaleSec] = useState<string>("600");
  const [forgeClaimSec, setForgeClaimSec] = useState<string>("120");
  const [forgeTaxBps, setForgeTaxBps] = useState<string>("500");

  useEffect(() => {
    const id = setInterval(() => setNowSec(Math.floor(Date.now() / 1000)), 1000);
    return () => clearInterval(id);
  }, []);

  const loadChainData = useCallback(async () => {
    setLoading(true);
    try {
      const count = await sdk.readContract<bigint>({
        address: CLAIM_ARENA_FACTORY_ADDRESS,
        abi: FactoryABI,
        functionName: "launchersCount",
      });
      setIsLiveChain(true);
      if (count === 0n) {
        setArenas([]);
        setErrorMsg(null);
        return;
      }
      const total = Number(count > 12n ? 12n : count);
      const loaded: ArenaItem[] = [];
      for (let i = 0; i < total; i++) {
        const lHandle = await sdk.resolveContract("arena-launcher", [BigInt(i)]);
        const [
          name,
          symbol,
          targetXHandle,
          targetRaise,
          raised,
          saleDeadline,
          claimDuration,
          taxRateBps,
          launchFeeBps,
          launched,
          token,
          pool,
          vault,
          contributorsCount,
          contribTuple,
        ] = await Promise.all([
          sdk.readContract<string>({ contract: lHandle, abi: LauncherABI, functionName: "name" }),
          sdk.readContract<string>({ contract: lHandle, abi: LauncherABI, functionName: "symbol" }),
          sdk.readContract<string>({ contract: lHandle, abi: LauncherABI, functionName: "targetXHandle" }),
          sdk.readContract<bigint>({ contract: lHandle, abi: LauncherABI, functionName: "targetRaise" }),
          sdk.readContract<bigint>({ contract: lHandle, abi: LauncherABI, functionName: "raised" }),
          sdk.readContract<bigint>({ contract: lHandle, abi: LauncherABI, functionName: "saleDeadline" }),
          sdk.readContract<bigint>({ contract: lHandle, abi: LauncherABI, functionName: "claimDuration" }),
          sdk.readContract<number>({ contract: lHandle, abi: LauncherABI, functionName: "taxRateBps" }),
          sdk.readContract<number>({ contract: lHandle, abi: LauncherABI, functionName: "launchFeeBps" }),
          sdk.readContract<boolean>({ contract: lHandle, abi: LauncherABI, functionName: "launched" }),
          sdk.readContract<Address>({ contract: lHandle, abi: LauncherABI, functionName: "token" }),
          sdk.readContract<Address>({ contract: lHandle, abi: LauncherABI, functionName: "pool" }),
          sdk.readContract<Address>({ contract: lHandle, abi: LauncherABI, functionName: "vault" }),
          sdk.readContract<bigint>({ contract: lHandle, abi: LauncherABI, functionName: "contributorsCount" }),
          sdk.readContract<readonly [Address[], bigint[]]>({ contract: lHandle, abi: LauncherABI, functionName: "getContributors", args: [0n, 10n] }),
        ]);

        let userContribution = 0n;
        let userClaimableTokens = 0n;
        let userTokenBalance = 0n;
        if (wallet.address) {
          [userContribution, userClaimableTokens] = await Promise.all([
            sdk.readContract<bigint>({ contract: lHandle, abi: LauncherABI, functionName: "contributions", args: [wallet.address] }),
            sdk.readContract<bigint>({ contract: lHandle, abi: LauncherABI, functionName: "claimableTokens", args: [wallet.address] }),
          ]);
        }

        let vaultStatus = 0;
        let creatorClaimDeadline = 0n;
        let creatorEscrowUsd = 0n;
        let shillPoolUsd = 0n;
        let platformTotalUsd = 0n;
        let lootPendingStableUsd = 0n;
        let lootWbnbReady = 0n;
        let totalLootDividendsFlushed = 0n;
        let totalNativeRecognized = 0n;
        let dockReserveBalance = 0n;
        let shillRewardUsd = 0n;
        let expectedCreatorSub = "";
        let expectedShillSub = "";
        let shillRecords: ArenaItem["shillRecords"] = [];

        if (launched && vault !== ZERO_ADDR) {
          const vHandle = await sdk.resolveContract("arena-vault", [lHandle.address]);
          const [vs, cd, ce, sp, pt, lp, lw, lf, tn, dr, sr, recs] = await Promise.all([
            sdk.readContract<number>({ contract: vHandle, abi: VaultABI, functionName: "vaultStatus" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "creatorClaimDeadline" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "creatorEscrowUsd" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "shillPoolUsd" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "platformTotalUsd" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "lootPendingStableUsd" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "lootWbnbReady" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "totalLootDividendsFlushed" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "totalNativeRecognized" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "dockReserveBalance" }),
            sdk.readContract<bigint>({ contract: vHandle, abi: VaultABI, functionName: "shillRewardUsd" }),
            sdk.readContract<Array<{ claimer: Address; xHandle: string; amountUsd: bigint; timestamp: bigint }>>({ contract: vHandle, abi: VaultABI, functionName: "getShillRecords", args: [0n, 10n] }),
          ]);
          vaultStatus = Number(vs);
          creatorClaimDeadline = cd;
          creatorEscrowUsd = ce;
          shillPoolUsd = sp;
          platformTotalUsd = pt;
          lootPendingStableUsd = lp;
          lootWbnbReady = lw;
          totalLootDividendsFlushed = lf;
          totalNativeRecognized = tn;
          dockReserveBalance = dr;
          shillRewardUsd = sr;
          shillRecords = recs;

          if (wallet.address) {
            [expectedCreatorSub, expectedShillSub] = await Promise.all([
              sdk.readContract<string>({ contract: vHandle, abi: VaultABI, functionName: "expectedCreatorSubstring", args: [wallet.address] }),
              sdk.readContract<string>({ contract: vHandle, abi: VaultABI, functionName: "expectedShillSubstring", args: [wallet.address] }),
            ]);
            const tHandle = await sdk.resolveContract("arena-token", [lHandle.address]);
            userTokenBalance = await sdk.readContract<bigint>({ contract: tHandle, abi: TokenABI, functionName: "balanceOf", args: [wallet.address] });
          }
        }

        const contributors = contribTuple[0].map((address, idx) => ({ address, amount: contribTuple[1][idx] ?? 0n })).sort((a, b) => (b.amount > a.amount ? 1 : -1));

        loaded.push({
          index: i,
          launcher: lHandle.address,
          vault: vault === ZERO_ADDR ? null : vault,
          token: token === ZERO_ADDR ? null : token,
          pool: pool === ZERO_ADDR ? null : pool,
          name,
          symbol,
          targetXHandle,
          targetRaise,
          raised,
          saleDeadline,
          claimDuration,
          taxRateBps: Number(taxRateBps),
          launchFeeBps: Number(launchFeeBps),
          launched,
          contributorsCount,
          vaultStatus,
          creatorClaimDeadline,
          creatorEscrowUsd,
          shillPoolUsd,
          platformTotalUsd,
          lootPendingStableUsd,
          lootWbnbReady,
          totalLootDividendsFlushed,
          totalNativeRecognized,
          dockReserveBalance,
          shillRewardUsd,
          userContribution,
          userClaimableTokens,
          userTokenBalance,
          contributors,
          shillRecords,
          expectedCreatorSub,
          expectedShillSub,
        });
      }
      setArenas(loaded);
      setErrorMsg(null);
    } catch {
      // Fallback gracefully to interactive preview fixtures when factory is not yet deployed on testnet
      setIsLiveChain(false);
    } finally {
      setLoading(false);
    }
  }, [sdk, wallet.address]);

  useEffect(() => {
    void loadChainData();
  }, [loadChainData]);

  const active = arenas[selectedIndex] ?? arenas[0];
  const filteredArenas = useMemo(() => {
    return arenas.filter((a) => {
      if (filter === "summoning") return !a.launched;
      if (filter === "clock") return a.launched && a.vaultStatus === 0;
      if (filter === "claimed") return a.launched && a.vaultStatus === 1;
      if (filter === "looted") return a.launched && a.vaultStatus === 2;
      return true;
    });
  }, [arenas, filter]);

  const globalStats = useMemo(() => {
    let unclaimed = 0n;
    let shillPaid = 0n;
    let looted = 0n;
    for (const a of arenas) {
      if (a.launched && a.vaultStatus === 0) unclaimed += a.creatorEscrowUsd;
      shillPaid += BigInt(a.shillRecords.length) * (a.shillRewardUsd || parseEther("10"));
      if (a.launched && a.vaultStatus === 2) looted += a.lootPendingStableUsd + a.totalLootDividendsFlushed;
    }
    return { unclaimed, activeCount: arenas.length, shillPaid, looted };
  }, [arenas]);

  async function requireWalletOnTestnet() {
    if (!wallet.isConnected) {
      wallet.connect();
      return false;
    }
    if (wallet.isWrongNetwork) {
      await wallet.switchChain();
      return false;
    }
    return true;
  }

  async function handleContribute(bnbStr: string) {
    if (!active) return;
    const value = parseEther(bnbStr);
    if (active.isDemo || !isLiveChain) {
      setArenas((prev) =>
        prev.map((a) => {
          if (a.index !== active.index) return a;
          const nextRaised = a.raised + value >= a.targetRaise ? a.targetRaise : a.raised + value;
          const justLaunched = nextRaised >= a.targetRaise;
          return {
            ...a,
            raised: nextRaised,
            launched: justLaunched,
            vault: justLaunched ? "0x2222222222222222222222222222222222220002" : a.vault,
            token: justLaunched ? "0x3333333333333333333333333333333333357777" : a.token,
            creatorClaimDeadline: justLaunched ? BigInt(nowSec + Number(a.claimDuration)) : a.creatorClaimDeadline,
            userContribution: a.userContribution + value,
          };
        }),
      );
      notify.success(`+${bnbStr} tBNB contributed`);
      return;
    }
    if (!(await requireWalletOnTestnet()) || busy) return;
    setBusy(true);
    setErrorMsg(null);
    try {
      const handle = await sdk.resolveContract("arena-launcher", [BigInt(active.index)]);
      const sim = await sdk.simulateContract({ contract: handle, abi: LauncherABI, functionName: "contribute", value });
      const hash = await sdk.writeContract(sim.request);
      const receipt = await sdk.waitForTx(hash);
      if (receipt.status !== "success") throw new Error("Transaction reverted");
      notify.success(`+${bnbStr} tBNB confirmed`);
      await loadChainData();
    } catch (err) {
      setErrorMsg(handleTxError(err, { userRejected: "Rejected", walletDisconnected: "Connect wallet", insufficientFunds: "Low tBNB", simulationFailed: "Simulation failed", reverted: "Reverted", unknown: "Tx failed" }));
    } finally {
      setBusy(false);
    }
  }

  async function handleLauncherAction(fn: "claim" | "refund") {
    if (!active) return;
    if (active.isDemo || !isLiveChain) {
      notify.success(fn === "claim" ? "Claimed contributor tokens (Preview)" : "Refunded tBNB (Preview)");
      return;
    }
    if (!(await requireWalletOnTestnet()) || busy) return;
    setBusy(true);
    setErrorMsg(null);
    try {
      const handle = await sdk.resolveContract("arena-launcher", [BigInt(active.index)]);
      const sim = await sdk.simulateContract({ contract: handle, abi: LauncherABI, functionName: fn });
      const hash = await sdk.writeContract(sim.request);
      const receipt = await sdk.waitForTx(hash);
      if (receipt.status !== "success") throw new Error("Transaction reverted");
      notify.success(fn === "claim" ? "Tokens claimed" : "BNB refunded");
      await loadChainData();
    } catch (err) {
      setErrorMsg(handleTxError(err, { userRejected: "Rejected", walletDisconnected: "Connect wallet", insufficientFunds: "Low tBNB", simulationFailed: "Simulation failed", reverted: "Reverted", unknown: "Tx failed" }));
    } finally {
      setBusy(false);
    }
  }

  async function handleVaultAction(fn: "convertTaxToStable" | "convertLootToWbnb" | "flushLootDividends" | "expireIfDeadlinePassed") {
    if (!active) return;
    if (active.isDemo || !isLiveChain) {
      if (fn === "expireIfDeadlinePassed") {
        setArenas((prev) => prev.map((a) => (a.index === active.index ? { ...a, vaultStatus: 2, lootPendingStableUsd: a.creatorEscrowUsd, creatorEscrowUsd: 0n } : a)));
      }
      notify.success(`${fn} executed (Preview)`);
      return;
    }
    if (!(await requireWalletOnTestnet()) || busy) return;
    setBusy(true);
    setErrorMsg(null);
    try {
      const handle = await sdk.resolveContract("arena-vault", [active.launcher]);
      const sim = await sdk.simulateContract({ contract: handle, abi: VaultABI, functionName: fn });
      const hash = await sdk.writeContract(sim.request);
      const receipt = await sdk.waitForTx(hash);
      if (receipt.status !== "success") throw new Error("Transaction reverted");
      notify.success(`${fn} confirmed`);
      await loadChainData();
    } catch (err) {
      setErrorMsg(handleTxError(err, { userRejected: "Rejected", walletDisconnected: "Connect wallet", insufficientFunds: "Low tBNB", simulationFailed: "Simulation failed", reverted: "Reverted", unknown: "Tx failed" }));
    } finally {
      setBusy(false);
    }
  }

  async function handleXRelayClaim(kind: "creator" | "shill") {
    if (!active) return;
    const raw = kind === "creator" ? tweetInput : shillTweetInput;
    const tweetId = extractTweetId(raw);
    if (!tweetId) {
      setErrorMsg("Enter a valid X post URL or numeric tweet ID");
      return;
    }
    if (active.isDemo || !isLiveChain) {
      setArenas((prev) =>
        prev.map((a) => {
          if (a.index !== active.index) return a;
          if (kind === "creator") return { ...a, vaultStatus: 1, creatorEscrowUsd: 0n, dockReserveBalance: 0n };
          const reward = a.shillRewardUsd || parseEther("10");
          return {
            ...a,
            shillPoolUsd: a.shillPoolUsd > reward ? a.shillPoolUsd - reward : 0n,
            shillRecords: [{ claimer: wallet.address ?? "0x7a9C000000000000000000000000000000004F21", xHandle: "you_demo", amountUsd: reward, timestamp: BigInt(nowSec) }, ...a.shillRecords],
          };
        }),
      );
      notify.success(kind === "creator" ? "X Verified · Creator claimed" : "X Verified · Shill bounty claimed");
      return;
    }
    if (!(await requireWalletOnTestnet()) || !wallet.address || busy) return;
    setBusy(true);
    setErrorMsg(null);
    try {
      const substring = kind === "creator" ? active.expectedCreatorSub : active.expectedShillSub;
      const res = await fetch(X_VERIFIER_ENDPOINT, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ tweet_id: tweetId, substring }),
      });
      if (!res.ok) throw new Error("X Verifier rejected tweet proof");
      const data = (await res.json()) as XProveResponse;
      const proofTuple = {
        tweetId: BigInt(data.proof.tweetId),
        xHandle: data.proof.xHandle,
        xId: BigInt(data.proof.xId),
        substring: data.proof.substring,
      };
      const fn = kind === "creator" ? "relayCreatorClaim" : "relayShillClaim";
      const sim = await sdk.simulateContract({
        address: CLAIM_ARENA_FACTORY_ADDRESS,
        abi: FactoryABI,
        functionName: fn,
        args: [active.launcher, wallet.address, proofTuple, data.signature],
      });
      const hash = await sdk.writeContract(sim.request);
      const receipt = await sdk.waitForTx(hash);
      if (receipt.status !== "success") throw new Error("Claim reverted");
      notify.success(kind === "creator" ? "Creator escrow claimed" : "Shill bounty claimed");
      await loadChainData();
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : "X claim failed");
    } finally {
      setBusy(false);
    }
  }

  async function handleLockTokens() {
    if (!active?.token) return;
    const amt = parseEther(lockAmount || "0");
    if (amt <= 0n) return;
    if (active.isDemo || !isLiveChain) {
      setArenas((prev) => prev.map((a) => (a.index === active.index ? { ...a, userTokenBalance: a.userTokenBalance > amt ? a.userTokenBalance - amt : 0n } : a)));
      notify.success(`Locked ${lockAmount} $${active.symbol} in FlapTokenLocker`);
      return;
    }
    if (!(await requireWalletOnTestnet()) || !wallet.address || busy) return;
    setBusy(true);
    setErrorMsg(null);
    try {
      const tHandle = await sdk.resolveContract("arena-token", [active.launcher]);
      const allowance = await sdk.readContract<bigint>({ contract: tHandle, abi: TokenABI, functionName: "allowance", args: [wallet.address, TOKEN_LOCKER_ADDRESS] });
      if (allowance < amt) {
        const appSim = await sdk.simulateContract({ contract: tHandle, abi: TokenABI, functionName: "approve", args: [TOKEN_LOCKER_ADDRESS, amt] });
        const appHash = await sdk.writeContract(appSim.request);
        const appRc = await sdk.waitForTx(appHash);
        if (appRc.status !== "success") throw new Error("Approve reverted");
      }
      const unlockAt = BigInt(nowSec + 3600);
      const lockSim = await sdk.simulateContract({
        address: TOKEN_LOCKER_ADDRESS,
        abi: LockerABI,
        functionName: "lock",
        args: [{ taxToken: active.token, beneficiary: wallet.address, amount: amt, schedule: { tgeDate: unlockAt, tgeBps: 10_000, cycle: 0n, cycleBps: 0 } }],
      });
      const lockHash = await sdk.writeContract(lockSim.request);
      const lockRc = await sdk.waitForTx(lockHash);
      if (lockRc.status !== "success") throw new Error("Lock reverted");
      notify.success(`Locked ${lockAmount} $${active.symbol}`);
      await loadChainData();
    } catch (err) {
      setErrorMsg(handleTxError(err, { userRejected: "Rejected", walletDisconnected: "Connect wallet", insufficientFunds: "Low funds", simulationFailed: "Simulation failed", reverted: "Reverted", unknown: "Lock failed" }));
    } finally {
      setBusy(false);
    }
  }

  async function handleDeployForge() {
    const cleanHandle = forgeHandle.trim().replace(/^@/, "").toLowerCase();
    if (!/^[a-z0-9_]{1,32}$/.test(cleanHandle)) {
      setErrorMsg("X handle must be lowercase a-z, 0-9, _");
      return;
    }
    if (!isLiveChain) {
      const newIdx = arenas.length;
      const demoNew: ArenaItem = {
        ...buildDemoArenas(nowSec)[1],
        index: newIdx,
        name: forgeName || "New Bounty",
        symbol: (forgeSymbol || "NEW").toUpperCase(),
        targetXHandle: cleanHandle,
        targetRaise: parseEther(forgeTarget || "0.1"),
        raised: 0n,
        saleDeadline: BigInt(nowSec + Number(forgeSaleSec || "600")),
        claimDuration: BigInt(forgeClaimSec || "120"),
        taxRateBps: Number(forgeTaxBps || "500"),
        contributorsCount: 0n,
        contributors: [],
        userContribution: 0n,
      };
      setArenas((prev) => [demoNew, ...prev]);
      setSelectedIndex(0);
      setScreen("prelaunch");
      notify.success(`Deployed $${demoNew.symbol} for @${cleanHandle} (Preview)`);
      return;
    }
    if (!(await requireWalletOnTestnet()) || busy) return;
    setBusy(true);
    setErrorMsg(null);
    try {
      const saltFee = await sdk.readContract<bigint>({ address: PORTAL_ADDRESS, abi: PortalABI, functionName: "SALT_LOCK_FEE" });
      const { salt } = mineVanitySalt(`${cleanHandle}:${forgeSymbol}:${nowSec}`);
      const encoded = encodeAbiParameters(
        [
          {
            type: "tuple",
            components: [
              { name: "name", type: "string" },
              { name: "symbol", type: "string" },
              { name: "meta", type: "string" },
              { name: "salt", type: "bytes32" },
              { name: "targetXHandle", type: "string" },
              { name: "targetRaise", type: "uint256" },
              { name: "saleDuration", type: "uint256" },
              { name: "claimDuration", type: "uint256" },
              { name: "vaultFactory", type: "address" },
              { name: "taxRateBps", type: "uint16" },
            ],
          },
        ],
        [
          {
            name: forgeName.trim(),
            symbol: forgeSymbol.trim().toUpperCase(),
            meta: "ipfs://bafkreig4y5nwb4izyilbbmiydumvkld446d4k7j4ohg3x3q2lfel3fo4yq",
            salt,
            targetXHandle: cleanHandle,
            targetRaise: parseEther(forgeTarget),
            saleDuration: BigInt(forgeSaleSec),
            claimDuration: BigInt(forgeClaimSec),
            vaultFactory: CLAIM_ARENA_VAULT_FACTORY_ADDRESS,
            taxRateBps: Number(forgeTaxBps),
          },
        ],
      );
      const sim = await sdk.simulateContract({
        address: PORTAL_ADDRESS,
        abi: PortalABI,
        functionName: "newLauncher",
        args: [CLAIM_ARENA_FACTORY_ADDRESS, encoded],
        value: saltFee,
      });
      const hash = await sdk.writeContract(sim.request);
      const receipt = await sdk.waitForTx(hash);
      if (receipt.status !== "success") throw new Error("Deploy reverted");
      notify.success(`Launcher deployed for @${cleanHandle}`);
      await loadChainData();
      setScreen("prelaunch");
    } catch (err) {
      setErrorMsg(handleTxError(err, { userRejected: "Rejected", walletDisconnected: "Connect wallet", insufficientFunds: "Low tBNB", simulationFailed: "Simulation failed", reverted: "Reverted", unknown: "Deploy failed" }));
    } finally {
      setBusy(false);
    }
  }

  const secondsToLoot = active && active.creatorClaimDeadline > 0n ? Math.max(0, Number(active.creatorClaimDeadline) - nowSec) : 0;
  const pct = active && active.targetRaise > 0n ? Math.min(100, Number((active.raised * 100n) / active.targetRaise)) : 0;

  return (
    <div className="min-h-screen w-full bg-[#07090d] text-white pb-20 md:pb-8">
      {/* Top Navbar */}
      <header className="sticky top-0 z-30 border-b border-white/10 bg-[#0d1118]/95 backdrop-blur px-4 py-3">
        <div className="mx-auto flex max-w-7xl items-center justify-between gap-3">
          <div className="flex items-center gap-4">
            <button type="button" onClick={() => setScreen("lobby")} className="flex items-center gap-2 text-left">
              <span className="flex h-9 w-9 items-center justify-center rounded-xl bg-gradient-to-br from-amber-500 to-orange-600 text-base shadow">
                <Swords className="h-4 w-4 text-black" />
              </span>
              <span>
                <span className="block text-sm font-extrabold tracking-tight">ClaimArena</span>
                <span className="block text-[11px] font-medium text-emerald-400">● BSC Testnet · 97</span>
              </span>
            </button>
            <nav className="hidden md:flex items-center gap-1">
              <Button size="sm" variant={screen === "lobby" ? "default" : "ghost"} onClick={() => setScreen("lobby")}>Lobby</Button>
              <Button size="sm" variant={["prelaunch", "claim", "shill"].includes(screen) ? "default" : "ghost"} onClick={() => setScreen(active?.launched ? "claim" : "prelaunch")}>Arena</Button>
              <Button size="sm" variant={screen === "forge" ? "default" : "ghost"} onClick={() => setScreen("forge")}>Forge</Button>
            </nav>
          </div>

          <div className="flex items-center gap-2">
            <span className={`hidden sm:inline-flex rounded-full border px-2.5 py-1 text-xs font-semibold ${isLiveChain ? "border-emerald-500/40 bg-emerald-500/15 text-emerald-400" : "border-amber-500/40 bg-amber-500/15 text-amber-400"}`}>
              {isLiveChain ? "On-Chain Live" : "Preview Mode"}
            </span>
            <Button size="sm" variant="outline" onClick={() => void loadChainData()} disabled={loading}>
              <RefreshCw className={`h-3.5 w-3.5 ${loading ? "animate-spin" : ""}`} />
            </Button>
            {!wallet.isConnected ? (
              <Button size="sm" onClick={() => wallet.connect()}>Connect</Button>
            ) : wallet.isWrongNetwork ? (
              <Button size="sm" variant="destructive" onClick={() => void wallet.switchChain()}>Switch to 97</Button>
            ) : (
              <span className="rounded-lg border border-white/15 bg-black/50 px-3 py-1.5 font-mono text-xs font-semibold">
                {shortAddr(wallet.address)}
              </span>
            )}
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-7xl space-y-5 p-4 md:p-6">
        {!isLiveChain ? (
          <Alert tone="warning">
            Factory address is in preview mode. Deploy via DeployClaimArena.s.sol and update VaultABI.ts + manifest.json for live BSC Testnet writes.
          </Alert>
        ) : null}
        {errorMsg ? <Alert tone="danger">{errorMsg}</Alert> : null}

        {/* SCREEN 1: ARENA LOBBY */}
        {screen === "lobby" ? (
          <div className="space-y-5">
            <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
              <Metric label="Unclaimed Bounties" value={`$${formatTokenAmount(globalStats.unclaimed, 18)}`} hint="tUSDT (VaultEX)" />
              <Metric label="Active Arenas" value={String(globalStats.activeCount)} hint="Pool Launch" />
              <Metric label="Shill Paid" value={`$${formatTokenAmount(globalStats.shillPaid, 18)}`} hint="X Verifier" />
              <Metric label="Vaults Looted" value={`$${formatTokenAmount(globalStats.looted, 18)}`} hint="Token Locker" />
            </div>

            <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div className="flex items-center gap-2 overflow-x-auto pb-1">
                {(["all", "summoning", "clock", "claimed", "looted"] as const).map((tab) => (
                  <button
                    key={tab}
                    type="button"
                    onClick={() => setFilter(tab)}
                    className={`shrink-0 rounded-full border px-3.5 py-1.5 text-xs font-bold capitalize transition ${filter === tab ? "border-amber-400 bg-amber-400 text-black" : "border-white/10 bg-[#11161f] text-white/70 hover:text-white"}`}
                  >
                    {tab === "all" ? "All" : tab === "clock" ? "Claim Clock" : tab}
                  </button>
                ))}
              </div>
              <Button size="sm" onClick={() => setScreen("forge")}>
                <Wrench className="mr-1.5 h-3.5 w-3.5" /> + New Arena
              </Button>
            </div>

            <div className="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-3">
              {filteredArenas.map((item) => {
                const itemPct = item.targetRaise > 0n ? Math.min(100, Number((item.raised * 100n) / item.targetRaise)) : 0;
                const itemSec = item.creatorClaimDeadline > 0n ? Math.max(0, Number(item.creatorClaimDeadline) - nowSec) : 0;
                const statusLabel = !item.launched ? "SUMMON" : item.vaultStatus === 0 ? "CLOCK" : item.vaultStatus === 1 ? "CLAIMED" : "LOOTED";
                const statusTone = !item.launched ? "neutral" : item.vaultStatus === 0 ? "warning" : item.vaultStatus === 1 ? "success" : "danger";
                return (
                  <Card key={item.launcher} className="border-white/10 bg-[#11161f]">
                    <CardHeader className="pb-3">
                      <div className="flex items-start justify-between gap-2">
                        <div>
                          <CardTitle className="text-base font-extrabold">${item.symbol} <span className="font-mono text-xs font-normal text-white/60">@{item.targetXHandle}</span></CardTitle>
                          <p className="mt-0.5 text-xs text-white/60">
                            {item.launched ? `LP Burned · ${item.taxRateBps / 100}% Tax` : `Target ${formatEther(item.targetRaise)} tBNB · ${item.taxRateBps / 100}% Tax`}
                          </p>
                        </div>
                        <StatusBadge tone={statusTone}>{statusLabel}</StatusBadge>
                      </div>
                    </CardHeader>
                    <CardContent className="space-y-3">
                      {!item.launched ? (
                        <div className="space-y-1.5">
                          <div className="flex justify-between text-xs font-semibold">
                            <span>Progress</span>
                            <span className="font-mono text-cyan-400">{formatEther(item.raised)} / {formatEther(item.targetRaise)} tBNB</span>
                          </div>
                          <div className="h-2.5 w-full overflow-hidden rounded-full bg-black/50">
                            <div className="h-full bg-gradient-to-r from-cyan-400 to-emerald-400" style={{ width: `${itemPct}%` }} />
                          </div>
                        </div>
                      ) : (
                        <div className="flex items-center justify-between rounded-xl border border-white/10 bg-black/40 p-3">
                          <div>
                            <div className="text-[11px] text-white/55">{item.vaultStatus === 2 ? "Loot Pool (65%)" : "Bounty (65%)"}</div>
                            <div className="font-mono text-lg font-extrabold text-amber-400">
                              ${formatTokenAmount(item.vaultStatus === 2 ? item.lootPendingStableUsd : item.creatorEscrowUsd, 18)}
                            </div>
                          </div>
                          <div className="text-right">
                            <div className="text-[11px] text-white/55">{item.vaultStatus === 0 ? "Loot In" : "Dock"}</div>
                            <div className="font-mono text-sm font-bold text-rose-400">
                              {item.vaultStatus === 0 ? formatClock(itemSec) : `${formatTokenAmount(item.dockReserveBalance, 18)}`}
                            </div>
                          </div>
                        </div>
                      )}

                      <div className="grid grid-cols-3 gap-2 text-center text-xs">
                        <div className="rounded-lg border border-white/10 bg-black/30 p-2">
                          <div className="text-[11px] text-white/55">Shill Pool</div>
                          <div className="font-mono font-bold text-cyan-400">${formatTokenAmount(item.shillPoolUsd, 18)}</div>
                        </div>
                        <div className="rounded-lg border border-white/10 bg-black/30 p-2">
                          <div className="text-[11px] text-white/55">Summoners</div>
                          <div className="font-mono font-bold">{item.contributorsCount.toString()}</div>
                        </div>
                        <div className="rounded-lg border border-white/10 bg-black/30 p-2">
                          <div className="text-[11px] text-white/55">Tax BNB</div>
                          <div className="font-mono font-bold text-emerald-400">{formatEther(item.totalNativeRecognized)}</div>
                        </div>
                      </div>

                      <Button
                        className="w-full"
                        onClick={() => {
                          setSelectedIndex(item.index);
                          setScreen(item.launched ? "claim" : "prelaunch");
                        }}
                      >
                        {item.launched ? "Open Arena →" : "Join Summon →"}
                      </Button>
                    </CardContent>
                  </Card>
                );
              })}
            </div>
          </div>
        ) : null}

        {/* BATTLEFIELD HUD (Screens 2, 3, 4) */}
        {active && ["prelaunch", "claim", "shill"].includes(screen) ? (
          <div className="space-y-5">
            {/* Command HUD */}
            <Card className="border-white/10 bg-[#11161f]">
              <CardContent className="space-y-4 p-4">
                <div className="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
                  <div className="flex items-center gap-3">
                    <div className="flex h-11 w-11 items-center justify-center rounded-xl bg-gradient-to-br from-amber-500 to-rose-500 text-sm font-black text-black">
                      {active.symbol.slice(0, 3)}
                    </div>
                    <div>
                      <div className="flex flex-wrap items-center gap-2">
                        <h1 className="text-base font-extrabold">${active.symbol}</h1>
                        <span className="font-mono text-xs text-white/60">@{active.targetXHandle}</span>
                        <StatusBadge tone={!active.launched ? "neutral" : active.vaultStatus === 0 ? "warning" : active.vaultStatus === 1 ? "success" : "danger"}>
                          {!active.launched ? "SUMMONING" : active.vaultStatus === 0 ? "CLAIM CLOCK" : active.vaultStatus === 1 ? "CLAIMED" : "VAULT LOOTED"}
                        </StatusBadge>
                      </div>
                      <div className="mt-1 flex flex-wrap items-center gap-2 font-mono text-xs text-white/55">
                        <span>Launcher {shortAddr(active.launcher)}</span>
                        <CopyButton value={active.launcher} />
                        {active.vault ? (
                          <a href={`${BSCSCAN_BASE}/address/${active.vault}`} target="_blank" rel="noreferrer" className="inline-flex items-center gap-1 text-emerald-400 hover:underline">
                            Vault {shortAddr(active.vault)} <ExternalLink className="h-3 w-3" />
                          </a>
                        ) : null}
                      </div>
                    </div>
                  </div>

                  <div className="flex items-center gap-1.5 overflow-x-auto pb-1">
                    <Button size="sm" variant={screen === "prelaunch" ? "default" : "outline"} onClick={() => setScreen("prelaunch")}>⚔️ Summon</Button>
                    <Button size="sm" variant={screen === "claim" ? "default" : "outline"} onClick={() => setScreen("claim")}>⏳ Claim / Loot</Button>
                    <Button size="sm" variant={screen === "shill" ? "default" : "outline"} onClick={() => setScreen("shill")}>📣 Shill & Locker</Button>
                  </div>
                </div>

                {/* Full Telemetry Strip */}
                <div className="grid grid-cols-2 gap-2 md:grid-cols-6">
                  <div className="rounded-xl border border-white/10 bg-black/40 p-2.5">
                    <div className="text-[11px] text-white/55">DEX Pool</div>
                    <div className="text-xs font-bold text-emerald-400">{active.launched ? "LP Burned 🔥" : "Pending"}</div>
                  </div>
                  <div className="rounded-xl border border-white/10 bg-black/40 p-2.5">
                    <div className="text-[11px] text-white/55">Tax / Launch Fee</div>
                    <div className="text-xs font-bold">{active.taxRateBps / 100}% / {active.launchFeeBps / 100}%</div>
                  </div>
                  <div className="rounded-xl border border-white/10 bg-black/40 p-2.5">
                    <div className="text-[11px] text-white/55">Creator (65%)</div>
                    <div className="font-mono text-xs font-bold text-amber-400">${formatTokenAmount(active.creatorEscrowUsd, 18)}</div>
                  </div>
                  <div className="rounded-xl border border-white/10 bg-black/40 p-2.5">
                    <div className="text-[11px] text-white/55">Shill (25%)</div>
                    <div className="font-mono text-xs font-bold text-cyan-400">${formatTokenAmount(active.shillPoolUsd, 18)}</div>
                  </div>
                  <div className="rounded-xl border border-white/10 bg-black/40 p-2.5">
                    <div className="text-[11px] text-white/55">Platform (10%)</div>
                    <div className="font-mono text-xs font-bold text-emerald-400">${formatTokenAmount(active.platformTotalUsd, 18)}</div>
                  </div>
                  <div className="rounded-xl border border-white/10 bg-black/40 p-2.5">
                    <div className="text-[11px] text-white/55">Token Dock</div>
                    <div className="font-mono text-xs font-bold">{formatTokenAmount(active.dockReserveBalance, 18)}</div>
                  </div>
                </div>
              </CardContent>
            </Card>

            {/* SCREEN 2: PRE-LAUNCH SUMMON */}
            {screen === "prelaunch" ? (
              <div className="grid grid-cols-1 gap-5 lg:grid-cols-12">
                <Card className="border-white/10 bg-[#11161f] lg:col-span-7">
                  <CardHeader>
                    <CardTitle className="flex items-center justify-between text-base">
                      <span className="flex items-center gap-2"><Flame className="h-4 w-4 text-cyan-400" /> Summon Pool</span>
                      <span className="font-mono text-xs text-white/60">{pct}%</span>
                    </CardTitle>
                  </CardHeader>
                  <CardContent className="space-y-4">
                    <div className="rounded-xl border border-white/10 bg-black/40 p-4 space-y-2.5">
                      <div className="flex items-end justify-between">
                        <div className="font-mono text-2xl font-black text-cyan-400">
                          {formatEther(active.raised)} <span className="text-sm text-white/55">/ {formatEther(active.targetRaise)} tBNB</span>
                        </div>
                        <span className="font-mono text-xs text-white/60">Your Stake: {formatEther(active.userContribution)} tBNB</span>
                      </div>
                      <div className="h-3.5 w-full overflow-hidden rounded-full bg-black/60">
                        <div className="h-full bg-gradient-to-r from-cyan-400 to-emerald-400 transition-all" style={{ width: `${pct}%` }} />
                      </div>
                      <div className="flex justify-between text-xs text-white/55">
                        <span>Pool (98%): {(Number(formatEther(active.targetRaise)) * 0.98).toFixed(4)} tBNB</span>
                        <span>Fee (2%): {(Number(formatEther(active.targetRaise)) * 0.02).toFixed(4)} tBNB</span>
                      </div>
                    </div>

                    {!active.launched ? (
                      <div className="grid grid-cols-3 gap-2">
                        <Button variant="outline" disabled={busy} onClick={() => void handleContribute("0.05")}>+0.05 tBNB</Button>
                        <Button variant="outline" disabled={busy} onClick={() => void handleContribute("0.1")}>+0.10 tBNB</Button>
                        <Button disabled={busy} onClick={() => void handleContribute("0.25")}>+0.25 tBNB</Button>
                      </div>
                    ) : (
                      <div className="grid grid-cols-2 gap-2">
                        <Button disabled={busy} onClick={() => void handleLauncherAction("claim")}>Claim 35% Tokens ({formatTokenAmount(active.userClaimableTokens, 18)})</Button>
                        <Button variant="outline" onClick={() => setScreen("claim")}>Open Vault Clock →</Button>
                      </div>
                    )}

                    {!active.launched ? (
                      <Button variant="ghost" className="w-full border border-white/10" disabled={busy} onClick={() => void handleLauncherAction("refund")}>
                        Refund tBNB (After Deadline If Missed)
                      </Button>
                    ) : null}
                  </CardContent>
                </Card>

                <Card className="border-white/10 bg-[#11161f] lg:col-span-5">
                  <CardHeader>
                    <CardTitle className="flex items-center justify-between text-sm">
                      <span className="flex items-center gap-2"><Trophy className="h-4 w-4 text-amber-400" /> Summoner Leaderboard</span>
                      <span className="text-xs font-normal text-white/55">{active.contributorsCount.toString()} Players</span>
                    </CardTitle>
                  </CardHeader>
                  <CardContent className="space-y-2">
                    {active.contributors.length === 0 ? (
                      <p className="text-xs text-white/55">No contributions yet.</p>
                    ) : (
                      active.contributors.map((c, idx) => (
                        <div key={`${c.address}-${idx}`} className={`flex items-center justify-between rounded-xl border p-2.5 text-xs ${idx === 0 ? "border-amber-500/40 bg-amber-500/10" : "border-white/10 bg-black/30"}`}>
                          <div className="flex items-center gap-2">
                            <span className={`font-black ${idx === 0 ? "text-amber-400" : "text-white/60"}`}>#{idx + 1}</span>
                            <span className="font-mono">{shortAddr(c.address)}</span>
                            {idx === 0 ? <span className="rounded bg-amber-500/20 px-1.5 py-0.5 text-[10px] font-bold text-amber-400">MVP</span> : null}
                          </div>
                          <span className="font-mono font-bold">{formatEther(c.amount)} tBNB</span>
                        </div>
                      ))
                    )}
                  </CardContent>
                </Card>
              </div>
            ) : null}

            {/* SCREEN 3: CLAIM OR LOOT */}
            {screen === "claim" ? (
              <div className="grid grid-cols-1 gap-5 lg:grid-cols-12">
                <Card className="border-white/10 bg-[#11161f] lg:col-span-7">
                  <CardHeader>
                    <CardTitle className="flex items-center justify-between text-base">
                      <span className="flex items-center gap-2"><Timer className="h-4 w-4 text-amber-400" /> Claim or Loot</span>
                      <Button size="sm" variant="outline" disabled={busy} onClick={() => void handleVaultAction("expireIfDeadlinePassed")}>
                        Trigger Loot Fallback
                      </Button>
                    </CardTitle>
                  </CardHeader>
                  <CardContent className="space-y-4">
                    <div className="rounded-2xl border border-white/10 bg-black/40 p-5 text-center space-y-2">
                      {active.vaultStatus === 0 ? (
                        <>
                          <div className="text-xs font-bold uppercase tracking-wider text-amber-400">@{active.targetXHandle} Bounty</div>
                          <div className="font-mono text-3xl font-black text-amber-400">${formatTokenAmount(active.creatorEscrowUsd, 18)} <span className="text-sm text-white/55">tUSDT</span></div>
                          <div className="text-xs text-white/55">+ {formatTokenAmount(active.dockReserveBalance, 18)} ${active.symbol} Dock Reserve</div>
                          <div className="pt-2">
                            <span className="inline-block rounded-xl border border-rose-500/30 bg-rose-500/10 px-4 py-2">
                              <span className="block text-[11px] text-white/60">Loot Countdown</span>
                              <span className="font-mono text-2xl font-black text-rose-400">{formatClock(secondsToLoot)}</span>
                            </span>
                          </div>
                        </>
                      ) : active.vaultStatus === 1 ? (
                        <>
                          <Crown className="mx-auto h-8 w-8 text-emerald-400" />
                          <div className="text-xl font-black text-emerald-400">CREATOR CLAIMED</div>
                          <div className="text-xs text-white/60">@{active.targetXHandle} verified via X General Verifier</div>
                        </>
                      ) : (
                        <>
                          <ShieldAlert className="mx-auto h-8 w-8 text-rose-400" />
                          <div className="text-xl font-black text-rose-400">VAULT LOOTED!</div>
                          <div className="font-mono text-lg font-bold text-emerald-400">${formatTokenAmount(active.lootPendingStableUsd, 18)} → Token Locker</div>
                          <div className="flex flex-wrap justify-center gap-2 pt-2">
                            <Button size="sm" variant="outline" disabled={busy} onClick={() => void handleVaultAction("convertLootToWbnb")}>1. Convert Loot → WBNB</Button>
                            <Button size="sm" disabled={busy} onClick={() => void handleVaultAction("flushLootDividends")}>2. Flush Dividends</Button>
                          </div>
                        </>
                      )}
                    </div>

                    {/* X Verifier Creator Claim Box */}
                    <div className="rounded-xl border border-white/10 bg-black/30 p-4 space-y-3">
                      <div className="flex items-center justify-between text-xs font-bold">
                        <span>Creator X Verifier</span>
                        <span className="text-white/55">On-Chain Oracle</span>
                      </div>
                      <div className="flex items-center justify-between gap-2 rounded-lg border border-white/10 bg-black/50 p-2.5 font-mono text-xs">
                        <span className="truncate">{active.expectedCreatorSub || "Connect wallet to view required tweet text"}</span>
                        {active.expectedCreatorSub ? <CopyButton value={active.expectedCreatorSub} /> : null}
                      </div>
                      <div className="flex flex-col gap-2 sm:flex-row">
                        <input
                          value={tweetInput}
                          onChange={(e) => setTweetInput(e.target.value)}
                          placeholder="Paste X post URL or Tweet ID..."
                          className="flex-1 rounded-xl border border-white/15 bg-black/60 px-3 py-2 font-mono text-xs text-white placeholder:text-white/35"
                        />
                        <Button disabled={busy || active.vaultStatus !== 0} onClick={() => void handleXRelayClaim("creator")}>
                          Verify & Claim 65%
                        </Button>
                      </div>
                    </div>
                  </CardContent>
                </Card>

                {/* VaultEX Revenue Split */}
                <Card className="border-white/10 bg-[#11161f] lg:col-span-5">
                  <CardHeader>
                    <CardTitle className="flex items-center justify-between text-sm">
                      <span className="flex items-center gap-2"><Coins className="h-4 w-4 text-emerald-400" /> VaultEX Split</span>
                      <Button size="sm" variant="outline" disabled={busy} onClick={() => void handleVaultAction("convertTaxToStable")}>
                        Convert BNB Tax
                      </Button>
                    </CardTitle>
                  </CardHeader>
                  <CardContent className="space-y-3">
                    <div className="flex h-3.5 w-full overflow-hidden rounded-full border border-white/10">
                      <div className="bg-amber-400" style={{ width: "65%" }} />
                      <div className="bg-cyan-400" style={{ width: "25%" }} />
                      <div className="bg-emerald-400" style={{ width: "10%" }} />
                    </div>
                    <div className="space-y-2 text-xs">
                      <div className="flex justify-between rounded-lg border border-white/10 bg-black/30 p-2.5">
                        <span className="flex items-center gap-2"><span className="h-2.5 w-2.5 rounded-full bg-amber-400" /> Creator (65%)</span>
                        <b className="font-mono">${formatTokenAmount(active.creatorEscrowUsd, 18)}</b>
                      </div>
                      <div className="flex justify-between rounded-lg border border-white/10 bg-black/30 p-2.5">
                        <span className="flex items-center gap-2"><span className="h-2.5 w-2.5 rounded-full bg-cyan-400" /> Shill Arena (25%)</span>
                        <b className="font-mono">${formatTokenAmount(active.shillPoolUsd, 18)}</b>
                      </div>
                      <div className="flex justify-between rounded-lg border border-white/10 bg-black/30 p-2.5">
                        <span className="flex items-center gap-2"><span className="h-2.5 w-2.5 rounded-full bg-emerald-400" /> Protocol (10%)</span>
                        <b className="font-mono">${formatTokenAmount(active.platformTotalUsd, 18)}</b>
                      </div>
                    </div>
                    <div className="rounded-xl border border-white/10 bg-black/30 p-3 text-xs space-y-1">
                      <div className="flex justify-between"><span className="text-white/55">Tax BNB Recognized</span><b className="font-mono">{formatEther(active.totalNativeRecognized)} tBNB</b></div>
                      <div className="flex justify-between"><span className="text-white/55">Loot WBNB Ready</span><b className="font-mono">{formatEther(active.lootWbnbReady)} WBNB</b></div>
                      <div className="flex justify-between"><span className="text-white/55">Dividends Flushed</span><b className="font-mono text-emerald-400">{formatEther(active.totalLootDividendsFlushed)} WBNB</b></div>
                    </div>
                  </CardContent>
                </Card>
              </div>
            ) : null}

            {/* SCREEN 4: SHILL ARENA & LOCKER */}
            {screen === "shill" ? (
              <div className="grid grid-cols-1 gap-5 lg:grid-cols-12">
                <Card className="border-white/10 bg-[#11161f] lg:col-span-6">
                  <CardHeader>
                    <CardTitle className="flex items-center justify-between text-base">
                      <span className="flex items-center gap-2"><Megaphone className="h-4 w-4 text-cyan-400" /> Shill Arena (25%)</span>
                      <span className="font-mono text-xs text-cyan-400">${formatTokenAmount(active.shillPoolUsd, 18)}</span>
                    </CardTitle>
                  </CardHeader>
                  <CardContent className="space-y-3">
                    <div className="rounded-xl border border-white/10 bg-black/30 p-3 text-xs space-y-1">
                      <div className="flex justify-between"><span>Reward / Post</span><b className="text-cyan-400">${formatTokenAmount(active.shillRewardUsd || parseEther("10"), 18)} tUSDT</b></div>
                      <div className="flex items-center justify-between gap-2 pt-1">
                        <span className="truncate font-mono text-white/70">{active.expectedShillSub || "Connect wallet"}</span>
                        {active.expectedShillSub ? <CopyButton value={active.expectedShillSub} /> : null}
                      </div>
                    </div>
                    <input
                      value={shillTweetInput}
                      onChange={(e) => setShillTweetInput(e.target.value)}
                      placeholder="Paste your X promo post URL or Tweet ID..."
                      className="w-full rounded-xl border border-white/15 bg-black/60 px-3 py-2.5 font-mono text-xs text-white placeholder:text-white/35"
                    />
                    <Button className="w-full" disabled={busy} onClick={() => void handleXRelayClaim("shill")}>
                      Verify X & Claim Shill Bounty
                    </Button>
                    <div className="space-y-1.5 border-t border-white/10 pt-3 text-xs">
                      <div className="font-bold">Shill Raiders</div>
                      {active.shillRecords.length === 0 ? (
                        <div className="text-white/55">No shill claims yet.</div>
                      ) : (
                        active.shillRecords.map((r, i) => (
                          <div key={`${r.claimer}-${i}`} className="flex justify-between rounded-lg bg-black/30 p-2">
                            <span className="font-mono">@{r.xHandle}</span>
                            <span className="font-mono font-bold text-cyan-400">${formatTokenAmount(r.amountUsd, 18)}</span>
                          </div>
                        ))
                      )}
                    </div>
                  </CardContent>
                </Card>

                <Card className="border-white/10 bg-[#11161f] lg:col-span-6">
                  <CardHeader>
                    <CardTitle className="flex items-center justify-between text-base">
                      <span className="flex items-center gap-2"><Lock className="h-4 w-4 text-emerald-400" /> FlapTokenLocker</span>
                      <StatusBadge tone={active.vaultStatus === 2 ? "success" : "warning"}>
                        {active.vaultStatus === 2 ? "LOOT ACTIVE" : "PENDING CLOCK"}
                      </StatusBadge>
                    </CardTitle>
                  </CardHeader>
                  <CardContent className="space-y-3">
                    <div className="grid grid-cols-2 gap-3">
                      <Metric label={`Your $${active.symbol}`} value={formatTokenAmount(active.userTokenBalance, 18)} />
                      <Metric label="Loot Pool" value={`${formatEther(active.totalLootDividendsFlushed)} WBNB`} />
                    </div>
                    <div className="flex gap-2">
                      <input
                        value={lockAmount}
                        onChange={(e) => setLockAmount(e.target.value)}
                        placeholder="Amount to lock"
                        className="flex-1 rounded-xl border border-white/15 bg-black/60 px-3 py-2 font-mono text-xs text-white"
                      />
                      <Button disabled={busy} onClick={() => void handleLockTokens()}>Lock Tokens</Button>
                    </div>
                    <a
                      href={`${BSCSCAN_BASE}/address/${TOKEN_LOCKER_ADDRESS}`}
                      target="_blank"
                      rel="noreferrer"
                      className="inline-flex items-center gap-1 text-xs text-emerald-400 hover:underline"
                    >
                      FlapTokenLocker {shortAddr(TOKEN_LOCKER_ADDRESS)} <ExternalLink className="h-3 w-3" />
                    </a>
                  </CardContent>
                </Card>
              </div>
            ) : null}
          </div>
        ) : null}

        {/* SCREEN 5: SUMMON FORGE */}
        {screen === "forge" ? (
          <div className="grid grid-cols-1 gap-5 lg:grid-cols-12">
            <Card className="border-white/10 bg-[#11161f] lg:col-span-7">
              <CardHeader>
                <CardTitle className="text-lg font-extrabold">🛠️ Summon Forge</CardTitle>
              </CardHeader>
              <CardContent className="space-y-4">
                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 text-xs">
                  <label className="space-y-1">
                    <span className="font-semibold text-white/75">Target @Handle (lowercase)</span>
                    <input value={forgeHandle} onChange={(e) => setForgeHandle(e.target.value)} className="w-full rounded-xl border border-white/15 bg-black/60 px-3 py-2.5 font-mono text-white" />
                  </label>
                  <label className="space-y-1">
                    <span className="font-semibold text-white/75">Token Name</span>
                    <input value={forgeName} onChange={(e) => setForgeName(e.target.value)} className="w-full rounded-xl border border-white/15 bg-black/60 px-3 py-2.5 text-white" />
                  </label>
                  <label className="space-y-1">
                    <span className="font-semibold text-white/75">Symbol</span>
                    <input value={forgeSymbol} onChange={(e) => setForgeSymbol(e.target.value)} className="w-full rounded-xl border border-white/15 bg-black/60 px-3 py-2.5 font-mono text-white" />
                  </label>
                  <label className="space-y-1">
                    <span className="font-semibold text-white/75">Target tBNB</span>
                    <input value={forgeTarget} onChange={(e) => setForgeTarget(e.target.value)} className="w-full rounded-xl border border-white/15 bg-black/60 px-3 py-2.5 font-mono text-white" />
                  </label>
                  <label className="space-y-1">
                    <span className="font-semibold text-white/75">Fundraise Seconds</span>
                    <input value={forgeSaleSec} onChange={(e) => setForgeSaleSec(e.target.value)} className="w-full rounded-xl border border-white/15 bg-black/60 px-3 py-2.5 font-mono text-white" />
                  </label>
                  <label className="space-y-1">
                    <span className="font-semibold text-white/75">Claim Clock Seconds</span>
                    <input value={forgeClaimSec} onChange={(e) => setForgeClaimSec(e.target.value)} className="w-full rounded-xl border border-white/15 bg-black/60 px-3 py-2.5 font-mono text-white" />
                  </label>
                </div>
                <div className="flex flex-wrap gap-2 text-xs">
                  <Button size="sm" variant="outline" onClick={() => { setForgeTarget("0.1"); setForgeSaleSec("600"); setForgeClaimSec("120"); }}>Preset: 2m Demo</Button>
                  <Button size="sm" variant="outline" onClick={() => { setForgeTarget("1"); setForgeSaleSec("86400"); setForgeClaimSec("604800"); }}>Preset: 7d Standard</Button>
                  <Button size="sm" variant="outline" onClick={() => setForgeTaxBps(forgeTaxBps === "500" ? "300" : "500")}>Tax: {Number(forgeTaxBps) / 100}%</Button>
                </div>
                <Button className="w-full" disabled={busy} onClick={() => void handleDeployForge()}>
                  ⚡ Deploy Launcher on BSC Testnet
                </Button>
              </CardContent>
            </Card>

            <Card className="border-white/10 bg-[#11161f] lg:col-span-5">
              <CardHeader>
                <CardTitle className="text-sm font-extrabold">📊 On-Chain Economics</CardTitle>
              </CardHeader>
              <CardContent className="space-y-2.5 text-xs">
                <div className="flex justify-between rounded-xl border border-white/10 bg-black/30 p-3"><span>DEX Pool (98% tBNB)</span><b className="text-emerald-400">Burned LP 🔥</b></div>
                <div className="flex justify-between rounded-xl border border-white/10 bg-black/30 p-3"><span>Launch Fee</span><b>2.0% tBNB</b></div>
                <div className="flex justify-between rounded-xl border border-white/10 bg-black/30 p-3"><span>Token Supply Split</span><b>50% Pool · 35% Buyers · 15% Dock</b></div>
                <div className="rounded-xl border border-white/10 bg-black/30 p-3 space-y-1">
                  <div className="font-bold">VaultEX Split (tUSDT)</div>
                  <div className="flex justify-between text-amber-400"><span>Creator Escrow</span><b>65%</b></div>
                  <div className="flex justify-between text-cyan-400"><span>Shill Arena</span><b>25%</b></div>
                  <div className="flex justify-between text-emerald-400"><span>Platform</span><b>10%</b></div>
                </div>
              </CardContent>
            </Card>
          </div>
        ) : null}
      </main>

      {/* Mobile Bottom Nav */}
      <nav className="fixed bottom-0 left-0 right-0 z-30 grid grid-cols-4 gap-1 border-t border-white/10 bg-[#0d1118]/95 px-2 py-1.5 backdrop-blur md:hidden">
        <button type="button" onClick={() => setScreen("lobby")} className={`flex flex-col items-center rounded-lg py-1 text-[11px] ${screen === "lobby" ? "font-bold text-amber-400" : "text-white/60"}`}>
          <span>🏰</span><span>Lobby</span>
        </button>
        <button type="button" onClick={() => setScreen("prelaunch")} className={`flex flex-col items-center rounded-lg py-1 text-[11px] ${screen === "prelaunch" ? "font-bold text-amber-400" : "text-white/60"}`}>
          <span>⚔️</span><span>Summon</span>
        </button>
        <button type="button" onClick={() => setScreen("claim")} className={`flex flex-col items-center rounded-lg py-1 text-[11px] ${["claim", "shill"].includes(screen) ? "font-bold text-amber-400" : "text-white/60"}`}>
          <span>⏳</span><span>Bounty</span>
        </button>
        <button type="button" onClick={() => setScreen("forge")} className={`flex flex-col items-center rounded-lg py-1 text-[11px] ${screen === "forge" ? "font-bold text-amber-400" : "text-white/60"}`}>
          <span>🛠️</span><span>Forge</span>
        </button>
      </nav>
    </div>
  );
}
