// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {ClonesUpgradeable} from "@openzeppelin-contracts-upgradeable/proxy/ClonesUpgradeable.sol";
import {IPortal} from "src/flap/IPortal.sol";
import {ClaimArenaLauncherFactory} from "src/claim-arena/ClaimArenaLauncherFactory.sol";
import {ClaimArenaLauncher, ClaimArenaConfig} from "src/claim-arena/ClaimArenaLauncher.sol";
import {ClaimArenaVault} from "src/claim-arena/ClaimArenaVault.sol";

/// @notice Creates a live ClaimArenaLauncher on BSC Testnet, funds 0.05 tBNB,
///         triggers launchTaxTokenV2(), and claims contributor tokens.
contract TestLaunchOnTestnet is Script {
    address constant PORTAL = 0x000042108465206185A077Edc3F3fd2b49060000;
    address constant TOKEN_IMPL = 0x7777c57ff7dc441c1715b2e36fa581c48B782222;
    address constant LAUNCHER_FACTORY = 0x4D36b8dE300B51f95fD92f651A75D7bd4c3aa883;
    address constant VAULT_FACTORY = 0x6Cd702De53A68E63f14e083d980CC32A15F82295;

    function _mineSalt(bytes32 seed) internal pure returns (bytes32 salt) {
        for (uint256 i = 0; i < 200_000; ++i) {
            salt = keccak256(abi.encode(seed, i));
            if (uint16(uint160(ClonesUpgradeable.predictDeterministicAddress(TOKEN_IMPL, salt, PORTAL))) == 0x7777) {
                return salt;
            }
        }
        revert("salt not found");
    }

    function run() external {
        uint256 target = vm.envOr("TARGET_RAISE", uint256(0.05 ether));
        uint256 saltFee = IPortal(PORTAL).SALT_LOCK_FEE();
        bytes32 salt = _mineSalt(keccak256(abi.encodePacked("claim-arena-live", block.timestamp)));

        ClaimArenaConfig memory cfg = ClaimArenaConfig({
            name: "ClaimArena Live",
            symbol: "CALIVE",
            meta: "bafkreig4y5nwb4izyilbbmiydumvkld446d4k7j4ohg3x3q2lfel3fo4yq",
            salt: salt,
            targetXHandle: "cz_demo",
            targetRaise: target,
            saleDuration: 3600,
            claimDuration: 120,
            vaultFactory: VAULT_FACTORY,
            taxRateBps: 500
        });

        vm.startBroadcast();
        address launcherAddr = IPortal(PORTAL).newLauncher{value: saltFee}(LAUNCHER_FACTORY, abi.encode(cfg));
        ClaimArenaLauncher launcher = ClaimArenaLauncher(payable(launcherAddr));
        launcher.contribute{value: target}();
        launcher.claim();
        vm.stopBroadcast();

        ClaimArenaVault vault = ClaimArenaVault(payable(launcher.vault()));
        console2.log("Launcher:", launcherAddr);
        console2.log("Token:", launcher.token());
        console2.log("Pool:", launcher.pool());
        console2.log("Vault:", address(vault));
        console2.log("TriggerScheduled:", vault.triggerScheduled());
        console2.log("DockReserve:", vault.dockReserveBalance());
    }
}
