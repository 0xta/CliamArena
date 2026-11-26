// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {ClaimArenaAddresses} from "src/claim-arena/IClaimArenaInfra.sol";
import {ClaimArenaLauncherFactory} from "src/claim-arena/ClaimArenaLauncherFactory.sol";
import {ClaimArenaVaultFactory} from "src/claim-arena/ClaimArenaVaultFactory.sol";

/// @notice Deploy ClaimArenaVaultFactory + ClaimArenaLauncherFactory on BSC Testnet (97) or Mainnet (56).
/// Usage:
///   forge script script/DeployClaimArena.s.sol:DeployClaimArena \
///     --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
///     --private-key $DEPLOYER_PRIVATE_KEY --broadcast --verify
contract DeployClaimArena is Script {
    function run() external {
        ClaimArenaAddresses.InfraConfig memory infra = ClaimArenaAddresses.get();
        address treasury = vm.envOr("PLATFORM_TREASURY", msg.sender);

        vm.startBroadcast();
        uint256 nonce = vm.getNonce(msg.sender);
        address predictedLauncherFactory = vm.computeCreateAddress(msg.sender, nonce + 1);

        ClaimArenaVaultFactory vaultFactory = new ClaimArenaVaultFactory(predictedLauncherFactory);
        ClaimArenaLauncherFactory launcherFactory = new ClaimArenaLauncherFactory(
            ClaimArenaLauncherFactory.FactoryInit({
                hub: infra.hub,
                guardian: infra.guardian,
                pairedVaultFactory: address(vaultFactory),
                platformTreasury: treasury,
                wbnb: infra.wbnb,
                stablecoin: infra.stablecoin,
                flapVaultEx: infra.flapVaultEx,
                xVerifier: infra.xVerifier,
                triggerService: infra.triggerService
            })
        );
        vm.stopBroadcast();

        require(address(launcherFactory) == predictedLauncherFactory, "Factory address prediction mismatch");
        console2.log("ChainId:", block.chainid);
        console2.log("ClaimArenaVaultFactory:", address(vaultFactory));
        console2.log("ClaimArenaLauncherFactory:", address(launcherFactory));
        console2.log("PlatformTreasury:", treasury);
    }
}
