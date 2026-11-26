# Implementation, Test & Verification Plan — **ClaimArena** (BSC Testnet)

> End-to-end engineering and QA plan for the **FLAP Pool Launch Hackathon Track** on **BNB Smart Chain Testnet (Chain ID: `97`)**.

---

## Phase 0: Environment & FLAP Reference Inspection
* **Tooling:** Foundry (`forge`, `cast`, `anvil`) for contracts + Node.js 24 & Yarn 1.22 for frontend.
* **Reference Repos:**
  * `contracts/`: `https://github.com/flap-sh/FlapPoolLaunchVaultExample` (`src/flap/` kept immutable).
  * `frontend/`: `https://github.com/flap-sh/flap-vault-component-template` (`test/pool-launch-developer-preview`).
* **On-Chain Infra Verification (BSC Testnet `97`):**
  * Direct Launch Portal (`0x000042108465206185A077Edc3F3fd2b49060000`), TokenDockRouter (`0x000048E888aBf09f690a952E1b386b2D031a0000`), `FlapVaultEx` (`0xa35AE5b62bA52d91F4952EbD3eC015B87BceEF00`), `XGeneralVerifier` (`0x236C4AF8e0674fB22a139DDE4C2A518CBA819932`), `FlapTriggerService` (`0x560E9830926C9e0EB98a59c6b9902383Fc0D9Eb2`), `FlapTokenLocker` (`0x0000A8B6741441BB4Ba0DFE313a2bc7b2Cf10000`), `FlapTokenRegistry` (`0x0000e9f9F5e469f0EEC27F192B4DdDE04D4c0000`).
  * Confirmed via `cast call` on Chain `97`: `FlapTokenRegistry.allowedTokenVersions(5) == true`, `TestStablecoin` not dividend-allowlisted (`false`) so `IDividend` uses `WBNB` (`0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd`).

---

## Phase 1: Smart Contracts (`contracts/src/claim-arena/`)
1. `IClaimArenaInfra.sol` — Verified addresses (`ClaimArenaAddresses`) and FLAP Infra interfaces (`IFlapVaultEx`, `IXGeneralVerifier`, `IFlapTriggerService`, `IFlapTokenLocker`).
2. `ClaimArenaLauncherFactory.sol` — Inherits `LauncherFactoryBase` (`"lf-v1"`), validates lowercase `targetXHandle`, maintains registry, exposes `launcherAt` / `vaultOf` / `tokenOf` resolvers and `relayCreatorClaim` / `relayShillClaim` for Mini App policy compliance.
3. `ClaimArenaLauncher.sol` — Inherits `LauncherBase`, locks launch salt, handles `contribute()` / `refund()`, deducts 2% fee, calls `launchTaxTokenV2()`, deposits 15% reserve to Token Dock, schedules expiry trigger, and distributes 35% tokens pro rata via `claim()`.
4. `ClaimArenaVaultFactory.sol` & `ClaimArenaVault.sol` — Inherits `DirectLaunchVaultFactoryBase` (`"pl-v1"`) & `DirectLaunchVaultBase`, implements balance-delta native accounting, async `FlapVaultEx` swaps (`WBNB <-> tUSDT`), 65/25/10 split, `XGeneralVerifier` anti-replay claims, `FlapTriggerService` callback + grace fallback, and `IDividend` flush for `FlapTokenLocker`.

---

## Phase 2: Foundry Test & Verification (`contracts/test/claim-arena/`)
* **Unit & Fuzz Suite (`ClaimArena.t.sol` — 9/9 Passed):**
  * [x] Factory spec (`"lf-v1"`, `"pl-v1"`), `onlyHub`, `onlyGuardian`, lowercase X handle validation
  * [x] Contribute, leaderboard, deadline `refund()` & guards
  * [x] Atomic launch, 2% launch fee, Trigger fee funding, 15% Token Dock custody, 35% pro-rata claim
  * [x] Fuzz test (`257` runs) verifying zero rounding dust / exact 2% & 98% split
  * [x] Balance-delta native accounting, `FlapVaultEx` 65/25/10 split, `REFUNDED` unwrap path
  * [x] `XGeneralVerifier` creator claim, shill anti-duplicate & replay guards, and Factory relay paths
  * [x] `FlapTriggerService` expiry, loot conversion `tUSDT -> WBNB`, and `IDividend` flush
* **BSC Testnet Live-Fork Suite (`ClaimArena.BSCTest.fork.t.sol` — 1/1 Passed):**
  * [x] Real Portal `newLauncher` + `launchTaxTokenV2()`, real `TokenDockRouter` deposit, real `FlapTriggerService` scheduling, real `FlapTokenLocker` lock + `dividendContract()` verification, and live V2 DEX Router tax dispatch.

---

## Phase 3: BSC Testnet Deployment (`contracts/script/DeployClaimArena.s.sol`)
1. Run `forge script script/DeployClaimArena.s.sol:DeployClaimArena --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 --private-key $DEPLOYER_PRIVATE_KEY --broadcast --verify`.
2. Coordinate with FLAP Track team to enable the deployed Launcher & Vault factories on the BSC Testnet Portal.
3. Run live smoke transactions (Create $\rightarrow$ Contribute $\rightarrow$ Launch & Burn LP $\rightarrow$ Swap Tax $\rightarrow$ VaultEX $\rightarrow$ X Verifier $\rightarrow$ Trigger Expiry $\rightarrow$ Token Locker).

---

## Phase 4 & 5: Responsive English Frontend & Verification (`frontend/src/vaults/claim-arena/`)
* [x] Scaffolded Standalone Mini App v2 (`claim-arena`) using `useFlapSdk({ chainId: 97 })`
* [x] Implemented `VaultABI.ts`, `manifest.json` (`walletChains: [97]`, `walletContracts`, `endpoints`), `i18n.json`, and responsive Desktop & Mobile `Component.tsx`
* [x] Verified `yarn typecheck` (0 errors), `yarn lint` (0 errors), `node scripts/vault-check.mjs claim-arena` (`exit 0`), and `npx next build` (succeeded)
* [ ] Update deployed Factory addresses in `VaultABI.ts` & `manifest.json` after Phase 3 deployment and record final 3-minute live demo
