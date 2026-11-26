# ClaimArena — Step-by-Step Installation & Live Demo Guide

> Complete setup, BSC Testnet (`97`) deployment, and 3-minute live demo script for **ClaimArena**.

---

## Part 1: Prerequisites

1. **Git & Foundry** (`forge`, `cast`)
   * On Windows, run Foundry commands inside **WSL** (e.g. `wsl bash -lc "..."` or `/home/<user>/.foundry/bin/forge`).
2. **Node.js `>= 22`** & **Yarn `1.22.x`**
3. **BSC Testnet Wallet (`Chain ID: 97`)**
   * Add BNB Smart Chain Testnet RPC (`https://data-seed-prebsc-1-s1.bnbchain.org:8545`) to MetaMask / wallet.
   * Fund 2 test wallets with `tBNB` from a BNB Chain Testnet faucet (for Summoner A, Summoner B / Creator).

---

## Part 2: Installation & Local Verification

### Step 1 — Verify Smart Contracts (Foundry)

```bash
cd contracts

# 1. Run local Unit + Fuzz tests (9 tests, 257 fuzz runs)
forge test --match-path test/claim-arena/ClaimArena.t.sol -vv

# 2. Run live BSC Testnet Fork test (Portal + TokenDock + TriggerService + FlapTokenLocker)
BSC_TESTNET_RPC_URL=https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
  forge test --match-path test/claim-arena/ClaimArena.BSCTest.fork.t.sol -vv
```

### Step 2 — Install Frontend Dependencies

On Windows PowerShell (Node 22/24 + Yarn 1.22), set IPv4 DNS order so package fetching never stalls:

```powershell
$env:NODE_OPTIONS="--dns-result-order=ipv4first"
cd frontend
yarn install --frozen-lockfile --registry https://registry.npmjs.org
```

On macOS / Linux / WSL:

```bash
cd frontend
yarn install --frozen-lockfile
```

### Step 3 — Run Frontend Static & Policy Checks

```bash
cd frontend
yarn typecheck
yarn lint
node scripts/vault-check.mjs claim-arena
```

---

## Part 3: Deploy Contracts to BSC Testnet (`97`)

### Step 4 — Deploy `ClaimArenaVaultFactory` & `ClaimArenaLauncherFactory`

```bash
cd contracts
export DEPLOYER_PRIVATE_KEY=0xYOUR_TESTNET_PRIVATE_KEY
# Optional: defaults to deployer wallet if omitted
export PLATFORM_TREASURY=0xYOUR_TREASURY_ADDRESS

forge script script/DeployClaimArena.s.sol:DeployClaimArena \
  --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
  --private-key $DEPLOYER_PRIVATE_KEY \
  --broadcast \
  --verify
```

Record the printed addresses from the terminal output:
* `ClaimArenaVaultFactory`: `0x...`
* `ClaimArenaLauncherFactory`: `0x...`

> **Important (FLAP Pool Launch Gate):** Share your deployed `ClaimArenaLauncherFactory` and `ClaimArenaVaultFactory` addresses with the FLAP Track team on Telegram so they enable them on the BSC Testnet Portal (`setLauncherFactoryMultiplier` / `setVaultFactoryMultiplier`).

### Step 5 — Connect Frontend to Deployed Addresses

*(Already pre-configured for the live ClaimArena BSC Testnet deployment: `ClaimArenaLauncherFactory` = `0x4D36b8dE300B51f95fD92f651A75D7bd4c3aa883`, `ClaimArenaVaultFactory` = `0x6Cd702De53A68E63f14e083d980CC32A15F82295`, plus verified live demo token `CALIVE` at `0xEd061b773d779D7d04e0f97b4c6140DA24627777`.)*

If you deploy a fresh copy, update the two files below with your new BSC Testnet addresses:
1. `frontend/src/vaults/claim-arena/VaultABI.ts`
   * Replace `CLAIM_ARENA_FACTORY_ADDRESS` with your `ClaimArenaLauncherFactory` address.
   * Replace `CLAIM_ARENA_VAULT_FACTORY_ADDRESS` with your `ClaimArenaVaultFactory` address.
2. `frontend/src/vaults/claim-arena/manifest.json`
   * Update `"id": "factory"` $\rightarrow$ `"address"` with your `ClaimArenaLauncherFactory` address.

Re-run validation after updating addresses:

```bash
cd frontend
node scripts/vault-check.mjs claim-arena
yarn typecheck
```

### Step 6 — Start the Frontend Server

```bash
cd frontend
yarn dev
```

Open **`http://localhost:3000/claim-arena`** in your browser.
* **Desktop view:** Full multi-column HUD & side-by-side leaderboards.
* **Mobile view:** Toggle browser DevTools (`390×844`) to show compact 2×2 metrics, scrollable tabs, and bottom navigation.

*(Note: Before updating the factory addresses, the UI automatically runs in **Preview Mode** with interactive sample arenas so you can still test all screens visually.)*

---

## Part 4: Live Demo Walkthrough (Step-by-Step)

### Scene 1: Arena Lobby (`🏰 Lobby`)
1. Click **Connect** in the top-right navbar and switch wallet to **BSC Testnet (Chain 97)**.
2. Show the global telemetry strip (`Unclaimed Bounties`, `Active Arenas`, `Shill Paid`, `Vaults Looted`) and status filter tabs.

### Scene 2: Create a Bounty Room (`🛠️ Forge`)
1. Click **+ New Arena** (or **Forge**).
2. Enter:
   * **Target @Handle (lowercase):** e.g. `test_creator`
   * **Token Name / Symbol:** e.g. `Creator Bounty` / `CRBN`
3. Click **`Preset: 2m Demo`** (sets Target = `0.1 tBNB`, Fundraise = `600s`, Claim Clock = `120s`).
4. Review the **On-Chain Economics** panel (`98%` Pool + Burned LP, `2%` Launch Fee, `65% / 25% / 10%` VaultEX Split).
5. Click **`⚡ Deploy Launcher on BSC Testnet`** and confirm the `Portal.newLauncher` transaction (`SALT_LOCK_FEE`). The browser mines a `0x7777` vanity salt automatically.

### Scene 3: Summon & 1-Tx Pool Launch (`⚔️ Summon`)
1. With **Wallet A**, click **`+0.05 tBNB`** and confirm `contribute()`.
2. Switch to **Wallet B**, click **`+0.05 tBNB`** and confirm `contribute()`.
3. Reaching `0.1 tBNB` atomically triggers `launchTaxTokenV2()` in that same transaction:
   * `2%` fee pays `FlapTriggerService` (`0.0002 tBNB`) + `platformTreasury`.
   * `98%` `tBNB` + `50%` supply seeds the V2 DEX pool and burns LP.
   * `15%` token reserve deposits into **FLAP Token Dock**.
   * `35%` token supply unlocks for contributors via **`Claim 35% Tokens`**.
4. Check **Summoner Leaderboard** and click **`Claim 35% Tokens`** with Wallet A / B.

### Scene 4: Generate Tax & `FlapVaultEx` Split (`⏳ Claim / Loot`)
1. Trade the launched `$TOKEN` on Testnet DEX (or dispatch tax) so native `tBNB` tax arrives in `ClaimArenaVault`.
2. In the **VaultEX Split** panel, click **`Convert BNB Tax`** (`convertTaxToStable()`):
   * Wraps `tBNB` $\rightarrow$ `WBNB` and submits an async `FlapVaultEx` swap (`WBNB -> tUSDT`).
   * Once `FlapVaultEx` executes `onFlapVaultExSettled`, the HUD updates **Creator (65%)**, **Shill Arena (25%)**, and **Platform (10%)**.

### Scene 5: X-Verified Shill Bounty & Creator Claim (`📣 Shill & Locker` / `⏳ Claim / Loot`)
1. **Shill-to-Earn (25% Pool):**
   * In **Shill & Locker**, copy the deterministic string (`shill:<vault>:<wallet>`).
   * Post a tweet on X containing that exact text, paste the Tweet URL or numeric Tweet ID, and click **`Verify X & Claim Shill Bounty`**.
   * The UI calls `https://verifyx.taxed.fun/prove?chain_id=97` and submits `relayShillClaim(...)` on-chain $\rightarrow$ pays `tUSDT` and updates **Shill Raiders**.
2. **Creator Claim (65% + 15% Token Dock):**
   * If `@test_creator` wants to claim before `00:00:00`, they copy `claimarena:<vault>:<wallet>`, post on X, paste the Tweet URL in **Claim / Loot**, and click **`Verify & Claim 65%`**.

### Scene 6: `FlapTriggerService` Expiry & `FlapTokenLocker` Loot (`📣 Shill & Locker` $\rightarrow$ `⏳ Claim / Loot`)
1. In **Shill & Locker**, enter token amount (e.g. `50000`) and click **`Lock Tokens`** (approves and locks inside **`FlapTokenLocker`**).
2. Wait for the 2-minute **Loot Countdown** (`FlapTriggerService` fires `trigger()` automatically, or click **`Trigger Loot Fallback`** after the 60s grace period).
3. Status flips to **`VAULT LOOTED!`**.
4. Click **`1. Convert Loot -> WBNB`** (`convertLootToWbnb()`), then once settled click **`2. Flush Dividends`** (`flushLootDividends()`) to deposit `WBNB` into `IDividend` for `FlapTokenLocker` stakers!
