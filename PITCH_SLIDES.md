# Pitch Deck Outline: **ClaimArena** — BNB Bangkok Hackathon (FLAP Track)

> **Target Pitch Length:** 3 Minutes (Slides + Live Demo) + 2 Minutes Q&A  
> **Language:** 100% English (Slides + Speaker Notes)

---

## Slide 1: Cover — **ClaimArena** *(0:00 – 0:15)*
**Visual:** Dark Cyber-Arcade cover featuring the ClaimArena logo (`⚔️ ClaimArena`), "Claim or Loot!" badge, and `Built on FLAP Pool Launch · BSC Testnet (97)`.

* **Headline:** **ClaimArena** — *The "Claim or Loot!" Creator Bounty Launchpad*
* **Subheadline:** Summon a Pool Launch token for any `@xHandle`. Earn from X-verified shills. If the creator doesn't claim in time, **raid the vault**.
* **Stack Badges:** `LauncherFactoryBase` · `launchTaxTokenV2` · `FlapVaultEx` · `XGeneralVerifier` · `TriggerService` · `TokenLocker` · `TokenDock`

> **Speaker Notes:**
> "Hi judges, I'm [Your Name]. Meet **ClaimArena** — a gamified creator bounty launchpad built natively on **FLAP Pool Launch**. We turn token launches into a zero-backend, 100% on-chain **'Claim or Loot!'** arena."

---

## Slide 2: The Problem — *Why Creator & Meme Launches Break Today* *(0:15 – 0:35)*
**Visual:** 3 pain-point cards with red alert icons.

1. **Boring & Bot-Sniped Curves:** Standard bonding curves reward block-1 snipers, not genuine community supporters.
2. **Centralized "Launch-for-Creators" Custodians:** Existing creator-fee launchpads rely on **off-chain servers** to verify X handles and custody creator fees.
3. **Zero Fallback When Creators Ignore Launches:** Unclaimed creator treasuries sit locked forever, giving token holders zero upside or protection.

> **Speaker Notes:**
> "Communities love launching tokens for creators and builders on X, but existing platforms rely on centralized backends to verify handles and hold fees. Worse, if the creator never shows up to claim, that treasury sits dead—and bonding curves get sniped on block one."

---

## Slide 3: The Solution — **ClaimArena** *(0:35 – 1:00)*
**Visual:** 3-step Arcade Game Loop (`1. SUMMON` $\rightarrow$ `2. TRADE & SHILL` $\rightarrow$ `3. CLAIM OR LOOT!`).

* **1. Summon Together:** Communities pick any `@xHandle`, fund `tBNB` toward a target on a live **Summoner Leaderboard** (100% `refund()` if target is missed).
* **2. 1-Tx Pool Launch + Stablecoin Vault:** Hitting target fires `launchTaxTokenV2()`—creating the token, seeding the V2 pool, burning LP, locking 15% reserve in **Token Dock**, and auto-converting tax via **FlapVaultEx** into Stablecoin (`tUSDT`).
* **3. Claim or Loot! (Countdown Game):**
  * **Creator Claims:** `@xHandle` verifies a tweet via **XGeneralVerifier** before deadline $\rightarrow$ unlocks **65% Stablecoin Escrow + 15% Token Dock Reserve**.
  * **Vault Looted:** Deadline expires $\rightarrow$ **FlapTriggerService** flips the vault to **LOOTED**, converting the 65% into `WBNB` dividends for **FlapTokenLocker** stakers!
  * **Shill-to-Earn:** Promoters verify X posts via **XGeneralVerifier** to earn from the **25% Shill Pool**.

> **Speaker Notes:**
> "ClaimArena solves this completely on-chain: users fund `tBNB` together; once funded, `launchTaxTokenV2()` launches the token and burns LP in one transaction. **VaultEX** converts trading tax into Stablecoin across three buckets: **65% escrowed for the creator via X Verifier**, **25% for community shillers**, and if the creator misses the clock, **Trigger Service** unlocks the 65% straight into **Token Locker** dividends!"

---

## Slide 4: Architecture — *100% On-Chain on FLAP Stack* *(1:00 – 1:25)*
**Visual:** Clean architecture flowchart showing Custom Contracts + all 4 FLAP Infra modules.

```mermaid
flowchart LR
    P["Pool Launch Portal"] -->|"newLauncher"| LF["ClaimArenaLauncherFactory\n(LauncherFactoryBase)"]
    LF -->|deploys| L["ClaimArenaLauncher\n(LauncherBase)"]
    L -->|"launchTaxTokenV2"| P
    P -->|creates| V["ClaimArenaVault\n(DirectLaunchVaultBase)"]
    V <-->|"Async Swap (WBNB <-> tUSDT)"| VX["FlapVaultEx"]
    V <-->|"Tweet Proofs"| XV["XGeneralVerifier"]
    V <-->|"Expiry Callback"| TS["FlapTriggerService"]
    V -->|"15% Reserve"| TD["TokenDockRouter"]
    V -->|"Loot WBNB -> IDividend"| TL["FlapTokenLocker"]
```

* **Zero Centralized Backend:** Every state transition, swap, X proof, and timed loot unlock executes trustlessly through FLAP's native contracts on BSC Testnet (`97`).
* **Compliant & Upgrade-Safe:** Preserves immutable `src/flap/`, uses Solady `UpgradeableBeacon` with Guardian-only upgrades (`onlyGuardian`), and passes FLAP Mini App v2 `vault-check` security policies.

> **Speaker Notes:**
> "Under the hood, we built a paired Factory, Launcher, and Vault inheriting `LauncherFactoryBase` and `DirectLaunchVaultFactoryBase`. It integrates all four FLAP infrastructure services—VaultEX, X General Verifier, Trigger Service, and Token Locker—plus Token Dock, with zero backend servers."

---

## Slide 5: Why **Pool Launch** > Bonding Curve? *(1:25 – 1:45)*
**Visual:** Side-by-side comparison table highlighting what only Pool Launch enables.

| Capability | Standard Bonding Curve | **ClaimArena on Pool Launch** |
| :--- | :--- | :--- |
| Pre-Launch Mechanism | Fixed curve, sniper-prone | Custom **Summon Pool + Leaderboard + Refund Guard** |
| Supply Allocation | Fixed curve distribution | **50% V2 Pool** · **35% Summoners** · **15% Token Dock** |
| Launch & LP Safety | Must wait for graduation | **1-Tx Pool Seed + Burned LP** from block 1 |
| Upfront Fee & Trigger Funding | Not customizable | **2% Launch Fee** funds `FlapTriggerService` + Protocol |

> **Speaker Notes:**
> "Why does this require **Pool Launch**? A bonding curve can't run a pre-launch leaderboard with refunds, can't reserve 15% of supply in Token Dock for an unverified creator, and can't fund the Trigger Service upfront while seeding and burning LP in one atomic `launchTaxTokenV2()` call."

---

## Slide 6: Economics & Sustainable Business Model *(1:45 – 2:05)*
**Visual:** Split bar / Donut charts for Token Supply, Pre-Launch BNB, and Post-Launch VaultEX Tax.

* **Token Supply (`1,000,000`):** `50%` V2 DEX Pool · `35%` Summoners Pro Rata · `15%` Token Dock (Creator Reserve)
* **Pre-Launch BNB:** `98%` Pool Liquidity · `2%` Launch Fee (covers `0.0002 tBNB` Trigger fee + Protocol Treasury)
* **Post-Launch Tax (`5%` $\rightarrow$ `FlapVaultEx` $\rightarrow$ `tUSDT`):**
  * **65%** Creator Escrow *(or Token Locker Loot if expired)*
  * **25%** Shill-to-Earn Arena (`XGeneralVerifier`)
  * **10%** Protocol Treasury *(sustainable platform revenue in Stablecoin)*

> **Speaker Notes:**
> "Our protocol economics are sustainable out of the box: ClaimArena earns a **2% launch fee** in BNB and **10% of trading tax** auto-settled into Stablecoin via VaultEX, while aligning creators and community shillers with 65% and 25% pools."

---

## Slide 7: Live Demo & Game UI *(2:05 – 2:40)*
**Visual:** Live screen share / screenshots of `/claim-arena` in Desktop & Mobile views.

* **Built on `flap-vault-component-template` (`test/pool-launch-developer-preview`):**
  1. **Arena Lobby:** Live global stats (`Unclaimed Bounties`, `Shill Paid`, `Vaults Looted`) + filterable Bounty cards.
  2. **Summon Forge:** Browser-side `0x7777` vanity salt mining + 2-minute demo clock preset.
  3. **Battlefield HUD:** Real-time `tBNB` progress bar, Summoner Leaderboard, Countdown Clock, **VaultEX 65/25/10** split, X Verifier submission, and `FlapTokenLocker` integration.
  4. **Mobile-First UX:** Responsive grid, compact 2×2 HUD strip, swipeable game tabs, and thumb-friendly bottom navigation.

> **Speaker Notes (Live Demo):**
> "Let's look at the live responsive UI built on FLAP's template for both Desktop and Mobile. In the Lobby we track unclaimed bounties; in Forge we mine a `0x7777` salt and launch a 2-minute demo room; and in the Battlefield HUD we see the live `tBNB` raise, countdown clock, VaultEX 65/25/10 split, X Verifier claim, and Token Locker."

---

## Slide 8: Test & Verification Proof *(2:40 – 2:55)*
**Visual:** Green checkmarks with exact terminal verification results.

* ✅ **Foundry Unit & Fuzz Suite (`ClaimArena.t.sol`):** **9 / 9 passed** (257 fuzz runs covering launch fee math, refund guards, VaultEX async settlement & refund unwrap, X Verifier anti-replay, Trigger expiry, and Token Locker dividend flush).
* ✅ **BSC Testnet Live-Fork Test (`ClaimArena.BSCTest.fork.t.sol`):** **1 / 1 passed** end-to-end against live Chain 97 **Direct Launch Portal**, **TokenDockRouter**, **FlapTriggerService**, **FlapTokenLocker**, and **V2 DEX Router**.
* ✅ **Frontend & FLAP Security Policy:** `tsc --noEmit` (0 errors), `next lint` (0 errors), FLAP `vault-check` (`exit 0`), and `next build` all passed.

> **Speaker Notes:**
> "Everything is verified end-to-end: 9 out of 9 Foundry unit and fuzz tests pass, our live BSC Testnet fork test passes against the real FLAP Portal, Token Dock, Trigger Service, and Token Locker, and the frontend passes FLAP's `vault-check` and Next.js production build."

---

## Slide 9: Roadmap & Closing *(2:55 – 3:00)*
**Visual:** 3-step roadmap + QR Code / GitHub / BscScan links.

* **Now (Hackathon):** Full BSC Testnet deployment, 2-min live demo flow, and Mobile-ready Mini App v2.
* **Next:** FLAP Security Audit for Mainnet Factory verification (`LauncherFactoryBase` + `DirectLaunchVaultFactoryBase`).
* **Future:** **Guild Raid Tournaments** (competing X communities battle to trigger `launchTaxTokenV2()`) & creator claim alerts.
* **Tagline:** **"ClaimArena — Summon Any Creator. Shill On-Chain. Claim or Loot!"**

> **Speaker Notes:**
> "Next up after the hackathon is completing FLAP's security audit to bring ClaimArena to BNB Chain mainnet. Thank you—we're ready for your questions!"

---

## Pre-Pitch Checklist (5 Minutes Before Stage)
* [ ] Testnet wallet funded with `tBNB` on BSC Testnet (`97`) + 1 backup wallet ready
* [ ] `yarn dev` running cleanly on `http://localhost:3000/claim-arena` (Desktop + Mobile responsive view tabs ready)
* [ ] BscScan Testnet tabs open for deployed `ClaimArenaLauncherFactory` & sample `ClaimArenaVault`
* [ ] Backup recorded 2-minute demo video in case venue Wi-Fi drops
