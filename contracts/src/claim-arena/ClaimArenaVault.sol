// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Initializable} from "@openzeppelin-contracts-upgradeable/proxy/utils/Initializable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin-contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {Strings} from "@openzeppelin/utils/Strings.sol";
import {SafeTransferLib} from "solady/utils/SafeTransferLib.sol";
import {DirectLaunchVaultBase} from "src/flap/DirectLaunchVaultBase.sol";
import {ITokenDock} from "src/flap/ILaunchVaultSpec.sol";
import {IDividend} from "src/flap/IDividend.sol";
import {VaultUISchema, VaultMethodSchema, FieldDescriptor, ApproveAction} from "src/flap/IVaultSchemas.sol";
import {
    IWETH9,
    IFlapVaultEx,
    IFlapVaultExConsumer,
    XGeneralProof,
    IXGeneralVerifier,
    IFlapTriggerService,
    ITriggerReceiver,
    ITaxTokenDividend
} from "./IClaimArenaInfra.sol";

interface IClaimArenaFactoryConfig {
    function platformTreasury() external view returns (address);
    function vaultFeeBps() external view returns (uint16);
    function wbnb() external view returns (address);
    function stablecoin() external view returns (address);
    function flapVaultEx() external view returns (address);
    function xVerifier() external view returns (address);
    function triggerService() external view returns (address);
    function minSwapNative() external view returns (uint256);
    function shillRewardUsd() external view returns (uint256);
}

interface IClaimArenaLauncherView {
    function creator() external view returns (address);
    function targetRaise() external view returns (uint256);
    function raised() external view returns (uint256);
    function targetXHandle() external view returns (string memory);
    function symbol() external view returns (string memory);
    function claimDuration() external view returns (uint256);
}

/// @title ClaimArenaVault
/// @notice Pool Launch vault for ClaimArena:
///         1. Receives tax revenue in native BNB via `receive()` (balance-delta accounting).
///         2. Converts accumulated BNB -> WBNB -> Stablecoin via `FlapVaultEx` (`convertTaxToStable()`).
///         3. Splits settled stablecoin: 65% Creator Escrow, 25% Shill-to-Earn Pool, 10% Platform Treasury.
///         4. Holds the 15% creator token reserve in FLAP Token Dock via `_getTokenDockRouter()`.
///         5. Target X handle verifies on-chain via `XGeneralVerifier` to claim 65% + Dock reserve.
///         6. Community shillers verify X posts via `XGeneralVerifier` to earn from the 25% Shill Pool.
///         7. If `creatorClaimDeadline` passes without a claim, `FlapTriggerService` calls `trigger()`,
///            converting the 65% escrow back to WBNB via `FlapVaultEx` and pushing it into the token's
///            `IDividend` contract so `FlapTokenLocker` stakers earn it proportionally.
contract ClaimArenaVault is
    DirectLaunchVaultBase,
    Initializable,
    ReentrancyGuardUpgradeable,
    IFlapVaultExConsumer,
    ITriggerReceiver
{
    using SafeTransferLib for address;
    using Strings for uint256;

    enum VaultStatus {
        CLAIM_CLOCK,
        CLAIMED_BY_CREATOR,
        LOOTED_BY_COMMUNITY
    }

    enum SwapKind {
        NONE,
        TAX_TO_STABLE,
        LOOT_TO_WBNB
    }

    struct InitParams {
        address taxToken;
        address launcher;
        address configSource;
        uint256 creatorReserveAmount;
    }

    struct ShillRecord {
        address claimer;
        string xHandle;
        uint256 amountUsd;
        uint64 timestamp;
    }

    uint16 public constant TOTAL_BPS = 10_000;
    uint16 public constant SHILL_POOL_BPS = 2500;
    uint256 public constant FALLBACK_GRACE_PERIOD = 60;
    uint8 private constant VAULTEX_FULFILLED = 2;
    uint8 private constant VAULTEX_REFUNDED = 3;

    address public taxToken;
    address public launcher;
    address public platformTreasury;
    address public wbnb;
    address public stablecoin;
    address public flapVaultEx;
    address public xVerifier;
    address public triggerService;

    uint16 public platformCutBps;
    uint256 public minSwapNative;
    uint256 public shillRewardUsd;
    uint256 public creatorReserveAmount;
    bool public dockDeposited;

    string public targetXHandle;
    string public tokenSymbol;
    uint256 public launchTime;
    uint256 public creatorClaimDeadline;
    VaultStatus public vaultStatus;
    address public verifiedCreatorWallet;

    // Native BNB accounting (balance-delta safe)
    uint256 public totalNativeRecognized;
    uint256 public totalNativeSpent;

    // Stablecoin & WBNB pool accounting
    uint256 public creatorEscrowUsd;
    uint256 public shillPoolUsd;
    uint256 public platformTotalUsd;
    uint256 public lootPendingStableUsd;
    uint256 public lootWbnbReady;
    uint256 public totalLootDividendsFlushed;
    uint256 public totalCreatorClaimedUsd;
    uint256 public totalShillPaidUsd;

    // VaultEX correlation
    mapping(uint256 requestId => SwapKind kind) public swapRequests;
    mapping(uint256 requestId => uint256 amount) public swapRequestAmounts;

    // X Verifier replay guards & Shill tracking
    uint128 public lastCreatorTweetId;
    mapping(uint128 xId => uint128 tweetId) public lastShillTweetId;
    mapping(uint128 xId => bool claimed) public shillClaimedByXId;
    mapping(address wallet => bool claimed) public shillClaimedByWallet;
    ShillRecord[] private _shillRecords;

    // Trigger Service state
    uint256 public expiryTriggerRequestId;
    bool public triggerScheduled;
    bool public triggerExecuted;

    event NativeTaxRecognized(uint256 delta, uint256 totalRecognized);
    event DockReserveDeposited(address indexed token, uint256 amount);
    event TaxConversionRequested(uint256 indexed requestId, uint256 wbnbAmount);
    event LootConversionRequested(uint256 indexed requestId, uint256 stableAmount);
    event VaultExSettled(
        uint256 indexed requestId, SwapKind kind, uint8 status, address indexed asset, uint256 netAmount
    );
    event CreatorClaimed(address indexed wallet, string xHandle, uint256 stableAmount, uint256 tokenReserve);
    event ShillBountyClaimed(address indexed wallet, uint128 indexed xId, string xHandle, uint256 stableAmount);
    event ExpiryTriggerScheduled(uint256 indexed requestId, uint64 executeAfter);
    event VaultLooted(uint256 stableMovedToLoot, uint256 timestamp);
    event LootDividendsFlushed(address indexed dividendContract, uint256 wbnbAmount);

    error ZeroAddress();
    error InvalidState();
    error InvalidFeeBps();
    error NothingToSwap();
    error NotFlapVaultEx();
    error UnknownSwapRequest();
    error InvalidProof();
    error WrongXHandle();
    error WrongSubstring();
    error ReplayTweet();
    error ShillAlreadyClaimed();
    error InsufficientShillPool();
    error NotTriggerService();
    error DeadlineNotReached();
    error TriggerAlreadyScheduled();
    error InsufficientTriggerFee(uint256 required, uint256 provided);
    error AlreadyDeposited();
    error ZeroDividendContract();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(InitParams calldata p) external initializer {
        __ReentrancyGuard_init();

        if (p.taxToken == address(0) || p.launcher == address(0) || p.configSource == address(0)) {
            revert ZeroAddress();
        }
        IClaimArenaFactoryConfig cfg = IClaimArenaFactoryConfig(p.configSource);
        address treasury_ = cfg.platformTreasury();
        address wbnb_ = cfg.wbnb();
        address stable_ = cfg.stablecoin();
        address vaultEx_ = cfg.flapVaultEx();
        address xVer_ = cfg.xVerifier();
        address trig_ = cfg.triggerService();
        uint16 cutBps_ = cfg.vaultFeeBps();

        if (
            treasury_ == address(0) || wbnb_ == address(0) || stable_ == address(0) || vaultEx_ == address(0)
                || xVer_ == address(0) || trig_ == address(0)
        ) revert ZeroAddress();
        if (cutBps_ + SHILL_POOL_BPS >= TOTAL_BPS) revert InvalidFeeBps();

        IClaimArenaLauncherView l = IClaimArenaLauncherView(p.launcher);
        if (l.targetRaise() == 0 || l.raised() != l.targetRaise()) revert InvalidState();

        taxToken = p.taxToken;
        launcher = p.launcher;
        platformTreasury = treasury_;
        wbnb = wbnb_;
        stablecoin = stable_;
        flapVaultEx = vaultEx_;
        xVerifier = xVer_;
        triggerService = trig_;
        platformCutBps = cutBps_;
        creatorReserveAmount = p.creatorReserveAmount;
        minSwapNative = cfg.minSwapNative();
        shillRewardUsd = cfg.shillRewardUsd();

        targetXHandle = l.targetXHandle();
        tokenSymbol = l.symbol();
        launchTime = block.timestamp;
        creatorClaimDeadline = block.timestamp + l.claimDuration();
        vaultStatus = VaultStatus.CLAIM_CLOCK;
    }

    receive() external payable {
        _syncNative();
    }

    function sync() external {
        _syncNative();
    }

    function version() external pure returns (string memory) {
        return "v1.0.0";
    }

    function _syncNative() internal {
        uint256 seen = address(this).balance + totalNativeSpent;
        if (seen <= totalNativeRecognized) return;
        uint256 delta = seen - totalNativeRecognized;
        totalNativeRecognized = seen;
        emit NativeTaxRecognized(delta, seen);
    }

    /// @notice Called by the paired Launcher once post-launch to custody the 15% creator reserve in FLAP Token Dock.
    function depositCreatorReserveToDock() external nonReentrant {
        if (msg.sender != launcher && msg.sender != _getGuardian()) revert InvalidState();
        if (dockDeposited) revert AlreadyDeposited();
        if (creatorReserveAmount == 0) revert InvalidState();

        dockDeposited = true;
        taxToken.safeTransferFrom(msg.sender, address(this), creatorReserveAmount);
        address dockRouter = _getTokenDockRouter();
        taxToken.safeApprove(dockRouter, creatorReserveAmount);
        ITokenDock(dockRouter).deposit(taxToken, creatorReserveAmount);
        taxToken.safeApprove(dockRouter, 0);
        emit DockReserveDeposited(taxToken, creatorReserveAmount);
    }

    /// @notice Schedule the expiry trigger via FLAP Trigger Service. Can be funded by Launcher at launch or anyone.
    function scheduleExpiryTrigger() external payable nonReentrant returns (uint256 requestId) {
        if (triggerScheduled || vaultStatus != VaultStatus.CLAIM_CLOCK) revert TriggerAlreadyScheduled();
        uint256 fee = IFlapTriggerService(triggerService).getFee();
        if (msg.value < fee) revert InsufficientTriggerFee(fee, msg.value);

        triggerScheduled = true;
        uint64 executeAfter = uint64(creatorClaimDeadline);
        requestId = IFlapTriggerService(triggerService).requestTrigger{value: fee}(executeAfter);
        expiryTriggerRequestId = requestId;

        uint256 excess = msg.value - fee;
        if (excess > 0) {
            totalNativeSpent += excess;
            msg.sender.safeTransferETH(excess);
        }
        emit ExpiryTriggerScheduled(requestId, executeAfter);
    }

    /// @notice Wrap accumulated native BNB tax and submit an async WBNB -> Stablecoin swap via FlapVaultEx.
    function convertTaxToStable() external nonReentrant returns (uint256 requestId) {
        _syncNative();
        uint256 bal = address(this).balance;
        if (bal < minSwapNative) revert NothingToSwap();

        totalNativeSpent += bal;
        IWETH9(wbnb).deposit{value: bal}();
        wbnb.safeApprove(flapVaultEx, bal);
        requestId = IFlapVaultEx(flapVaultEx).requestSwap(
            IFlapVaultEx.ExactInputParams({inputToken: wbnb, outputToken: stablecoin, inputAmount: bal})
        );
        wbnb.safeApprove(flapVaultEx, 0);

        swapRequests[requestId] = SwapKind.TAX_TO_STABLE;
        swapRequestAmounts[requestId] = bal;
        emit TaxConversionRequested(requestId, bal);
    }

    /// @notice When looted, swap remaining escrow stablecoin back to WBNB via FlapVaultEx so IDividend/TokenLocker can distribute it.
    function convertLootToWbnb() external nonReentrant returns (uint256 requestId) {
        if (vaultStatus != VaultStatus.LOOTED_BY_COMMUNITY) revert InvalidState();
        uint256 amount = lootPendingStableUsd;
        if (amount == 0) revert NothingToSwap();

        lootPendingStableUsd = 0;
        stablecoin.safeApprove(flapVaultEx, amount);
        requestId = IFlapVaultEx(flapVaultEx).requestSwap(
            IFlapVaultEx.ExactInputParams({inputToken: stablecoin, outputToken: wbnb, inputAmount: amount})
        );
        stablecoin.safeApprove(flapVaultEx, 0);

        swapRequests[requestId] = SwapKind.LOOT_TO_WBNB;
        swapRequestAmounts[requestId] = amount;
        emit LootConversionRequested(requestId, amount);
    }

    /// @inheritdoc IFlapVaultExConsumer
    /// @dev Must stay comfortably within FlapVaultEx's 200,000 callback gas limit.
    function onFlapVaultExSettled(uint256 requestId, uint8 status, address token, uint256 amount) external override {
        if (msg.sender != flapVaultEx) revert NotFlapVaultEx();
        SwapKind kind = swapRequests[requestId];
        if (kind == SwapKind.NONE) revert UnknownSwapRequest();
        delete swapRequests[requestId];
        delete swapRequestAmounts[requestId];

        if (kind == SwapKind.TAX_TO_STABLE) {
            if (status == VAULTEX_FULFILLED && token == stablecoin) {
                uint256 plat = (amount * platformCutBps) / TOTAL_BPS;
                uint256 shill = (amount * SHILL_POOL_BPS) / TOTAL_BPS;
                uint256 creatorOrLoot = amount - plat - shill;

                platformTotalUsd += plat;
                shillPoolUsd += shill;
                if (vaultStatus == VaultStatus.LOOTED_BY_COMMUNITY) {
                    lootPendingStableUsd += creatorOrLoot;
                } else {
                    creatorEscrowUsd += creatorOrLoot;
                }
                if (plat > 0) stablecoin.safeTransfer(platformTreasury, plat);
            } else if (status == VAULTEX_REFUNDED && token == wbnb && amount > 0) {
                // Unwrap refunded WBNB back into native balance cleanly
                IWETH9(wbnb).withdraw(amount);
                totalNativeRecognized += amount;
            }
        } else if (kind == SwapKind.LOOT_TO_WBNB) {
            if (status == VAULTEX_FULFILLED && token == wbnb) {
                lootWbnbReady += amount;
            } else if (status == VAULTEX_REFUNDED && token == stablecoin) {
                lootPendingStableUsd += amount;
            }
        }

        emit VaultExSettled(requestId, kind, status, token, amount);
    }

    /// @notice Push settled WBNB loot into the token's IDividend contract so FlapTokenLocker stakers earn it.
    function flushLootDividends() external nonReentrant {
        if (vaultStatus != VaultStatus.LOOTED_BY_COMMUNITY) revert InvalidState();
        uint256 amount = lootWbnbReady;
        if (amount == 0) revert NothingToSwap();

        address dividend = ITaxTokenDividend(taxToken).dividendContract();
        if (dividend == address(0)) revert ZeroDividendContract();

        lootWbnbReady = 0;
        totalLootDividendsFlushed += amount;
        wbnb.safeApprove(dividend, amount);
        IDividend(dividend).deposit(amount);
        wbnb.safeApprove(dividend, 0);
        emit LootDividendsFlushed(dividend, amount);
    }

    /// @notice Expected tweet substring for Creator claim (case-sensitive):
    ///         "claimarena:<vault_lowercase>:<claimer_lowercase>"
    function expectedCreatorSubstring(address claimer) public view returns (string memory) {
        return string.concat("claimarena:", Strings.toHexString(address(this)), ":", Strings.toHexString(claimer));
    }

    /// @notice Expected tweet substring for Shill-to-Earn claim (case-sensitive):
    ///         "shill:<vault_lowercase>:<claimer_lowercase>"
    function expectedShillSubstring(address claimer) public view returns (string memory) {
        return string.concat("shill:", Strings.toHexString(address(this)), ":", Strings.toHexString(claimer));
    }

    /// @notice Target X handle verifies tweet on-chain via XGeneralVerifier and claims 65% escrow + Token Dock reserve.
    function claimAsCreator(XGeneralProof calldata proof, bytes calldata signature) external nonReentrant {
        _claimAsCreator(msg.sender, proof, signature);
    }

    /// @notice Relayable creator claim where `recipient` is cryptographically bound inside the verified tweet substring.
    function claimAsCreatorFor(address recipient, XGeneralProof calldata proof, bytes calldata signature)
        external
        nonReentrant
    {
        if (recipient == address(0)) revert ZeroAddress();
        _claimAsCreator(recipient, proof, signature);
    }

    function _claimAsCreator(address recipient, XGeneralProof calldata proof, bytes calldata signature) internal {
        if (vaultStatus != VaultStatus.CLAIM_CLOCK) revert InvalidState();
        if (block.timestamp >= creatorClaimDeadline) revert InvalidState();
        if (keccak256(bytes(proof.xHandle)) != keccak256(bytes(targetXHandle))) revert WrongXHandle();
        if (proof.tweetId <= lastCreatorTweetId) revert ReplayTweet();
        if (keccak256(bytes(proof.substring)) != keccak256(bytes(expectedCreatorSubstring(recipient)))) {
            revert WrongSubstring();
        }
        if (!IXGeneralVerifier(xVerifier).verify(proof, signature)) revert InvalidProof();

        lastCreatorTweetId = proof.tweetId;
        vaultStatus = VaultStatus.CLAIMED_BY_CREATOR;
        verifiedCreatorWallet = recipient;

        uint256 usdPayout = creatorEscrowUsd;
        creatorEscrowUsd = 0;
        totalCreatorClaimedUsd += usdPayout;

        if (usdPayout > 0) stablecoin.safeTransfer(recipient, usdPayout);

        uint256 reserveOut = 0;
        if (dockDeposited) {
            address dockRouter = _getTokenDockRouter();
            reserveOut = ITokenDock(dockRouter).balanceOf(taxToken, address(this));
            if (reserveOut > 0) {
                ITokenDock(dockRouter).withdraw(taxToken, reserveOut, recipient);
            }
        }

        emit CreatorClaimed(recipient, proof.xHandle, usdPayout, reserveOut);
    }

    /// @notice Community promoters verify X posts on-chain via XGeneralVerifier to earn from the 25% Shill Pool.
    function claimShillBounty(XGeneralProof calldata proof, bytes calldata signature) external nonReentrant {
        _claimShillBounty(msg.sender, proof, signature);
    }

    /// @notice Relayable shill claim where `recipient` is bound inside the verified tweet substring.
    function claimShillBountyFor(address recipient, XGeneralProof calldata proof, bytes calldata signature)
        external
        nonReentrant
    {
        if (recipient == address(0)) revert ZeroAddress();
        _claimShillBounty(recipient, proof, signature);
    }

    function _claimShillBounty(address recipient, XGeneralProof calldata proof, bytes calldata signature) internal {
        if (shillPoolUsd == 0) revert InsufficientShillPool();
        if (shillClaimedByXId[proof.xId] || shillClaimedByWallet[recipient]) revert ShillAlreadyClaimed();
        if (proof.tweetId <= lastShillTweetId[proof.xId]) revert ReplayTweet();
        if (keccak256(bytes(proof.substring)) != keccak256(bytes(expectedShillSubstring(recipient)))) {
            revert WrongSubstring();
        }
        if (!IXGeneralVerifier(xVerifier).verify(proof, signature)) revert InvalidProof();

        lastShillTweetId[proof.xId] = proof.tweetId;
        shillClaimedByXId[proof.xId] = true;
        shillClaimedByWallet[recipient] = true;

        uint256 payout = shillPoolUsd >= shillRewardUsd ? shillRewardUsd : shillPoolUsd;
        shillPoolUsd -= payout;
        totalShillPaidUsd += payout;

        _shillRecords.push(
            ShillRecord({
                claimer: recipient,
                xHandle: proof.xHandle,
                amountUsd: payout,
                timestamp: uint64(block.timestamp)
            })
        );

        stablecoin.safeTransfer(recipient, payout);
        emit ShillBountyClaimed(recipient, proof.xId, proof.xHandle, payout);
    }

    /// @inheritdoc ITriggerReceiver
    /// @dev Called by FlapTriggerService after `creatorClaimDeadline` to unlock unclaimed creator escrow for Token Lockers.
    function trigger(uint256 requestId) external nonReentrant override {
        if (msg.sender != triggerService) revert NotTriggerService();
        if (requestId != expiryTriggerRequestId || triggerExecuted) revert InvalidState();
        if (block.timestamp < creatorClaimDeadline) revert DeadlineNotReached();

        triggerExecuted = true;
        _executeLootTransition();
    }

    /// @notice Permissionless fallback if Trigger Service is delayed beyond the grace period.
    function expireIfDeadlinePassed() external nonReentrant {
        if (block.timestamp < creatorClaimDeadline + FALLBACK_GRACE_PERIOD) revert DeadlineNotReached();
        if (vaultStatus != VaultStatus.CLAIM_CLOCK) revert InvalidState();
        triggerExecuted = true;
        _executeLootTransition();
    }

    function _executeLootTransition() internal {
        if (vaultStatus != VaultStatus.CLAIM_CLOCK) return;
        vaultStatus = VaultStatus.LOOTED_BY_COMMUNITY;
        uint256 moved = creatorEscrowUsd;
        creatorEscrowUsd = 0;
        lootPendingStableUsd += moved;
        emit VaultLooted(moved, block.timestamp);
    }

    function shillRecordsCount() external view returns (uint256) {
        return _shillRecords.length;
    }

    function getShillRecords(uint256 offset, uint256 limit) external view returns (ShillRecord[] memory out) {
        uint256 len = _shillRecords.length;
        if (offset >= len) return new ShillRecord[](0);
        uint256 end = offset + limit;
        if (end > len) end = len;
        out = new ShillRecord[](end - offset);
        for (uint256 i = offset; i < end; ++i) {
            out[i - offset] = _shillRecords[i];
        }
    }

    function dockReserveBalance() external view returns (uint256) {
        if (!dockDeposited) return 0;
        return ITokenDock(_getTokenDockRouter()).balanceOf(taxToken, address(this));
    }

    // ─────────────────────────────────────────────────────────────────────────
    // IDirectLaunchVault
    // ─────────────────────────────────────────────────────────────────────────

    function description() public view override returns (string memory) {
        string memory statusStr = vaultStatus == VaultStatus.CLAIM_CLOCK
            ? "CLAIM_CLOCK"
            : vaultStatus == VaultStatus.CLAIMED_BY_CREATOR ? "CLAIMED_BY_CREATOR" : "LOOTED_BY_COMMUNITY";
        return string.concat(
            "ClaimArenaVault: native BNB tax converts via FlapVaultEx to stablecoin split 65% creator escrow (@",
            targetXHandle,
            "), 25% X-verified shill bounties, ",
            uint256(platformCutBps).toString(),
            " bps protocol fee to ",
            Strings.toHexString(platformTreasury),
            ". 15% token reserve held in Token Dock. Status: ",
            statusStr,
            "."
        );
    }

    function vaultUISchema() public pure override returns (VaultUISchema memory schema) {
        schema.vaultType = "ClaimArenaVault";
        schema.description =
            "Creator bounty escrow + X-verified shill arena powered by FlapVaultEx, XGeneralVerifier, TriggerService & TokenLocker.";
        schema.methods = new VaultMethodSchema[](4);

        schema.methods[0].name = "creatorEscrowUsd";
        schema.methods[0].description = "Escrowed stablecoin waiting for @xHandle claim.";
        schema.methods[0].outputs = new FieldDescriptor[](1);
        schema.methods[0].outputs[0] = FieldDescriptor("amount", "uint256", "Stablecoin amount", 18);

        schema.methods[1].name = "shillPoolUsd";
        schema.methods[1].description = "Remaining Shill-to-Earn bounty pool.";
        schema.methods[1].outputs = new FieldDescriptor[](1);
        schema.methods[1].outputs[0] = FieldDescriptor("amount", "uint256", "Stablecoin amount", 18);

        schema.methods[2].name = "convertTaxToStable";
        schema.methods[2].description = "Wrap BNB tax to WBNB and swap to stablecoin via FlapVaultEx.";
        schema.methods[2].isWriteMethod = true;

        schema.methods[3].name = "flushLootDividends";
        schema.methods[3].description = "Deposit looted WBNB into IDividend for FlapTokenLocker stakers.";
        schema.methods[3].isWriteMethod = true;
    }
}
