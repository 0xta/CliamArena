export const PORTAL_ADDRESS = "0x000042108465206185A077Edc3F3fd2b49060000" as const;
export const TOKEN_IMPL_ADDRESS = "0x7777c57ff7dc441c1715b2e36fa581c48B782222" as const;
export const TOKEN_LOCKER_ADDRESS = "0x0000A8B6741441BB4Ba0DFE313a2bc7b2Cf10000" as const;
export const TEST_STABLECOIN_ADDRESS = "0x190C989D5665a0e404B444b53CAE9AbCfb600157" as const;
export const WBNB_ADDRESS = "0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd" as const;
export const X_VERIFIER_ENDPOINT = "https://verifyx.taxed.fun/prove?chain_id=97" as const;

// Deployed ClaimArenaLauncherFactory & ClaimArenaVaultFactory on BSC Testnet (97).
// Update after running DeployClaimArena.s.sol on BSC Testnet.
export const CLAIM_ARENA_FACTORY_ADDRESS =
  "0xCaA2e00000000000000000000000000000000001" as const;
export const CLAIM_ARENA_VAULT_FACTORY_ADDRESS =
  "0xCaA2e00000000000000000000000000000000002" as const;

export const PortalABI = [
  {
    type: "function",
    name: "SALT_LOCK_FEE",
    stateMutability: "view",
    inputs: [],
    outputs: [{ type: "uint256" }],
  },
  {
    type: "function",
    name: "newLauncher",
    stateMutability: "payable",
    inputs: [
      { name: "launcherFactory", type: "address" },
      { name: "data", type: "bytes" },
    ],
    outputs: [{ name: "launcher", type: "address" }],
  },
] as const;

export const FactoryABI = [
  { type: "function", name: "launchersCount", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "launcherAt", stateMutability: "view", inputs: [{ name: "index", type: "uint256" }], outputs: [{ type: "address" }] },
  { type: "function", name: "getLaunchers", stateMutability: "view", inputs: [{ name: "offset", type: "uint256" }, { name: "limit", type: "uint256" }], outputs: [{ type: "address[]" }] },
  { type: "function", name: "vaultOf", stateMutability: "view", inputs: [{ name: "launcher", type: "address" }], outputs: [{ type: "address" }] },
  { type: "function", name: "tokenOf", stateMutability: "view", inputs: [{ name: "launcher", type: "address" }], outputs: [{ type: "address" }] },
  { type: "function", name: "pairedVaultFactory", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  {
    type: "function",
    name: "relayCreatorClaim",
    stateMutability: "nonpayable",
    inputs: [
      { name: "launcher", type: "address" },
      { name: "recipient", type: "address" },
      {
        name: "proof",
        type: "tuple",
        components: [
          { name: "tweetId", type: "uint128" },
          { name: "xHandle", type: "string" },
          { name: "xId", type: "uint128" },
          { name: "substring", type: "string" },
        ],
      },
      { name: "signature", type: "bytes" },
    ],
    outputs: [],
  },
  {
    type: "function",
    name: "relayShillClaim",
    stateMutability: "nonpayable",
    inputs: [
      { name: "launcher", type: "address" },
      { name: "recipient", type: "address" },
      {
        name: "proof",
        type: "tuple",
        components: [
          { name: "tweetId", type: "uint128" },
          { name: "xHandle", type: "string" },
          { name: "xId", type: "uint128" },
          { name: "substring", type: "string" },
        ],
      },
      { name: "signature", type: "bytes" },
    ],
    outputs: [],
  },
] as const;

export const LauncherABI = [
  { type: "function", name: "name", stateMutability: "view", inputs: [], outputs: [{ type: "string" }] },
  { type: "function", name: "symbol", stateMutability: "view", inputs: [], outputs: [{ type: "string" }] },
  { type: "function", name: "targetXHandle", stateMutability: "view", inputs: [], outputs: [{ type: "string" }] },
  { type: "function", name: "targetRaise", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "raised", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "saleDeadline", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "claimDuration", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "taxRateBps", stateMutability: "view", inputs: [], outputs: [{ type: "uint16" }] },
  { type: "function", name: "launchFeeBps", stateMutability: "view", inputs: [], outputs: [{ type: "uint16" }] },
  { type: "function", name: "launched", stateMutability: "view", inputs: [], outputs: [{ type: "bool" }] },
  { type: "function", name: "token", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "pool", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "vault", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "contributorsCount", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "contributions", stateMutability: "view", inputs: [{ name: "account", type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "claimableTokens", stateMutability: "view", inputs: [{ name: "account", type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "getContributors", stateMutability: "view", inputs: [{ name: "offset", type: "uint256" }, { name: "limit", type: "uint256" }], outputs: [{ type: "address[]" }, { type: "uint256[]" }] },
  { type: "function", name: "contribute", stateMutability: "payable", inputs: [], outputs: [] },
  { type: "function", name: "refund", stateMutability: "nonpayable", inputs: [], outputs: [] },
  { type: "function", name: "claim", stateMutability: "nonpayable", inputs: [], outputs: [] },
] as const;

export const VaultABI = [
  { type: "function", name: "vaultStatus", stateMutability: "view", inputs: [], outputs: [{ type: "uint8" }] },
  { type: "function", name: "creatorClaimDeadline", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "creatorEscrowUsd", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "shillPoolUsd", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "platformTotalUsd", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "lootPendingStableUsd", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "lootWbnbReady", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "totalLootDividendsFlushed", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "totalNativeRecognized", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "dockReserveBalance", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "shillRewardUsd", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "shillRecordsCount", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "expectedCreatorSubstring", stateMutability: "view", inputs: [{ name: "claimer", type: "address" }], outputs: [{ type: "string" }] },
  { type: "function", name: "expectedShillSubstring", stateMutability: "view", inputs: [{ name: "claimer", type: "address" }], outputs: [{ type: "string" }] },
  {
    type: "function",
    name: "getShillRecords",
    stateMutability: "view",
    inputs: [{ name: "offset", type: "uint256" }, { name: "limit", type: "uint256" }],
    outputs: [
      {
        type: "tuple[]",
        components: [
          { name: "claimer", type: "address" },
          { name: "xHandle", type: "string" },
          { name: "amountUsd", type: "uint256" },
          { name: "timestamp", type: "uint64" },
        ],
      },
    ],
  },
  { type: "function", name: "sync", stateMutability: "nonpayable", inputs: [], outputs: [] },
  { type: "function", name: "convertTaxToStable", stateMutability: "nonpayable", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "convertLootToWbnb", stateMutability: "nonpayable", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "flushLootDividends", stateMutability: "nonpayable", inputs: [], outputs: [] },
  { type: "function", name: "expireIfDeadlinePassed", stateMutability: "nonpayable", inputs: [], outputs: [] },
] as const;

export const TokenABI = [
  { type: "function", name: "balanceOf", stateMutability: "view", inputs: [{ name: "account", type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "allowance", stateMutability: "view", inputs: [{ name: "owner", type: "address" }, { name: "spender", type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "approve", stateMutability: "nonpayable", inputs: [{ name: "spender", type: "address" }, { name: "amount", type: "uint256" }], outputs: [{ type: "bool" }] },
] as const;

export const LockerABI = [
  {
    type: "function",
    name: "lock",
    stateMutability: "payable",
    inputs: [
      {
        name: "params",
        type: "tuple",
        components: [
          { name: "taxToken", type: "address" },
          { name: "beneficiary", type: "address" },
          { name: "amount", type: "uint256" },
          {
            name: "schedule",
            type: "tuple",
            components: [
              { name: "tgeDate", type: "uint64" },
              { name: "tgeBps", type: "uint16" },
              { name: "cycle", type: "uint64" },
              { name: "cycleBps", type: "uint16" },
            ],
          },
        ],
      },
    ],
    outputs: [{ name: "lockId", type: "uint256" }],
  },
  { type: "function", name: "collect", stateMutability: "nonpayable", inputs: [{ name: "lockId", type: "uint256" }], outputs: [{ type: "uint256" }, { type: "uint256" }] },
  { type: "function", name: "claim", stateMutability: "nonpayable", inputs: [{ name: "lockId", type: "uint256" }], outputs: [] },
  { type: "function", name: "pendingDividend", stateMutability: "view", inputs: [{ name: "lockId", type: "uint256" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "locksLength", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  {
    type: "function",
    name: "getLock",
    stateMutability: "view",
    inputs: [{ name: "lockId", type: "uint256" }],
    outputs: [
      {
        type: "tuple",
        components: [
          { name: "taxToken", type: "address" },
          { name: "beneficiary", type: "address" },
          { name: "locked", type: "uint256" },
          { name: "claimed", type: "uint256" },
          { name: "shares", type: "uint256" },
          { name: "rewardDebt", type: "uint256" },
          { name: "dividendBps", type: "uint16" },
          { name: "fromCustomFee", type: "bool" },
          {
            name: "schedule",
            type: "tuple",
            components: [
              { name: "tgeDate", type: "uint64" },
              { name: "tgeBps", type: "uint16" },
              { name: "cycle", type: "uint64" },
              { name: "cycleBps", type: "uint16" },
            ],
          },
        ],
      },
    ],
  },
] as const;
