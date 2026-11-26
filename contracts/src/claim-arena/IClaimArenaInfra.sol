// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title ClaimArenaAddresses
/// @notice Verified FLAP infrastructure and token addresses for BNB Chain (56) and BSC Testnet (97).
library ClaimArenaAddresses {
    error UnsupportedInfraChain(uint256 chainId);

    struct InfraConfig {
        address hub;
        address guardian;
        address wbnb;
        address stablecoin;
        address flapVaultEx;
        address xVerifier;
        address triggerService;
        address tokenLocker;
        address tokenRegistry;
    }

    function get() internal view returns (InfraConfig memory cfg) {
        uint256 id = block.chainid;
        if (id == 97) {
            cfg.hub = 0x000042108465206185A077Edc3F3fd2b49060000;
            cfg.guardian = 0x00004d58290854c5E9880F4b5B1993c6Ad8b0000;
            cfg.wbnb = 0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd;
            cfg.stablecoin = 0x190C989D5665a0e404B444b53CAE9AbCfb600157;
            cfg.flapVaultEx = 0xa35AE5b62bA52d91F4952EbD3eC015B87BceEF00;
            cfg.xVerifier = 0x236C4AF8e0674fB22a139DDE4C2A518CBA819932;
            cfg.triggerService = 0x560E9830926C9e0EB98a59c6b9902383Fc0D9Eb2;
            cfg.tokenLocker = 0x0000A8B6741441BB4Ba0DFE313a2bc7b2Cf10000;
            cfg.tokenRegistry = 0x0000e9f9F5e469f0EEC27F192B4DdDE04D4c0000;
            return cfg;
        }
        if (id == 56) {
            cfg.hub = 0x000042108465206185A077Edc3F3fd2b49060000;
            cfg.guardian = 0x9e27098dcD8844bcc6287a557E0b4D09C86B8a4b;
            cfg.wbnb = 0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c;
            cfg.stablecoin = 0x55d398326f99059fF775485246999027B3197955; // BSC-USD (USDT)
            cfg.flapVaultEx = 0x000048Df69f3d2af22Df6DC2d3B01FB592b90000;
            cfg.xVerifier = 0xcA8DBE6CAC4BFDc41226b0BaF2359fd99989b3E4;
            cfg.triggerService = 0xcf4EE25035CF883895110f367F5BA8172416a7F9;
            cfg.tokenLocker = 0x0000A8B6741441BB4Ba0DFE313a2bc7b2Cf10000;
            cfg.tokenRegistry = 0x0000e9f9F5e469f0EEC27F192B4DdDE04D4c0000;
            return cfg;
        }
        revert UnsupportedInfraChain(id);
    }
}

interface IWETH9 {
    function deposit() external payable;
    function withdraw(uint256 wad) external;
    function balanceOf(address account) external view returns (uint256);
    function approve(address guy, uint256 wad) external returns (bool);
}

interface IFlapVaultEx {
    struct ExactInputParams {
        address inputToken;
        address outputToken;
        uint256 inputAmount;
    }

    function requestSwap(ExactInputParams calldata params) external payable returns (uint256 requestId);
    function maxCallbackGas() external view returns (uint256);
}

interface IFlapVaultExConsumer {
    function onFlapVaultExSettled(uint256 requestId, uint8 status, address token, uint256 amount) external;
}

struct XGeneralProof {
    uint128 tweetId;
    string xHandle;
    uint128 xId;
    string substring;
}

interface IXGeneralVerifier {
    function verify(XGeneralProof calldata proof, bytes calldata signature) external view returns (bool);
    function oracleKey() external view returns (address);
}

interface IFlapTriggerService {
    function requestTrigger(uint64 executeAfter) external payable returns (uint256 requestId);
    function getFee() external view returns (uint256 gasFee);
    function getMaxCallbackGas() external view returns (uint256 maxGas);
}

interface ITriggerReceiver {
    function trigger(uint256 requestId) external;
}

interface ITaxTokenDividend {
    function dividendContract() external view returns (address);
}

interface IFlapTokenLocker {
    struct Schedule {
        uint64 tgeDate;
        uint16 tgeBps;
        uint64 cycle;
        uint16 cycleBps;
    }

    struct LockParams {
        address taxToken;
        address beneficiary;
        uint256 amount;
        Schedule schedule;
    }

    function lock(LockParams calldata params) external payable returns (uint256 lockId);
    function collect(uint256 lockId) external returns (uint256, uint256);
    function pendingDividend(uint256 lockId) external view returns (uint256);
}
