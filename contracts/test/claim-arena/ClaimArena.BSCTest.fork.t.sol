// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Vm} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {ForkBase} from "test/ForkBase.sol";
import {ForkAddresses} from "test/ForkAddresses.sol";
import {ITokenDockRouter} from "src/flap/ILaunchVaultSpec.sol";
import {LaunchVaultAddresses} from "src/flap/LaunchVaultAddresses.sol";
import {ClaimArenaAddresses, IFlapTokenLocker, ITaxTokenDividend} from "src/claim-arena/IClaimArenaInfra.sol";
import {ClaimArenaLauncherFactory} from "src/claim-arena/ClaimArenaLauncherFactory.sol";
import {ClaimArenaLauncher, ClaimArenaConfig} from "src/claim-arena/ClaimArenaLauncher.sol";
import {ClaimArenaVaultFactory} from "src/claim-arena/ClaimArenaVaultFactory.sol";
import {ClaimArenaVault} from "src/claim-arena/ClaimArenaVault.sol";

/// @notice BSC Testnet live-fork test verifying ClaimArenaLauncherFactory + ClaimArenaVaultFactory
///         against the real Portal, TokenDockRouter, TriggerService, FlapVaultEx, XGeneralVerifier,
///         and FlapTokenLocker on Chain 97. Needs `BSC_TESTNET_RPC_URL`; skipped without it.
contract ClaimArenaBSCTestForkTest is ForkBase {
    ClaimArenaVaultFactory internal vaultFactory;
    ClaimArenaLauncherFactory internal launcherFactory;

    function _addrs() internal pure override returns (ForkAddresses.Addrs memory) {
        return ForkAddresses.bscTest();
    }

    function _deployAndOpenPair() internal {
        ClaimArenaAddresses.InfraConfig memory infra = ClaimArenaAddresses.get();
        uint256 nonce = vm.getNonce(address(this));
        address predictedLauncherFactory = vm.computeCreateAddress(address(this), nonce + 1);

        vaultFactory = new ClaimArenaVaultFactory(predictedLauncherFactory);
        launcherFactory = new ClaimArenaLauncherFactory(
            ClaimArenaLauncherFactory.FactoryInit({
                hub: infra.hub,
                guardian: infra.guardian,
                pairedVaultFactory: address(vaultFactory),
                platformTreasury: creator,
                wbnb: infra.wbnb,
                stablecoin: infra.stablecoin,
                flapVaultEx: infra.flapVaultEx,
                xVerifier: infra.xVerifier,
                triggerService: infra.triggerService
            })
        );
        assertEq(address(launcherFactory), predictedLauncherFactory);

        _openLauncherFactory(address(launcherFactory));
        _openVaultFactory(address(vaultFactory));
    }

    function test_bscTestnet_fullPoolLaunchDockTriggerAndLocker() public {
        _deployAndOpenPair();

        ClaimArenaConfig memory cfg = ClaimArenaConfig({
            name: "ClaimArena Fork",
            symbol: "CAFORK",
            meta: "bafkreig4y5nwb4izyilbbmiydumvkld446d4k7j4ohg3x3q2lfel3fo4yq",
            salt: _mineSalt("claim-arena-fork"),
            targetXHandle: "cz_demo",
            targetRaise: 5 ether,
            saleDuration: 1 hours,
            claimDuration: 2 hours,
            vaultFactory: address(vaultFactory),
            taxRateBps: 500
        });

        ClaimArenaLauncher launcher =
            ClaimArenaLauncher(payable(_newLauncher(address(launcherFactory), abi.encode(cfg))));

        assertTrue(launcherFactory.isOurLauncher(address(launcher)));

        // Alice & Bob fund the target -> triggers launchTaxTokenV2() atomically
        vm.prank(alice);
        launcher.contribute{value: 2 ether}();
        vm.prank(bob);
        launcher.contribute{value: 3 ether}();

        assertTrue(launcher.launched(), "Launcher launched");
        address token = launcher.token();
        address vaultAddr = launcher.vault();
        assertTrue(token != address(0) && vaultAddr != address(0), "Token & Vault deployed");

        ClaimArenaVault vault = ClaimArenaVault(payable(vaultAddr));
        assertTrue(vault.triggerScheduled(), "TriggerService scheduled");
        assertTrue(vault.dockDeposited(), "Reserve deposited in Token Dock");
        assertEq(
            ITokenDockRouter(LaunchVaultAddresses.tokenDockRouter()).balanceOf(token, vaultAddr),
            150_000 ether,
            "15% reserve sitting in TokenDock"
        );

        // Alice claims her 35% pro-rata allocation and locks it in real FlapTokenLocker!
        vm.prank(alice);
        launcher.claim();
        uint256 aliceBal = IERC20(token).balanceOf(alice);
        assertEq(aliceBal, 140_000 ether, "Alice got 40% of 350k contributor supply");

        // Verify real FlapTokenLocker accepts our token & its WBNB dividend tracker
        ClaimArenaAddresses.InfraConfig memory infra = ClaimArenaAddresses.get();
        vm.startPrank(alice);
        IERC20(token).approve(infra.tokenLocker, aliceBal);
        uint256 lockId = IFlapTokenLocker(infra.tokenLocker).lock(
            IFlapTokenLocker.LockParams({
                taxToken: token,
                beneficiary: alice,
                amount: aliceBal,
                schedule: IFlapTokenLocker.Schedule({
                    tgeDate: uint64(block.timestamp + 1 days),
                    tgeBps: 10_000,
                    cycle: 0,
                    cycleBps: 0
                })
            })
        );
        vm.stopPrank();
        assertTrue(ITaxTokenDividend(token).dividendContract() != address(0), "Dividend tracker deployed");

        // Trade on Testnet V2 router to generate real tax -> dispatch -> Vault receives BNB
        _generateTaxAndDispatch(token);
        vault.sync();
        assertGt(vault.totalNativeRecognized(), 0, "Vault received real native BNB tax");
    }
}
