// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {LibClone} from "solady/utils/LibClone.sol";
import {UpgradeableBeacon} from "solady/utils/UpgradeableBeacon.sol";
import {IPortal, IPortalTypes} from "src/flap/IPortal.sol";
import {DirectLaunchVaultFactoryBase} from "src/flap/DirectLaunchVaultFactoryBase.sol";
import {Distribution} from "src/flap/Distribution.sol";
import {VaultDataSchema, FieldDescriptor, FactoryPolicy} from "src/flap/IVaultSchemas.sol";
import {ClaimArenaVault} from "./ClaimArenaVault.sol";

interface IClaimArenaLauncherCheck {
    function launching() external view returns (bool);
    function raised() external view returns (uint256);
    function targetRaise() external view returns (uint256);
}

interface IClaimArenaLauncherFactoryConfig {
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

/// @title ClaimArenaVaultFactory
/// @notice Paired Pool Launch vault factory for ClaimArena. Only deploys vaults for Launchers
///         created by `launcherFactory`.
contract ClaimArenaVaultFactory is DirectLaunchVaultFactoryBase {
    address public immutable beacon;
    address public immutable launcherFactory;
    uint16 public constant VAULT_SLOT_BPS = 10_000;
    uint256 public constant CREATOR_RESERVE_TOKEN = 150_000 ether;

    error NotFromLauncherFactory(address launcher);
    error VaultDataLauncherMismatch(address expected, address got);
    error VaultSlotBpsMismatch(uint16 got, uint16 expected);
    error NativeQuoteOnly(address quoteToken);
    error LauncherNotLaunching(address launcher);
    error LauncherNotFunded(uint256 raised, uint256 target);

    event FlapVaultImplementationUpgraded(address implementation);
    event ClaimArenaVaultCreated(address indexed vault, address indexed token, address indexed launcher);

    constructor(address launcherFactory_) {
        if (launcherFactory_ == address(0)) revert ZeroAddress();
        launcherFactory = launcherFactory_;
        beacon = address(new UpgradeableBeacon(address(this), address(new ClaimArenaVault())));
    }

    function newVault(address token, address creator, uint8 launchKind, bytes calldata launchParams)
        external
        override
        onlyHub
        returns (address vault)
    {
        (IPortalTypes.CreateTaxTokenParams memory p, Distribution memory d, bytes memory vaultData) =
            _validateLaunch(token, creator, launchKind, launchParams);
        _requireNoReserveDistribution(d);

        if (IPortal(_getHub()).getLauncher(creator).launcherFactory != launcherFactory) {
            revert NotFromLauncherFactory(creator);
        }
        if (vaultData.length != 32) revert InvalidVaultData();
        address named = abi.decode(vaultData, (address));
        if (named != creator) revert VaultDataLauncherMismatch(creator, named);

        if (p.quoteToken != address(0)) revert NativeQuoteOnly(p.quoteToken);
        uint16 slotBps = _vaultSlotBps(p.feeConfigs);
        if (slotBps != VAULT_SLOT_BPS) revert VaultSlotBpsMismatch(slotBps, VAULT_SLOT_BPS);

        IClaimArenaLauncherCheck l = IClaimArenaLauncherCheck(creator);
        if (!l.launching()) revert LauncherNotLaunching(creator);
        if (l.raised() != l.targetRaise()) revert LauncherNotFunded(l.raised(), l.targetRaise());

        vault = LibClone.deployDeterministicERC1967BeaconProxy(beacon, bytes32(uint256(uint160(token))));
        ClaimArenaVault(payable(vault)).initialize(
            ClaimArenaVault.InitParams({
                taxToken: token,
                launcher: creator,
                configSource: launcherFactory,
                creatorReserveAmount: CREATOR_RESERVE_TOKEN
            })
        );
        emit ClaimArenaVaultCreated(vault, token, creator);
    }

    function _vaultSlotBps(IPortalTypes.FeeConfig[] memory fees) internal view returns (uint16) {
        for (uint256 i; i < fees.length; ++i) {
            if (fees[i].feeType != IPortalTypes.FeeSlotType.VAULT) continue;
            IPortalTypes.FeeConfigVault memory v = abi.decode(fees[i].configData, (IPortalTypes.FeeConfigVault));
            if (v.vaultFactory == address(this)) return fees[i].bps;
        }
        return 0;
    }

    function vaultDataSchema() public pure override returns (VaultDataSchema memory schema) {
        schema.description =
            "ClaimArenaVault: converts tax BNB via FlapVaultEx to stablecoin (65% creator X-escrow, 25% shill bounties, 10% platform) with TriggerService loot fallback.";
        schema.fields = new FieldDescriptor[](1);
        schema.fields[0] = FieldDescriptor("launcher", "address", "The launching ClaimArenaLauncher", 0);
    }

    function isQuoteTokenSupported(address quoteToken) public pure override returns (bool) {
        return quoteToken == address(0);
    }

    function factorySpecVersion() public pure override returns (string memory) {
        return "pl-v1";
    }

    function tokenCreationPolicies() public pure override returns (FactoryPolicy[] memory policies) {
        policies = new FactoryPolicy[](2);
        policies[0] = FactoryPolicy({
            target: "quoteToken", operator: "eq", value: abi.encode(address(0)), description: "Native BNB quote only."
        });
        policies[1] = FactoryPolicy({
            target: "vaultSlotBps",
            operator: "eq",
            value: abi.encode(uint256(VAULT_SLOT_BPS)),
            description: "The VAULT slot must receive 100% of tax revenue."
        });
    }

    function upgradeVaultImplementation(address newImplementation) external override onlyGuardian {
        UpgradeableBeacon(beacon).upgradeTo(newImplementation);
        emit FlapVaultImplementationUpgraded(newImplementation);
    }

    function beaconImplementation() external view returns (address) {
        return UpgradeableBeacon(beacon).implementation();
    }
}
