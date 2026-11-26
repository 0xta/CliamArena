// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {ClonesUpgradeable} from "@openzeppelin-contracts-upgradeable/proxy/ClonesUpgradeable.sol";
import {IPortal} from "src/flap/IPortal.sol";
import {ClaimArenaAddresses, IFlapTokenLocker} from "src/claim-arena/IClaimArenaInfra.sol";
import {ClaimArenaLauncher, ClaimArenaConfig} from "src/claim-arena/ClaimArenaLauncher.sol";

// Seeds 4 diverse live ClaimArena campaigns on BSC Testnet (Chain 97):
// 1) Bangkok Guild ($BKKG / bnbchain)  - Claim Clock (7d)
// 2) Flap Raiders ($FLPR / flapdotsh)  - Claim Clock (3d) + TokenLocker stake
// 3) Siam Pepe Arena ($SPEPE / cz_binance) - Summoning 75% funded (0.15/0.20 tBNB)
// 4) TukTuk Turbo ($TUK / heyibinance)     - Summoning 20% funded (0.02/0.10 tBNB)
contract SeedExamplesOnTestnet is Script {
    address constant PORTAL = 0x000042108465206185A077Edc3F3fd2b49060000;
    address constant TOKEN_IMPL = 0x7777c57ff7dc441c1715b2e36fa581c48B782222;
    address constant LAUNCHER_FACTORY = 0x4D36b8dE300B51f95fD92f651A75D7bd4c3aa883;
    address constant VAULT_FACTORY = 0x6Cd702De53A68E63f14e083d980CC32A15F82295;
    address constant TOKEN_LOCKER = 0x0000A8B6741441BB4Ba0DFE313a2bc7b2Cf10000;
    string constant DEFAULT_META = "bafkreig4y5nwb4izyilbbmiydumvkld446d4k7j4ohg3x3q2lfel3fo4yq";

    function _mineSalt(string memory tag) internal view returns (bytes32 salt) {
        bytes32 seed = keccak256(abi.encodePacked(tag, block.timestamp));
        for (uint256 i = 0; i < 250_000; ++i) {
            salt = keccak256(abi.encode(seed, i));
            if (uint16(uint160(ClonesUpgradeable.predictDeterministicAddress(TOKEN_IMPL, salt, PORTAL))) == 0x7777) {
                return salt;
            }
        }
        revert("salt not found");
    }

    function _deployArena(
        uint256 saltFee,
        string memory name,
        string memory symbol,
        string memory xHandle,
        uint256 targetRaise,
        uint256 saleDuration,
        uint256 claimDuration,
        uint256 initialContribute,
        bool claimContributorTokens
    ) internal returns (ClaimArenaLauncher launcher) {
        ClaimArenaConfig memory cfg = ClaimArenaConfig({
            name: name,
            symbol: symbol,
            meta: DEFAULT_META,
            salt: _mineSalt(symbol),
            targetXHandle: xHandle,
            targetRaise: targetRaise,
            saleDuration: saleDuration,
            claimDuration: claimDuration,
            vaultFactory: VAULT_FACTORY,
            taxRateBps: 500
        });

        address addr = IPortal(PORTAL).newLauncher{value: saltFee}(LAUNCHER_FACTORY, abi.encode(cfg));
        launcher = ClaimArenaLauncher(payable(addr));

        if (initialContribute > 0) {
            launcher.contribute{value: initialContribute}();
        }
        if (claimContributorTokens && launcher.launched()) {
            launcher.claim();
        }
    }

    function run() external {
        uint256 saltFee = IPortal(PORTAL).SALT_LOCK_FEE();

        vm.startBroadcast();

        // 1. Live Launched Arena (7-day Claim Clock active)
        ClaimArenaLauncher bkkg = _deployArena(
            saltFee, "Bangkok Guild", "BKKG", "bnbchain", 0.05 ether, 1 hours, 7 days, 0.05 ether, true
        );

        // 2. Live Launched Arena (3-day Claim Clock active) + FlapTokenLocker stake
        ClaimArenaLauncher flpr = _deployArena(
            saltFee, "Flap Raiders", "FLPR", "flapdotsh", 0.04 ether, 1 hours, 3 days, 0.04 ether, true
        );
        address flprToken = flpr.token();
        IERC20(flprToken).approve(TOKEN_LOCKER, 100_000 ether);
        IFlapTokenLocker(TOKEN_LOCKER).lock(
            IFlapTokenLocker.LockParams({
                taxToken: flprToken,
                beneficiary: 0x43B7450eAe15DE6FF6319C9c61409eDf96F2a104,
                amount: 100_000 ether,
                schedule: IFlapTokenLocker.Schedule({
                    tgeDate: uint64(block.timestamp + 7 days),
                    tgeBps: 10_000,
                    cycle: 0,
                    cycleBps: 0
                })
            })
        );

        // 3. Open Summoning Arena (75% funded)
        ClaimArenaLauncher spepe = _deployArena(
            saltFee, "Siam Pepe Arena", "SPEPE", "cz_binance", 0.20 ether, 7 days, 7 days, 0.15 ether, false
        );

        // 4. Open Summoning Arena (20% funded)
        ClaimArenaLauncher tuk = _deployArena(
            saltFee, "TukTuk Turbo", "TUK", "heyibinance", 0.10 ether, 7 days, 7 days, 0.02 ether, false
        );

        vm.stopBroadcast();

        console2.log("1 BKKG Launcher:", address(bkkg), "Token:", bkkg.token());
        console2.log("1 BKKG Vault:", bkkg.vault());
        console2.log("2 FLPR Launcher:", address(flpr), "Token:", flprToken);
        console2.log("2 FLPR Vault:", flpr.vault());
        console2.log("3 SPEPE Launcher (Summoning):", address(spepe));
        console2.log("4 TUK Launcher (Summoning):", address(tuk));
    }
}
