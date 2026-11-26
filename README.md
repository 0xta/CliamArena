# ClaimArena — Creator Bounty & Viral Shill Launchpad

> **FLAP Pool Launch & Developer Infrastructure Hackathon Submission (BNB Smart Chain Testnet · Chain ID `97`)**  
> Permissionless, zero-backend token launchpad where communities summon a Pool Launch token for any `@xHandle`, trade tax swaps into stablecoin escrow via **FlapVaultEx**, creators verify ownership on-chain via **XGeneralVerifier** to claim—or **FlapTriggerService** unlocks the unclaimed treasury for **FlapTokenLocker** stakers!

---

## Why ClaimArena?

Traditional bonding curves suffer from block-1 sniping and leave zero post-launch accountability when communities launch tokens for creators, builders, or memes. **ClaimArena** pairs a custom **Pool Launch Factory + Launcher + Vault** with all four **FLAP On-Chain Infrastructure** services:

1. **Launcher Factory (`LauncherFactoryBase`):** Deploys a custom `ClaimArenaLauncher` per campaign (`"lf-v1"`).
2. **1-Tx Atomic Pool Launch (`launchTaxTokenV2`):** Deducts a 2% platform launch fee, seeds 98% of raised `tBNB` + 50% token supply straight into a V2 DEX pool, and burns LP on block 1.
3. **FlapVaultEx (Async Intent Swap):** Automatically wraps native BNB trading tax to WBNB and swaps into Test Stablecoin (`65% Creator Escrow` / `25% Shill-to-Earn Arena` / `10% Protocol Treasury`).
4. **XGeneralVerifier (Creator & Shill Proofs):** Zero-backend EIP-712 proof verification for both `@xHandle` treasury claims and community shill bounties.
5. **FlapTriggerService + Token Dock + FlapTokenLocker:** Custodies the 15% creator token reserve in FLAP **Token Dock**, and schedules an automated expiry callback—if `@xHandle` doesn't claim before the deadline, the vault transitions to **VAULT LOOTED**, converts the 65% escrow back to WBNB via **FlapVaultEx**, and deposits it into the token's `IDividend` contract for **FlapTokenLocker** holders.

---

## End-to-End User Flow

```mermaid
flowchart TD
    U1["1. Summon Forge<br/>Pick @xHandle, tBNB target, 2m/7d Claim Clock"] -->|"Portal.newLauncher()"| F["ClaimArenaLauncherFactory<br/>Deploys ClaimArenaLauncher"]
    U2["2. Summoners Contribute tBNB<br/>Live Leaderboard + Refund Guard"] -->|"raised == targetRaise"| L["ClaimArenaLauncher<br/>2% Fee -> Treasury + Trigger Fee<br/>98% tBNB -> launchTaxTokenV2()"]
    L -->|"1-Tx Launch"| DEX["V2 DEX Pool (Burned LP)<br/>+ 35% Claimable by Contributors<br/>+ 15% Reserve -> FLAP Token Dock"]
    DEX -->|"Buy/Sell Tax (BNB)"| V["ClaimArenaVault<br/>Balance-Delta Accounting"]
    V -->|"FlapVaultEx (WBNB -> tUSDT)"| SPLIT{"VaultEX Split<br/>65% Creator Escrow<br/>25% Shill Arena<br/>10% Platform Cut"}

    SPLIT -->|"25% Shill Pool"| SHILL["Shill Raiders post on X<br/>Verify via XGeneralVerifier -> Claim tUSDT"]
    SPLIT -->|"65% + 15% Dock Reserve"| CLOCK{"Claim Clock<br/>FlapTriggerService"}

    CLOCK -->|"Verified before deadline<br/>via XGeneralVerifier"| CREATOR["CREATOR CLAIMED<br/>@xHandle receives 65% tUSDT<br/>+ 15% Token Dock Reserve"]
    CLOCK -->|"Deadline expires<br/>trigger() callback"| LOOT["VAULT LOOTED!<br/>FlapVaultEx (tUSDT -> WBNB)<br/>-> IDividend -> FlapTokenLocker Stakers"]
```

### Step-by-Step User Journeys

1. **Launch Creator (`Summon Forge`):**
   * Opens `/claim-arena` $\rightarrow$ **Forge**, enters lowercase `@xHandle`, token metadata, `targetRaise` (e.g., `0.1 tBNB`), fundraise window, and claim countdown (`120s` demo mode or `7d`).
   * Browser mines a vanity `0x7777` `salt` and submits `Portal.newLauncher(ClaimArenaLauncherFactory, encodedConfig)` with `SALT_LOCK_FEE`.
2. **Summoners (`Pre-Launch & Launch`):**
   * Contribute `tBNB` via `contribute()`, climbing the live **Summoner Leaderboard**.
   * If `saleDeadline` passes below target, anyone calls `refund()` for a 100% `tBNB` refund.
   * When `raised == targetRaise`, `launchTaxTokenV2()` executes in the same transaction: `98%` seeds the DEX pool (LP burned), `2%` pays the Trigger Service fee + platform treasury, `15%` token reserve locks into **Token Dock**, and `35%` is claimable pro rata by contributors via `claim()`.
3. **Shill Raiders (`Shill-to-Earn Arena` — 25% Pool):**
   * Post a promotional tweet containing the deterministic tag (`shill:<vault>:<wallet>`), submit the tweet URL/ID in UI $\rightarrow$ frontend queries `https://verifyx.taxed.fun/prove?chain_id=97` $\rightarrow$ calls `relayShillClaim(...)` $\rightarrow$ `XGeneralVerifier` verifies on-chain and pays `tUSDT`.
4. **Target Creator (`Claim or Loot!` — 65% Pool + 15% Token Dock):**
   * Before the countdown hits zero, `@xHandle` posts `claimarena:<vault>:<wallet>` on X, pastes the tweet URL in **Claim / Loot**, and calls `relayCreatorClaim(...)` to receive `65%` stablecoin escrow + `15%` token reserve from **Token Dock**.
5. **Community Lockers (`Vault Looted!` — Trigger Service Fallback):**
   * Holders lock `$TOKEN` in **`FlapTokenLocker`**.
   * If `@xHandle` fails to claim before `creatorClaimDeadline`, **`FlapTriggerService`** calls `trigger()` (with permissionless `expireIfDeadlinePassed()` fallback after a 60s grace period).
   * `convertLootToWbnb()` + `flushLootDividends()` converts the unclaimed 65% into `WBNB` via **FlapVaultEx** and deposits it into the token's `IDividend` tracker so **FlapTokenLocker** stakers earn it proportionally.

---

## Repository Structure

```text
GuildLaunch/
├── PRD.md                              # Product Requirements Document
├── IMPLEMENTATION_PLAN.md              # Phased Build & Verification Plan
├── README.md                           # This file
├── contracts/                          # Foundry workspace (FlapPoolLaunchVaultExample base)
│   ├── src/
│   │   ├── flap/                       # Canonical immutable FLAP Pool Launch interfaces & bases
│   │   └── claim-arena/
│   │       ├── IClaimArenaInfra.sol    # Verified Chain 97/56 addresses + Infra interfaces
│   │       ├── ClaimArenaLauncherFactory.sol
│   │       ├── ClaimArenaLauncher.sol
│   │       ├── ClaimArenaVaultFactory.sol
│   │       └── ClaimArenaVault.sol
│   ├── script/
│   │   └── DeployClaimArena.s.sol      # BSC Testnet / Mainnet deployment script
│   └── test/claim-arena/
│       ├── ClaimArena.t.sol            # Unit + Fuzz tests (9 tests)
│       └── ClaimArena.BSCTest.fork.t.sol # Live BSC Testnet fork test
└── frontend/                           # Next.js + FLAP Mini App v2 template (Chain 97)
    └── src/vaults/claim-arena/
        ├── Component.tsx               # Responsive Desktop & Mobile Game UI
        ├── VaultABI.ts                 # ABIs & Chain 97 addresses
        ├── manifest.json               # Standalone Mini App v2 & walletContracts policy
        └── i18n.json                   # Localization dictionary
```

---

## Live BSC Testnet (Chain ID `97`) Deployment

| Component | Address / Transaction Hash |
| :--- | :--- |
| **Live Frontend UI (Cloudflare Workers)** | **https://claim-arena.thaispamarket.workers.dev/claim-arena** |
| `ClaimArenaVaultFactory` | `0x6Cd702De53A68E63f14e083d980CC32A15F82295` ([Tx](https://testnet.bscscan.com/tx/0x891641f1f3512b86707270fb146ac2549c6a2b849deac71a0c164556a591fbdb)) |
| `ClaimArenaLauncherFactory` (`multiplier = 100`) | `0x4D36b8dE300B51f95fD92f651A75D7bd4c3aa883` ([Tx](https://testnet.bscscan.com/tx/0x0bf28289a4ec7ebf12d9e50a83b81565111dcf641a1c84eb863f43454d897994)) |
| Live Demo `ClaimArenaLauncher` (`CALIVE` / `@cz_demo`) | `0x11E1eC23A010C23A0656Ba9feafB01Fa58BD9358` ([newLauncher Tx](https://testnet.bscscan.com/tx/0xb313d64f9d0297e28a2e11b8bdd3f406848a9ed85a11007830327b5c8bb45700)) |
| Live Launched Token (`CALIVE`, `...7777` suffix) | `0xEd061b773d779D7d04e0f97b4c6140DA24627777` ([contribute + launch Tx](https://testnet.bscscan.com/tx/0x8f3130d478e680c323b72f0b2172bbc8584c18d6af0f4bc143b1dbd41b2447ee)) |
| Live V2 DEX Pool (Burned LP) | `0x9c3e24C792237Ebf091dD3b946EF880558dA3D24` |
| Live `ClaimArenaVault` (Trigger scheduled + `150,000 CALIVE` in Token Dock) | `0x24BD03d89d12E7F156dCCf89108B3Ad076da0ac9` ([claim Tx](https://testnet.bscscan.com/tx/0xd2073084b1d344bfdeb606390cdda326b5d2c168b3071c12ac4b5d843a14b322)) |

---

## BSC Testnet (Chain ID `97`) Infrastructure Addresses

| Component | Address |
| :--- | :--- |
| Pool Launch Portal (Hub) | `0x000042108465206185A077Edc3F3fd2b49060000` |
| Flap Guardian | `0x00004d58290854c5E9880F4b5B1993c6Ad8b0000` |
| TokenDockRouter | `0x000048E888aBf09f690a952E1b386b2D031a0000` |
| FlapVaultEx (Testnet) | `0xa35AE5b62bA52d91F4952EbD3eC015B87BceEF00` |
| XGeneralVerifier (Testnet) | `0x236C4AF8e0674fB22a139DDE4C2A518CBA819932` |
| FlapTriggerService (Testnet) | `0x560E9830926C9e0EB98a59c6b9902383Fc0D9Eb2` |
| FlapTokenLocker | `0x0000A8B6741441BB4Ba0DFE313a2bc7b2Cf10000` |
| WBNB (Testnet) | `0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd` |
| Testnet USD Stablecoin | `0x190C989D5665a0e404B444b53CAE9AbCfb600157` |

---

## Quickstart & Verification

### 1. Run Smart Contract Tests (Foundry)

```bash
cd contracts

# Unit + Fuzz tests (9 tests, 257 fuzz runs)
forge test --match-path test/claim-arena/ClaimArena.t.sol -vv

# Live BSC Testnet fork test (Portal + TokenDock + TriggerService + FlapTokenLocker + V2 Router)
BSC_TESTNET_RPC_URL=https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
  forge test --match-path test/claim-arena/ClaimArena.BSCTest.fork.t.sol -vv
```

### 2. Deploy to BSC Testnet (`97`)

```bash
cd contracts
forge script script/DeployClaimArena.s.sol:DeployClaimArena \
  --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
  --private-key $DEPLOYER_PRIVATE_KEY --broadcast --verify
```

> **Note:** Our deployed BSC Testnet factories (`ClaimArenaLauncherFactory`: `0x4D36b8dE300B51f95fD92f651A75D7bd4c3aa883` and `ClaimArenaVaultFactory`: `0x6Cd702De53A68E63f14e083d980CC32A15F82295`) are already wired into `frontend/src/vaults/claim-arena/VaultABI.ts` and `frontend/src/vaults/claim-arena/manifest.json`. If you re-deploy your own factories, enable them via the FLAP Track team (`setLauncherFactoryMultiplier` / `setVaultFactoryMultiplier`) and update those two files.

### 3. Run & Verify Frontend (`frontend/`)

```bash
cd frontend
yarn install --frozen-lockfile
yarn typecheck
yarn lint
node scripts/vault-check.mjs claim-arena
yarn dev
```

Open `http://localhost:3000/claim-arena` on Desktop or Mobile.
