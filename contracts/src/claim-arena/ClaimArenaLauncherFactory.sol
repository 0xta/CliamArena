// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {LibClone} from "solady/utils/LibClone.sol";
import {UpgradeableBeacon} from "solady/utils/UpgradeableBeacon.sol";
import {LauncherFactoryBase} from "src/flap/LauncherFactoryBase.sol";
import {LauncherDataSchema, FieldDescriptor} from "src/flap/IVaultSchemas.sol";
import {ClaimArenaLauncher, ClaimArenaConfig} from "./ClaimArenaLauncher.sol";
import {XGeneralProof} from "./IClaimArenaInfra.sol";

interface IClaimArenaVaultRelay {
    function claimAsCreatorFor(address recipient, XGeneralProof calldata proof, bytes calldata signature) external;
    function claimShillBountyFor(address recipient, XGeneralProof calldata proof, bytes calldata signature) external;
}

/// @title ClaimArenaLauncherFactory
/// @notice Launcher factory for ClaimArena (inherits `LauncherFactoryBase`).
///         Deploys `ClaimArenaLauncher` beacon proxies and maintains an on-chain registry
///         for the backend-free Arena Lobby UI.
contract ClaimArenaLauncherFactory is LauncherFactoryBase {
    address public immutable hub;
    address public immutable guardian;
    address public immutable beacon;
    address public immutable pairedVaultFactory;

    // Platform & FLAP Infra config (Guardian-managed)
    address public platformTreasury;
    address public wbnb;
    address public stablecoin;
    address public flapVaultEx;
    address public xVerifier;
    address public triggerService;

    uint16 public launchFeeBps = 200; // 2% of raised BNB
    uint16 public vaultFeeBps = 1000; // 10% of settled tax stablecoin
    uint256 public minSwapNative = 0.005 ether;
    uint256 public shillRewardUsd = 10 ether; // 10 tUSDT per verified shill post

    uint256 public constant MIN_TARGET = 0.02 ether; // Testnet-friendly demo minimum
    uint256 public constant MAX_TARGET = 10_000 ether;
    uint256 public constant MIN_DURATION = 60; // 60s for live demo
    uint256 public constant MAX_SALE_DURATION = 30 days;
    uint256 public constant MAX_CLAIM_DURATION = 90 days;
    uint16 public constant MAX_TAX_BPS = 1000; // <= 10%

    address[] private _allLaunchers;
    mapping(address launcher => bool known) public isOurLauncher;

    error ZeroAddress();
    error WrongVaultFactory(address got, address expected);
    error TargetOutOfRange(uint256 got);
    error DurationOutOfRange(uint256 got);
    error TaxRateOutOfRange(uint16 got);
    error EmptyField();
    error InvalidXHandle();
    error InvalidData();
    error InvalidFeeConfig();

    event ClaimArenaLauncherCreated(
        address indexed launcher, address indexed creator, bytes32 launchSalt, string targetXHandle
    );
    event FlapLauncherImplementationUpgraded(address implementation);
    event PlatformConfigUpdated(address treasury, uint16 launchFeeBps, uint16 vaultFeeBps);

    struct FactoryInit {
        address hub;
        address guardian;
        address pairedVaultFactory;
        address platformTreasury;
        address wbnb;
        address stablecoin;
        address flapVaultEx;
        address xVerifier;
        address triggerService;
    }

    constructor(FactoryInit memory init) {
        if (
            init.hub == address(0) || init.guardian == address(0) || init.pairedVaultFactory == address(0)
                || init.platformTreasury == address(0) || init.wbnb == address(0) || init.stablecoin == address(0)
                || init.flapVaultEx == address(0) || init.xVerifier == address(0) || init.triggerService == address(0)
        ) revert ZeroAddress();

        hub = init.hub;
        guardian = init.guardian;
        pairedVaultFactory = init.pairedVaultFactory;
        platformTreasury = init.platformTreasury;
        wbnb = init.wbnb;
        stablecoin = init.stablecoin;
        flapVaultEx = init.flapVaultEx;
        xVerifier = init.xVerifier;
        triggerService = init.triggerService;
        beacon = address(new UpgradeableBeacon(address(this), address(new ClaimArenaLauncher())));
    }

    function _getHub() internal view override returns (address) {
        return hub;
    }

    function _getGuardian() internal view override returns (address) {
        return guardian;
    }

    function _newLauncher(address creator, bytes calldata data) internal override returns (address launcher) {
        ClaimArenaConfig memory c = abi.decode(data, (ClaimArenaConfig));
        if (keccak256(abi.encode(c)) != keccak256(data)) revert InvalidData();

        if (c.vaultFactory != pairedVaultFactory) revert WrongVaultFactory(c.vaultFactory, pairedVaultFactory);
        if (c.targetRaise < MIN_TARGET || c.targetRaise > MAX_TARGET) revert TargetOutOfRange(c.targetRaise);
        if (c.saleDuration < MIN_DURATION || c.saleDuration > MAX_SALE_DURATION) {
            revert DurationOutOfRange(c.saleDuration);
        }
        if (c.claimDuration < MIN_DURATION || c.claimDuration > MAX_CLAIM_DURATION) {
            revert DurationOutOfRange(c.claimDuration);
        }
        if (c.taxRateBps == 0 || c.taxRateBps > MAX_TAX_BPS) revert TaxRateOutOfRange(c.taxRateBps);
        if (bytes(c.name).length == 0 || bytes(c.symbol).length == 0 || c.salt == bytes32(0)) revert EmptyField();
        _validateLowercaseHandle(c.targetXHandle);

        launcher = LibClone.deployDeterministicERC1967BeaconProxy(beacon, c.salt);
        ClaimArenaLauncher(payable(launcher)).initialize{value: msg.value}(
            ClaimArenaLauncher.InitArgs({
                hub: hub,
                guardian: guardian,
                creator: creator,
                platformTreasury: platformTreasury,
                triggerService: triggerService,
                launchFeeBps: launchFeeBps,
                config: c
            })
        );

        isOurLauncher[launcher] = true;
        _allLaunchers.push(launcher);
        emit ClaimArenaLauncherCreated(launcher, creator, c.salt, c.targetXHandle);
    }

    /// @dev Enforces lowercase ASCII handle `[a-z0-9_]{1,32}` so it always matches XGeneralVerifier.
    function _validateLowercaseHandle(string memory handle) internal pure {
        bytes memory b = bytes(handle);
        if (b.length == 0 || b.length > 32) revert InvalidXHandle();
        for (uint256 i = 0; i < b.length; ++i) {
            bytes1 ch = b[i];
            bool ok = (ch >= 0x61 && ch <= 0x7a) || (ch >= 0x30 && ch <= 0x39) || ch == 0x5f;
            if (!ok) revert InvalidXHandle();
        }
    }

    function setPlatformConfig(
        address treasury_,
        uint16 launchFeeBps_,
        uint16 vaultFeeBps_,
        uint256 minSwapNative_,
        uint256 shillRewardUsd_
    ) external onlyGuardian {
        if (treasury_ == address(0)) revert ZeroAddress();
        if (launchFeeBps_ > 500 || vaultFeeBps_ > 2000) revert InvalidFeeConfig();
        platformTreasury = treasury_;
        launchFeeBps = launchFeeBps_;
        vaultFeeBps = vaultFeeBps_;
        minSwapNative = minSwapNative_;
        shillRewardUsd = shillRewardUsd_;
        emit PlatformConfigUpdated(treasury_, launchFeeBps_, vaultFeeBps_);
    }

    function upgradeVaultImplementation(address newImplementation) external override onlyGuardian {
        UpgradeableBeacon(beacon).upgradeTo(newImplementation);
        emit FlapLauncherImplementationUpgraded(newImplementation);
    }

    function beaconImplementation() external view returns (address) {
        return UpgradeableBeacon(beacon).implementation();
    }

    function launchersCount() external view returns (uint256) {
        return _allLaunchers.length;
    }

    function launcherAt(uint256 index) external view returns (address) {
        return _allLaunchers[index];
    }

    function vaultOf(address launcher) external view returns (address) {
        if (!isOurLauncher[launcher]) return address(0);
        return ClaimArenaLauncher(payable(launcher)).vault();
    }

    function tokenOf(address launcher) external view returns (address) {
        if (!isOurLauncher[launcher]) return address(0);
        return ClaimArenaLauncher(payable(launcher)).token();
    }

    /// @notice Relay verified X creator claim to a Vault created by one of our Launchers.
    function relayCreatorClaim(
        address launcher,
        address recipient,
        XGeneralProof calldata proof,
        bytes calldata signature
    ) external {
        if (!isOurLauncher[launcher]) revert InvalidData();
        address vault = ClaimArenaLauncher(payable(launcher)).vault();
        if (vault == address(0)) revert ZeroAddress();
        IClaimArenaVaultRelay(vault).claimAsCreatorFor(recipient, proof, signature);
    }

    /// @notice Relay verified X shill claim to a Vault created by one of our Launchers.
    function relayShillClaim(
        address launcher,
        address recipient,
        XGeneralProof calldata proof,
        bytes calldata signature
    ) external {
        if (!isOurLauncher[launcher]) revert InvalidData();
        address vault = ClaimArenaLauncher(payable(launcher)).vault();
        if (vault == address(0)) revert ZeroAddress();
        IClaimArenaVaultRelay(vault).claimShillBountyFor(recipient, proof, signature);
    }

    function getLaunchers(uint256 offset, uint256 limit) external view returns (address[] memory out) {
        uint256 len = _allLaunchers.length;
        if (offset >= len) return new address[](0);
        uint256 end = offset + limit;
        if (end > len) end = len;
        out = new address[](end - offset);
        for (uint256 i = offset; i < end; ++i) {
            out[i - offset] = _allLaunchers[i];
        }
    }

    function launcherDataSchema() external pure override returns (LauncherDataSchema memory schema) {
        schema.description =
            "ClaimArena: summon a Pool Launch token for any @xHandle. 2% launch fee, 98% pool BNB, burned LP, VaultEX stablecoin escrow (65% creator / 25% shill / 10% platform), TriggerService loot fallback.";
        FieldDescriptor[] memory f = new FieldDescriptor[](10);
        f[0] = FieldDescriptor("name", "string", "Token name", 0);
        f[1] = FieldDescriptor("symbol", "string", "Token symbol", 0);
        f[2] = FieldDescriptor("meta", "string", "Metadata URI", 0);
        f[3] = FieldDescriptor("salt", "bytes32", "Vanity launch salt", 0);
        f[4] = FieldDescriptor("targetXHandle", "string", "Lowercase X handle without @", 0);
        f[5] = FieldDescriptor("targetRaise", "uint256", "BNB target in wei", 18);
        f[6] = FieldDescriptor("saleDuration", "uint256", "Fundraise seconds", 0);
        f[7] = FieldDescriptor("claimDuration", "uint256", "Creator claim window seconds", 0);
        f[8] = FieldDescriptor("vaultFactory", "address", "Paired ClaimArenaVaultFactory", 0);
        f[9] = FieldDescriptor("taxRateBps", "uint16", "Buy/sell tax bps (100-1000)", 0);
        schema.fields = f;
    }
}
