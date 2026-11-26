# Product Requirements Document (PRD): **ClaimArena** *(Creator Bounty & Viral Shill Launchpad)*

> **Hackathon Track:** FLAP – Pool Launch & Developer Infrastructure (BNB Chain)  
> **Network:** BNB Smart Chain Testnet (Chain ID: `97`)  
> **Core Stack:** FLAP Pool Launch (`LauncherFactoryBase`, `launchTaxTokenV2`, `Token Dock`) + FLAP Infra (`FlapVaultEx`, `XGeneralVerifier`, `FlapTriggerService`, `FlapTokenLocker`) + Custom Game-Style UI (`flap-vault-component-template`)  
> **Backend Requirement:** **0% Centralized Backend** (100% On-Chain Smart Contracts + FLAP Infrastructure)

---

## 1. Product Overview & Vision

**ClaimArena** is a **gamified "Launch-for-Creators" Pool Launch platform** that turns DEX token launches into a competitive **"Claim or Loot!" Bounty Hunt Arena** on BNB Smart Chain Testnet.

### Problem Statement
1. **Creators Hesitate & Curves Get Sniped:** Bonding-curve launches reward block-1 snipers and lack creator-first custody protections.
2. **Centralized Custody on Existing Creator Launchpads:** Platforms that launch tokens for X accounts rely on off-chain servers to verify handles and hold fees—and provide no fallback if the creator never claims.
3. **Opaque Launchpad UX:** Users rarely see live tax conversions, vault splits, Token Dock balances, or top contributors cleanly in one place.

### Solution
* **Permissionless Summoning:** Communities crowdfund `tBNB` to summon a token for any `@xHandle`.
* **1-Tx Pool Launch + Burned LP:** Reaching target invokes `launchTaxTokenV2()` to create the tax token, seed the V2 DEX pool, and burn LP in one transaction.
* **Stablecoin Bounty Escrow (`FlapVaultEx`):** Native BNB tax swaps via `FlapVaultEx` into Test Stablecoin (`tUSDT`) / WBNB.
* **Claim or Loot!:**
  * If `@xHandle` verifies ownership via **XGeneralVerifier** before deadline $\rightarrow$ receives **65% Stablecoin Escrow + 15% Token Dock Reserve**.
  * If the clock expires $\rightarrow$ **FlapTriggerService** transitions the vault to **LOOTED**, converting the 65% into `WBNB` dividends for **FlapTokenLocker** stakers.
  * Meanwhile, promoters earn from the **25% Shill-to-Earn Pool** via **XGeneralVerifier**.
* **Competitive Game UI + Full Telemetry:** Responsive Desktop & Mobile Arcade HUD displaying every on-chain metric cleanly in concise English.

---

## 2. FLAP Track Alignment

| Requirement / Primitive | Implementation in ClaimArena |
| :--- | :--- |
| **1. Launch through a Launcher Factory** | `ClaimArenaLauncherFactory` inherits `LauncherFactoryBase` (`"lf-v1"`) and deploys one `ClaimArenaLauncher` per campaign. |
| **2. Full Flow on BSC Testnet (`97`)** | End-to-end on Chain `97`: Create Launcher $\rightarrow$ Contribute `tBNB` $\rightarrow$ `launchTaxTokenV2()` $\rightarrow$ Vault + VaultEX + X Verifier + Trigger Service + Token Locker. |
| **3. Custom UI** | Built on `flap-vault-component-template` (`test/pool-launch-developer-preview`) as a Standalone Mini App v2 at `/claim-arena`. |
| **Zero-Backend FLAP Infra** | Uses `FlapVaultEx`, `XGeneralVerifier`, `FlapTriggerService`, `FlapTokenLocker`, and `TokenDockRouter`. |

---

## 3. Personas & Roles

1. **Summoners:** Create campaigns for `@xHandle`, contribute `tBNB` to climb the **Summoner Leaderboard**, claim 35% pro-rata tokens post-launch (or `refund()` if target missed), and lock tokens in `FlapTokenLocker`.
2. **Target Creator (`@xHandle`):** Posts the deterministic verification substring on X and claims **65% Stablecoin Escrow + 15% Token Dock Reserve** before expiry.
3. **Shill Raiders:** Post promotional tweets and verify via **XGeneralVerifier** to claim from the **25% Shill Arena Pool**.
4. **Protocol Treasury:** Collects **2% Launch Fee** (net of Trigger fee) and **10% Vault Tax Cut** settled via `FlapVaultEx`.

---

## 4. On-Chain Mechanics & Economics

### Phase 1: Campaign Creation (`ClaimArenaLauncherFactory`)
* Configurable parameters: `targetXHandle` (strictly lowercase `[a-z0-9_]{1,32}`), `name`, `symbol`, `meta`, `salt` (`0x7777` vanity suffix), `targetRaise` (`>= 0.02 tBNB`), `saleDuration`, `claimDuration` (`>= 60s` for live demos), `taxRateBps`.

### Phase 2: Crowdfund (`ClaimArenaLauncher`)
* `contribute()` accepts `tBNB`, records contributor shares, and updates the leaderboard.
* `refund()` returns 100% `tBNB` if `saleDeadline` passes with `raised < targetRaise`.

### Phase 3: Atomic Launch (`launchTaxTokenV2`)
* Triggered automatically when `raised == targetRaise`:
  1. Deducts `2%` launch fee (`launchFeeBps = 200`): pays `FlapTriggerService.getFee()` (`0.0002 tBNB`) to schedule expiry, sends remainder to `platformTreasury`.
  2. Sends `98%` `tBNB` + `500,000` tokens (`50%` supply) into `launchTaxTokenV2()` with burned LP and tracker-only `DIVIDEND` slot (`WBNB`).
  3. Pulls remaining `500,000` tokens: `350,000` (`35%`) claimable by contributors via `claim()`; `150,000` (`15%`) deposited into **FLAP Token Dock** via `ClaimArenaVault.depositCreatorReserveToDock()`.

### Phase 4: Vault Accounting & `FlapVaultEx` (`ClaimArenaVault`)
* Receives native BNB tax via `receive()` using balance-delta accounting (`totalNativeRecognized` / `totalNativeSpent`).
* `convertTaxToStable()` wraps BNB $\rightarrow$ WBNB and submits an async `FlapVaultEx.requestSwap(WBNB -> tUSDT)` intent.
* `onFlapVaultExSettled` splits settled `tUSDT`: **65% Creator Escrow** / **25% Shill Pool** / **10% Platform Treasury**.

### Phase 5: Resolution Paths
* **Path A — Creator Claim:** `claimAsCreator` / `relayCreatorClaim` checks `XGeneralVerifier` (`proof.xHandle == targetXHandle`, `tweetId > lastCreatorTweetId`, substring `claimarena:<vault>:<recipient>`) and transfers 65% `tUSDT` + 15% Token Dock reserve.
* **Path B — Shill Arena:** `claimShillBounty` / `relayShillClaim` verifies `shill:<vault>:<recipient>` once per `xId` and wallet.
* **Path C — Vault Looted (`FlapTriggerService` + `FlapTokenLocker`):** After `creatorClaimDeadline`, `trigger(requestId)` (or `expireIfDeadlinePassed()` after 60s grace) moves `creatorEscrowUsd` to `lootPendingStableUsd`. `convertLootToWbnb()` + `flushLootDividends()` swaps `tUSDT -> WBNB` via `FlapVaultEx` and deposits WBNB into `IDividend` for `FlapTokenLocker` stakers.

---

## 5. Responsive UI/UX Specification (100% English, Minimal Copy)

### 5.1 Screens
1. **Arena Lobby:** Global telemetry (`Unclaimed Bounties`, `Active Arenas`, `Shill Paid`, `Vaults Looted`), status filters, and bounty cards with live countdowns.
2. **Battlefield HUD (Pre-Launch / Claim or Loot / Shill & Locker):** Top telemetry strip (`DEX Pool`, `Tax / Fee`, `65% / 25% / 10%`, `Token Dock`), BscScan Testnet links, Summoner Leaderboard, Creator X Verifier, VaultEX Split bar, Shill Leaderboard, and `FlapTokenLocker` panel.
3. **Summon Forge:** Campaign creation form with `2m (Demo)` / `7d` presets, browser `0x7777` salt miner, and on-chain economics preview.

### 5.2 Desktop & Mobile Responsive Rules
* **Desktop (`>= 1024px`):** Multi-column HUD (action panel left, leaderboard & VaultEX telemetry right) + top navigation bar.
* **Mobile (`< 768px`):** Compact 2×2 HUD cards, horizontally scrollable tabs, thumb-friendly buttons, and fixed bottom navigation (`Lobby`, `Summon`, `Bounty`, `Forge`).

---

## 6. Acceptance Criteria
* [x] `ClaimArenaLauncherFactory` (`LauncherFactoryBase`) + `ClaimArenaVaultFactory` (`DirectLaunchVaultFactoryBase`) implemented without modifying `src/flap/`
* [x] Foundry unit & fuzz tests (`9/9`) and live BSC Testnet fork test (`1/1`) passing
* [x] Responsive English Game UI (`frontend/src/vaults/claim-arena/`) passing `typecheck`, `lint`, `vault-check`, and `next build`
* [ ] Deploy `DeployClaimArena.s.sol` on BSC Testnet (`97`), register factories on Testnet Portal, and record live E2E demo
