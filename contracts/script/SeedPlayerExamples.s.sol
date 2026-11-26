// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {IERC20} from "@openzeppelin/token/ERC20/IERC20.sol";
import {ClonesUpgradeable} from "@openzeppelin-contracts-upgradeable/proxy/ClonesUpgradeable.sol";
import {IPortal} from "src/flap/IPortal.sol";
import {IFlapTokenLocker} from "src/claim-arena/IClaimArenaInfra.sol";
import {ClaimArenaLauncher, ClaimArenaConfig} from "src/claim-arena/ClaimArenaLauncher.sol";

// Uses wallet1..wallet5 to simulate multi-player launches on BSC Testnet (Chain 97):
// 1) BNB Dojo ($DOJO / bnbchaindao)  - Claim Clock (5d), funded by wallet1 + wallet2 + wallet3
// 2) PadThai AI ($THAI / flap_bkk)   - Summoning 70% (0.07/0.10 tBNB), funded by wallet4 + wallet5
contract SeedPlayerExamples is Script {
    address constant PORTAL = 0x000042108465206185A077Edc3F3fd2b49060000;
    address constant TOKEN_IMPL = 0x7777c57ff7dc441c1715b2e36fa581c48B782222;
    address constant LAUNCHER_FACTORY = 0x4D36b8dE300B51f95fD92f651A75D7bd4c3aa883;
    address constant VAULT_FACTORY = 0x6Cd702De53A68E63f14e083d980CC32A15F82295;
    address constant TOKEN_LOCKER = 0x0000A8B6741441BB4Ba0DFE313a2bc7b2Cf10000;
    string constant DEFAULT_META = "bafkreig4y5nwb4izyilbbmiydumvkld446d4k7j4ohg3x3q2lfel3fo4yq";

    function _mineSalt(string memory tag) internal view returns (bytes32 salt) {
        bytes32 seed = keccak256(abi.encodePacked(tag, block.timestamp));
        for (uint256 i = 0; i < 1_000_000; ++i) {
            salt = keccak256(abi.encode(seed, i));
            if (uint16(uint160(ClonesUpgradeable.predictDeterministicAddress(TOKEN_IMPL, salt, PORTAL))) == 0x7777) {
                return salt;
            }
        }
        revert("salt not found");
    }

    function run() external {
        uint256 pk1 = vm.envUint("WALLET1_PRIVATE_KEY");
        uint256 pk2 = vm.envUint("WALLET2_PRIVATE_KEY");
        uint256 pk3 = vm.envUint("WALLET3_PRIVATE_KEY");
        uint256 pk4 = vm.envUint("WALLET4_PRIVATE_KEY");
        uint256 pk5 = vm.envUint("WALLET5_PRIVATE_KEY");

        uint256 saltFee = IPortal(PORTAL).SALT_LOCK_FEE();

        // ─── Example 1: BNB Dojo ($DOJO) — Multi-player Launch (wallet1 + wallet2 + wallet3) ───
        bytes32 dojoSalt = _mineSalt("DOJO");
        ClaimArenaConfig memory dojoCfg = ClaimArenaConfig({
            name: "BNB Dojo",
            symbol: "DOJO",
            meta: DEFAULT_META,
            salt: dojoSalt,
            targetXHandle: "bnbchaindao",
            targetRaise: 0.06 ether,
            saleDuration: 1 hours,
            claimDuration: 5 days,
            vaultFactory: VAULT_FACTORY,
            taxRateBps: 500
        });

        vm.startBroadcast(pk1);
        ClaimArenaLauncher dojo =
            ClaimArenaLauncher(payable(IPortal(PORTAL).newLauncher{value: saltFee}(LAUNCHER_FACTORY, abi.encode(dojoCfg))));
        dojo.contribute{value: 0.02 ether}();
        vm.stopBroadcast();

        vm.startBroadcast(pk2);
        dojo.contribute{value: 0.025 ether}();
        vm.stopBroadcast();

        vm.startBroadcast(pk3);
        dojo.contribute{value: 0.015 ether}(); // reaches 0.06 tBNB -> atomic launch!
        dojo.claim();
        vm.stopBroadcast();

        vm.startBroadcast(pk1);
        dojo.claim();
        vm.stopBroadcast();

        vm.startBroadcast(pk2);
        dojo.claim();
        address dojoToken = dojo.token();
        IERC20(dojoToken).approve(TOKEN_LOCKER, 30_000 ether);
        IFlapTokenLocker(TOKEN_LOCKER).lock(
            IFlapTokenLocker.LockParams({
                taxToken: dojoToken,
                beneficiary: vm.addr(pk2),
                amount: 30_000 ether,
                schedule: IFlapTokenLocker.Schedule({
                    tgeDate: uint64(block.timestamp + 5 days),
                    tgeBps: 10_000,
                    cycle: 0,
                    cycleBps: 0
                })
            })
        );
        vm.stopBroadcast();

        // ─── Example 2: PadThai AI ($THAI) — Multi-player Summoning (wallet4 + wallet5) ───
        bytes32 thaiSalt = _mineSalt("THAI");
        ClaimArenaConfig memory thaiCfg = ClaimArenaConfig({
            name: "PadThai AI",
            symbol: "THAI",
            meta: DEFAULT_META,
            salt: thaiSalt,
            targetXHandle: "flap_bkk",
            targetRaise: 0.10 ether,
            saleDuration: 7 days,
            claimDuration: 7 days,
            vaultFactory: VAULT_FACTORY,
            taxRateBps: 500
        });

        vm.startBroadcast(pk4);
        ClaimArenaLauncher thai =
            ClaimArenaLauncher(payable(IPortal(PORTAL).newLauncher{value: saltFee}(LAUNCHER_FACTORY, abi.encode(thaiCfg))));
        thai.contribute{value: 0.04 ether}();
        vm.stopBroadcast();

        vm.startBroadcast(pk5);
        thai.contribute{value: 0.03 ether}();
        vm.stopBroadcast();

        console2.log("DOJO Launcher:", address(dojo), "Token:", dojoToken);
        console2.log("DOJO Vault:", dojo.vault(), "Summoners:", dojo.contributorsCount());
        console2.log("THAI Launcher:", address(thai), "Summoners:", thai.contributorsCount());
    }
}
