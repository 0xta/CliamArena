// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Initializable} from "@openzeppelin-contracts-upgradeable/proxy/utils/Initializable.sol";
import {ReentrancyGuardUpgradeable} from "@openzeppelin-contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import {SafeTransferLib} from "solady/utils/SafeTransferLib.sol";
import {IPortalTypes, IPortal} from "src/flap/IPortal.sol";
import {LauncherBase} from "src/flap/LauncherBase.sol";
import {Distribution, DistributionTarget} from "src/flap/Distribution.sol";
import {IStrategy} from "src/flap/IStrategy.sol";
import {LaunchExtensionHelper} from "src/flap/LaunchExtensionHelper.sol";
import {LauncherDescription} from "src/flap/LauncherHelper.sol";
import {IFlapTriggerService} from "./IClaimArenaInfra.sol";

interface IClaimArenaVaultHooks {
    function depositCreatorReserveToDock() external;
    function scheduleExpiryTrigger() external payable returns (uint256);
}

struct ClaimArenaConfig {
    string name;
    string symbol;
    string meta;
    bytes32 salt;
    string targetXHandle; // lowercase X handle without '@'
    uint256 targetRaise; // in native wei (e.g. 0.1 ether on testnet)
    uint256 saleDuration; // fundraising window in seconds
    uint256 claimDuration; // post-launch creator claim clock in seconds
    address vaultFactory;
    uint16 taxRateBps; // e.g. 500 = 5% buy & sell tax
}

/// @title ClaimArenaLauncher
/// @notice Pre-launch Bounty Arena contract:
///         - Summoners contribute BNB toward `targetRaise` with live Leaderboard tracking.
///         - When `raised == targetRaise`, atomically deducts 2% platform fee, schedules
///           TriggerService expiry, calls `Portal.launchTaxTokenV2`, deposits 15% creator
///           reserve into Token Dock via `ClaimArenaVault`, and leaves 35% claimable pro rata
///           by contributors (`claim()`).
///         - If `saleDeadline` passes below target, contributors call `refund()`.
contract ClaimArenaLauncher is LauncherBase, Initializable, ReentrancyGuardUpgradeable, IStrategy {
    using SafeTransferLib for address;

    uint256 public constant TOTAL_SUPPLY = 1_000_000 ether;
    uint256 public constant POOL_TOKEN = 500_000 ether; // 50% DEX pool
    uint256 public constant CONTRIBUTOR_TOKEN = 350_000 ether; // 35% pro-rata contributors
    uint256 public constant CREATOR_RESERVE_TOKEN = 150_000 ether; // 15% creator dock reserve
    uint256 internal constant DISTRIBUTED_TOKEN = CONTRIBUTOR_TOKEN + CREATOR_RESERVE_TOKEN;
    uint16 public constant TOTAL_BPS = 10_000;

    address public hub;
    address public guardianAddr;
    address public creator;
    address public platformTreasury;
    address public triggerService;
    address public vaultFactory;

    bytes32 public launchSalt;
    uint256 public targetRaise;
    uint256 public saleDeadline;
    uint256 public claimDuration;
    uint16 public launchFeeBps;
    uint16 public taxRateBps;

    string public name;
    string public symbol;
    string public meta;
    string public targetXHandle;

    uint256 public raised;
    mapping(address account => uint256 amount) public contributions;
    address[] private _contributors;
    mapping(address account => bool seen) private _isContributor;

    bool public launched;
    bool public launching;
    bool internal distributionInitialized;

    address public token;
    address public pool;
    address public vault;
    uint256 public launchTime;
    mapping(address account => uint256 amount) public claimed;

    event Contributed(address indexed account, uint256 amount, uint256 totalRaised);
    event Launched(
        address indexed token, address indexed pool, address indexed vault, uint256 poolQuote, uint256 platformFee
    );
    event Claimed(address indexed account, uint256 amount);
    event Refunded(address indexed account, uint256 amount);

    error InvalidConfig();
    error SaleClosed();
    error ZeroContribution();
    error TargetExceeded();
    error LaunchInProgress();
    error UnauthorizedDistribution();
    error NotLaunched();
    error NothingToClaim();
    error RefundUnavailable();
    error NothingToRefund();
    error LaunchFailedNoVault();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    struct InitArgs {
        address hub;
        address guardian;
        address creator;
        address platformTreasury;
        address triggerService;
        uint16 launchFeeBps;
        ClaimArenaConfig config;
    }

    function initialize(InitArgs calldata args) external payable initializer {
        __ReentrancyGuard_init();

        ClaimArenaConfig calldata c = args.config;
        if (
            args.hub == address(0) || args.guardian == address(0) || args.creator == address(0)
                || args.platformTreasury == address(0) || args.triggerService == address(0)
                || c.vaultFactory == address(0)
        ) revert InvalidConfig();
        if (c.salt == bytes32(0) || c.targetRaise == 0 || c.saleDuration == 0 || c.claimDuration == 0) {
            revert InvalidConfig();
        }

        hub = args.hub;
        guardianAddr = args.guardian;
        creator = args.creator;
        platformTreasury = args.platformTreasury;
        triggerService = args.triggerService;
        launchFeeBps = args.launchFeeBps;

        launchSalt = c.salt;
        targetRaise = c.targetRaise;
        saleDeadline = block.timestamp + c.saleDuration;
        claimDuration = c.claimDuration;
        vaultFactory = c.vaultFactory;
        taxRateBps = c.taxRateBps;
        name = c.name;
        symbol = c.symbol;
        meta = c.meta;
        targetXHandle = c.targetXHandle;

        uint256 saltFee = IPortal(args.hub).SALT_LOCK_FEE();
        if (msg.value != saltFee) revert InvalidConfig();
        IPortal(args.hub).lockSalt{value: saltFee}(c.salt, uint8(IPortalTypes.LaunchKind.DIRECT_V2_POOL_TAX));
    }

    function _getHub() internal view override returns (address) {
        return hub;
    }

    function _getGuardian() internal view override returns (address) {
        return guardianAddr;
    }

    function _description() internal view override returns (LauncherDescription memory d) {
        d.name = name;
        d.symbol = symbol;
        d.quoteToken = address(0);
        d.targetRaise = targetRaise;
        d.poolTokenRatio = (POOL_TOKEN * 1e18) / TOTAL_SUPPLY;
        d.titleZh = unicode"ClaimArena 赏金发射";
        d.titleEn = "ClaimArena Bounty Launch";
        d.summaryZh =
            unicode"社区众筹发射代币并燃烧 LP。交易税通过 VaultEX 转为稳定币托管等待 X 创作者验证领取，超时则由 Trigger Service 解锁给锁仓者。";
        d.summaryEn =
            "Community funds pool launch with burned LP. Tax revenue swaps via VaultEX into stablecoin escrow for @xHandle (X Verifier); if unclaimed by deadline, Trigger Service unlocks it for Token Lockers.";
    }

    /// @notice Contribute native BNB. Reaches `targetRaise` -> launches atomically in the same transaction.
    function contribute() external payable nonReentrant {
        if (launching || launched) revert LaunchInProgress();
        if (block.timestamp >= saleDeadline) revert SaleClosed();
        if (msg.value == 0) revert ZeroContribution();
        if (raised + msg.value > targetRaise) revert TargetExceeded();

        if (!_isContributor[msg.sender]) {
            _isContributor[msg.sender] = true;
            _contributors.push(msg.sender);
        }
        raised += msg.value;
        contributions[msg.sender] += msg.value;
        emit Contributed(msg.sender, msg.value, raised);

        if (raised == targetRaise) _launch();
    }

    function refund() external nonReentrant {
        if (launched || raised == targetRaise || block.timestamp < saleDeadline) revert RefundUnavailable();
        uint256 amount = contributions[msg.sender];
        if (amount == 0) revert NothingToRefund();

        contributions[msg.sender] = 0;
        raised -= amount;
        msg.sender.safeTransferETH(amount);
        emit Refunded(msg.sender, amount);
    }

    function _launch() private {
        uint256 totalFee = (targetRaise * launchFeeBps) / TOTAL_BPS;
        uint256 poolQuote = targetRaise - totalFee;

        IPortalTypes.CreateTaxTokenParams memory p = _buildParams(poolQuote);
        Distribution memory dist = Distribution({
            target: DistributionTarget.EXPLICIT,
            strategy: address(this),
            amount: uint128(DISTRIBUTED_TOKEN),
            configData: ""
        });
        IPortalTypes.CreatorBuyParams memory creatorBuy;

        launching = true;
        (address token_, address pool_) = IPortal(hub).launchTaxTokenV2{value: poolQuote}(p, dist, creatorBuy);
        launching = false;

        launched = true;
        launchTime = block.timestamp;
        token = token_;
        pool = pool_;

        (address vault_,) = IPortal(hub).getLaunchVault(token_);
        if (vault_ == address(0)) revert LaunchFailedNoVault();
        vault = vault_;

        // Transfer 15% creator reserve to Vault and lock inside FLAP Token Dock
        token_.safeApprove(vault_, CREATOR_RESERVE_TOKEN);
        IClaimArenaVaultHooks(vault_).depositCreatorReserveToDock();
        token_.safeApprove(vault_, 0);

        // Pay Trigger Service fee out of the 2% launch fee, send remainder to platformTreasury
        uint256 triggerFee = IFlapTriggerService(triggerService).getFee();
        if (totalFee >= triggerFee) {
            IClaimArenaVaultHooks(vault_).scheduleExpiryTrigger{value: triggerFee}();
            uint256 netPlatformFee = totalFee - triggerFee;
            if (netPlatformFee > 0) platformTreasury.safeTransferETH(netPlatformFee);
        } else if (totalFee > 0) {
            platformTreasury.safeTransferETH(totalFee);
        }

        emit Launched(token_, pool_, vault_, poolQuote, totalFee);
    }

    function initializeDistribution(address token_, uint256 amount, bytes calldata, bytes32) external override onlyHub {
        if (!launching || distributionInitialized) revert UnauthorizedDistribution();
        if (token_ == address(0) || amount != DISTRIBUTED_TOKEN) revert InvalidConfig();
        distributionInitialized = true;
        token = token_;
        token_.safeTransferFrom(msg.sender, address(this), amount);
        emit FlapDistributionInitialized(token_, amount);
    }

    /// @notice Claim contributor's pro-rata share of the 35% contributor supply.
    function claim() external nonReentrant {
        if (!launched) revert NotLaunched();
        uint256 entitled = (contributions[msg.sender] * CONTRIBUTOR_TOKEN) / targetRaise;
        uint256 amount = entitled - claimed[msg.sender];
        if (amount == 0) revert NothingToClaim();

        claimed[msg.sender] = entitled;
        token.safeTransfer(msg.sender, amount);
        emit Claimed(msg.sender, amount);
    }

    function claimableTokens(address account) external view returns (uint256) {
        if (!launched) return 0;
        uint256 entitled = (contributions[account] * CONTRIBUTOR_TOKEN) / targetRaise;
        return entitled > claimed[account] ? entitled - claimed[account] : 0;
    }

    function contributorsCount() external view returns (uint256) {
        return _contributors.length;
    }

    function getContributors(uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory addrs, uint256[] memory amounts)
    {
        uint256 len = _contributors.length;
        if (offset >= len) return (new address[](0), new uint256[](0));
        uint256 end = offset + limit;
        if (end > len) end = len;
        uint256 count = end - offset;
        addrs = new address[](count);
        amounts = new uint256[](count);
        for (uint256 i = 0; i < count; ++i) {
            address a = _contributors[offset + i];
            addrs[i] = a;
            amounts[i] = contributions[a];
        }
    }

    function _buildParams(uint256 poolQuote) private view returns (IPortalTypes.CreateTaxTokenParams memory p) {
        p.name = name;
        p.symbol = symbol;
        p.meta = meta;
        p.totalSupply = TOTAL_SUPPLY;
        p.salt = launchSalt;
        p.quoteToken = address(0);
        p.dexId = 0;
        p.poolQuote = poolQuote;
        p.poolToken = POOL_TOKEN;
        p.buyTaxRate = taxRateBps;
        p.sellTaxRate = taxRateBps;
        p.taxDuration = 365 days;
        p.antiFarmerDuration = 1 days;
        p.feeConfigs = _feeConfigs();
        p.exemptAddrs = new address[](0);
        (p.extensionID, p.extensionData) = LaunchExtensionHelper.encodeCreator(creator);
    }

    function _feeConfigs() private view returns (IPortalTypes.FeeConfig[] memory fees) {
        fees = new IPortalTypes.FeeConfig[](2);
        fees[0] = IPortalTypes.FeeConfig({
            feeType: IPortalTypes.FeeSlotType.VAULT,
            bps: 10_000,
            configData: abi.encode(
                IPortalTypes.FeeConfigVault({vaultFactory: vaultFactory, vaultData: abi.encode(address(this))})
            )
        });
        // Tracker-only DIVIDEND slot (bps = 0, quote token WBNB) so FlapTokenLocker distributes looted dividends.
        fees[1] = IPortalTypes.FeeConfig({
            feeType: IPortalTypes.FeeSlotType.DIVIDEND,
            bps: 0,
            configData: abi.encode(
                IPortalTypes.FeeConfigDividend({
                    dividendToken: address(0), minimumShareBalance: TOTAL_SUPPLY / 10_000
                })
            )
        });
    }
}
