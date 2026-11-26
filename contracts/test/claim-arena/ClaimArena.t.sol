// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "@openzeppelin/token/ERC20/ERC20.sol";
import {IPortal, IPortalTypes} from "src/flap/IPortal.sol";
import {LauncherRecord} from "src/flap/ILauncher.sol";
import {Distribution, DistributionTarget} from "src/flap/Distribution.sol";
import {IStrategy} from "src/flap/IStrategy.sol";
import {IDirectLaunchVaultFactory, ITokenDock} from "src/flap/ILaunchVaultSpec.sol";
import {
    IFlapVaultEx,
    IFlapVaultExConsumer,
    XGeneralProof,
    IXGeneralVerifier,
    IFlapTriggerService,
    ITriggerReceiver
} from "src/claim-arena/IClaimArenaInfra.sol";
import {ClaimArenaLauncherFactory} from "src/claim-arena/ClaimArenaLauncherFactory.sol";
import {ClaimArenaLauncher, ClaimArenaConfig} from "src/claim-arena/ClaimArenaLauncher.sol";
import {ClaimArenaVaultFactory} from "src/claim-arena/ClaimArenaVaultFactory.sol";
import {ClaimArenaVault} from "src/claim-arena/ClaimArenaVault.sol";

contract MockERC20 is ERC20 {
    constructor(string memory name_, string memory symbol_) ERC20(name_, symbol_) {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MockWBNB is MockERC20 {
    constructor() MockERC20("Wrapped BNB", "WBNB") {}

    function deposit() external payable {
        _mint(msg.sender, msg.value);
    }

    function withdraw(uint256 wad) external {
        _burn(msg.sender, wad);
        (bool ok,) = msg.sender.call{value: wad}("");
        require(ok, "ETH transfer failed");
    }

    receive() external payable {
        _mint(msg.sender, msg.value);
    }
}

contract MockDividend {
    address public dividendToken;
    uint256 public totalDeposited;

    constructor(address dividendToken_) {
        dividendToken = dividendToken_;
    }

    function deposit(uint256 amount) external returns (bool) {
        ERC20(dividendToken).transferFrom(msg.sender, address(this), amount);
        totalDeposited += amount;
        return true;
    }
}

contract MockTaxToken is ERC20 {
    address public dividendContract;

    constructor(string memory n, string memory s, address div_) ERC20(n, s) {
        dividendContract = div_;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract MockTokenDockRouter is ITokenDock {
    mapping(address token => mapping(address owner => uint256)) public override balanceOf;
    mapping(address token => uint256) public override totalReserved;

    function deposit(address token, uint256 amount) external override {
        ERC20(token).transferFrom(msg.sender, address(this), amount);
        balanceOf[token][msg.sender] += amount;
        totalReserved[token] += amount;
        emit FlapTokenDockDeposited(token, msg.sender, amount);
    }

    function withdraw(address token, uint256 amount, address to) external override {
        balanceOf[token][msg.sender] -= amount;
        totalReserved[token] -= amount;
        ERC20(token).transfer(to, amount);
        emit FlapTokenDockWithdrawn(token, msg.sender, to, amount);
    }

    function isWhitelisted(address, address) external pure override returns (bool) {
        return true;
    }
}

contract MockVaultEx is IFlapVaultEx {
    uint256 public nextId = 1;
    uint256 public constant override maxCallbackGas = 200_000;

    struct Req {
        address consumer;
        address inputToken;
        address outputToken;
        uint256 inputAmount;
    }

    mapping(uint256 => Req) public requests;

    function requestSwap(ExactInputParams calldata params) external payable override returns (uint256 requestId) {
        ERC20(params.inputToken).transferFrom(msg.sender, address(this), params.inputAmount);
        requestId = nextId++;
        requests[requestId] = Req(msg.sender, params.inputToken, params.outputToken, params.inputAmount);
    }

    function fulfillMock(uint256 requestId, uint256 outputAmount) external {
        Req memory r = requests[requestId];
        MockERC20(r.outputToken).mint(r.consumer, outputAmount);
        IFlapVaultExConsumer(r.consumer).onFlapVaultExSettled{gas: maxCallbackGas}(
            requestId, 2, r.outputToken, outputAmount
        );
    }

    function refundMock(uint256 requestId, uint256 refundAmount) external {
        Req memory r = requests[requestId];
        ERC20(r.inputToken).transfer(r.consumer, refundAmount);
        IFlapVaultExConsumer(r.consumer).onFlapVaultExSettled{gas: maxCallbackGas}(
            requestId, 3, r.inputToken, refundAmount
        );
    }
}

contract MockXGeneralVerifier is IXGeneralVerifier {
    address public override oracleKey = address(0xBEEF);
    bool public shouldPass = true;

    function setShouldPass(bool v) external {
        shouldPass = v;
    }

    function verify(XGeneralProof calldata proof, bytes calldata) external view override returns (bool) {
        if (!shouldPass) return false;
        bytes memory b = bytes(proof.xHandle);
        for (uint256 i; i < b.length; ++i) {
            if (b[i] >= 0x41 && b[i] <= 0x5A) return false;
        }
        return b.length > 0;
    }
}

contract MockTriggerService is IFlapTriggerService {
    uint256 public constant override getFee = 0.0002 ether;
    uint256 public constant override getMaxCallbackGas = 2_000_000;
    uint256 public nextId = 1;

    struct Trig {
        address requester;
        uint64 executeAfter;
        bool done;
    }

    mapping(uint256 => Trig) public triggers;

    function requestTrigger(uint64 executeAfter) external payable override returns (uint256 requestId) {
        require(msg.value >= getFee, "InsufficientGasFee");
        requestId = nextId++;
        triggers[requestId] = Trig(msg.sender, executeAfter, false);
    }

    function executeTrigger(uint256 requestId) external {
        Trig storage t = triggers[requestId];
        require(!t.done, "AlreadyDone");
        require(block.timestamp >= t.executeAfter, "TooEarly");
        t.done = true;
        ITriggerReceiver(t.requester).trigger{gas: getMaxCallbackGas}(requestId);
    }
}

contract MockPortal {
    uint256 public constant SALT_LOCK_FEE = 0.001 ether;
    address public immutable wbnb;
    mapping(bytes32 => address) public saltLocker;
    mapping(address => LauncherRecord) public launchers;
    mapping(address => address) public tokenVault;
    mapping(address => address) public tokenVaultFactory;
    mapping(address => bool) public launchedOnce;

    address public lastPool;
    uint256 public lastPoolQuote;

    constructor(address wbnb_) {
        wbnb = wbnb_;
    }

    function lockSalt(bytes32 salt, uint8) external payable {
        require(msg.value == SALT_LOCK_FEE, "bad salt fee");
        require(saltLocker[salt] == address(0), "already locked");
        saltLocker[salt] = msg.sender;
    }

    function newLauncher(address launcherFactory, bytes calldata data) external payable returns (address launcher) {
        launcher = ClaimArenaLauncherFactory(launcherFactory).newLauncher{value: msg.value}(msg.sender, data);
        launchers[launcher] = LauncherRecord({launcherFactory: launcherFactory});
    }

    function getLauncher(address launcher) external view returns (LauncherRecord memory) {
        return launchers[launcher];
    }

    function getLaunchVault(address token) external view returns (address vault, address vaultFactory) {
        return (tokenVault[token], tokenVaultFactory[token]);
    }

    function launchTaxTokenV2(
        IPortalTypes.CreateTaxTokenParams calldata p,
        Distribution calldata distribution,
        IPortalTypes.CreatorBuyParams calldata
    ) external payable returns (address token, address pool) {
        require(saltLocker[p.salt] == msg.sender, "FlapSaltLockedByAnotherUser");
        require(!launchedOnce[msg.sender], "LauncherAlreadyLaunched");
        require(msg.value == p.poolQuote + p.creatorBuyQuote, "bad value");
        launchedOnce[msg.sender] = true;

        MockDividend div = new MockDividend(wbnb);
        MockTaxToken tok = new MockTaxToken(p.name, p.symbol, address(div));
        token = address(tok);
        pool = address(uint160(uint256(keccak256(abi.encodePacked(token, block.timestamp)))));
        lastPool = pool;
        lastPoolQuote = p.poolQuote;

        // Deploy Vault from VAULT fee slot
        for (uint256 i; i < p.feeConfigs.length; ++i) {
            if (p.feeConfigs[i].feeType == IPortalTypes.FeeSlotType.VAULT) {
                IPortalTypes.FeeConfigVault memory vc =
                    abi.decode(p.feeConfigs[i].configData, (IPortalTypes.FeeConfigVault));
                address vault = IDirectLaunchVaultFactory(vc.vaultFactory).newVault(
                    token, msg.sender, uint8(IPortalTypes.LaunchKind.DIRECT_V2_POOL_TAX), abi.encode(p, distribution)
                );
                tokenVault[token] = vault;
                tokenVaultFactory[token] = vc.vaultFactory;
            }
        }

        // Mint supply: poolToken -> pool, remainder -> strategy
        tok.mint(pool, p.poolToken);
        if (distribution.amount > 0) {
            tok.mint(address(this), distribution.amount);
            tok.approve(distribution.strategy, distribution.amount);
            IStrategy(distribution.strategy).initializeDistribution(
                token, distribution.amount, distribution.configData, p.salt
            );
            require(tok.allowance(address(this), distribution.strategy) == 0, "AllowanceNotFullyConsumed");
        }
    }
}

/// @dev Test harnesses overriding LaunchVaultAddresses chain-resolved addresses for local unit tests.
contract TestClaimArenaVaultFactory is ClaimArenaVaultFactory {
    address internal immutable _hub;
    address internal immutable _guardian;
    address internal immutable _dockRouter;

    constructor(address launcherFactory_, address hub_, address guardian_, address dockRouter_)
        ClaimArenaVaultFactory(launcherFactory_)
    {
        _hub = hub_;
        _guardian = guardian_;
        _dockRouter = dockRouter_;
        // Replace beacon implementation with TestClaimArenaVault using our mock dockRouter
    }

    function _getHub() internal view override returns (address) {
        return _hub;
    }

    function _getGuardian() internal view override returns (address) {
        return _guardian;
    }
}

contract TestClaimArenaVault is ClaimArenaVault {
    address internal immutable _hub;
    address internal immutable _guardian;
    address internal immutable _dockRouter;

    constructor(address hub_, address guardian_, address dockRouter_) {
        _hub = hub_;
        _guardian = guardian_;
        _dockRouter = dockRouter_;
    }

    function _getHub() internal view override returns (address) {
        return _hub;
    }

    function _getGuardian() internal view override returns (address) {
        return _guardian;
    }

    function _getTokenDockRouter() internal view override returns (address) {
        return _dockRouter;
    }
}

contract ClaimArenaTest is Test {
    MockWBNB internal wbnb;
    MockERC20 internal stable;
    MockTokenDockRouter internal dockRouter;
    MockVaultEx internal vaultEx;
    MockXGeneralVerifier internal xVerifier;
    MockTriggerService internal triggerSvc;
    MockPortal internal portal;

    ClaimArenaLauncherFactory internal launcherFactory;
    TestClaimArenaVaultFactory internal vaultFactory;

    address internal guardian = address(0x9999);
    address internal treasury = address(0x8888);
    address internal creator = address(0x1111);
    address internal alice = address(0x2222);
    address internal bob = address(0x3333);
    address internal targetCreatorWallet = address(0x4444);
    address internal shiller1 = address(0x5555);
    address internal shiller2 = address(0x6666);

    function setUp() public {
        wbnb = new MockWBNB();
        stable = new MockERC20("Test USD", "tUSDT");
        dockRouter = new MockTokenDockRouter();
        vaultEx = new MockVaultEx();
        xVerifier = new MockXGeneralVerifier();
        triggerSvc = new MockTriggerService();
        portal = new MockPortal(address(wbnb));

        uint256 nonce = vm.getNonce(address(this));
        address predictedLauncherFactory = vm.computeCreateAddress(address(this), nonce + 1);

        vaultFactory = new TestClaimArenaVaultFactory(
            predictedLauncherFactory, address(portal), guardian, address(dockRouter)
        );
        launcherFactory = new ClaimArenaLauncherFactory(
            ClaimArenaLauncherFactory.FactoryInit({
                hub: address(portal),
                guardian: guardian,
                pairedVaultFactory: address(vaultFactory),
                platformTreasury: treasury,
                wbnb: address(wbnb),
                stablecoin: address(stable),
                flapVaultEx: address(vaultEx),
                xVerifier: address(xVerifier),
                triggerService: address(triggerSvc)
            })
        );
        assertEq(address(launcherFactory), predictedLauncherFactory);

        // Upgrade beacon to TestClaimArenaVault wired to mock hub/guardian/dockRouter
        TestClaimArenaVault vaultImpl = new TestClaimArenaVault(address(portal), guardian, address(dockRouter));
        vm.prank(guardian);
        vaultFactory.upgradeVaultImplementation(address(vaultImpl));

        vm.deal(creator, 20 ether);
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
    }

    function _defaultConfig(bytes32 salt, string memory handle, uint256 target)
        internal
        view
        returns (ClaimArenaConfig memory c)
    {
        c = ClaimArenaConfig({
            name: "ClaimCZ",
            symbol: "CAZ",
            meta: "ipfs://meta",
            salt: salt,
            targetXHandle: handle,
            targetRaise: target,
            saleDuration: 1 hours,
            claimDuration: 120,
            vaultFactory: address(vaultFactory),
            taxRateBps: 500
        });
    }

    function _createLauncher(bytes32 salt, string memory handle, uint256 target) internal returns (ClaimArenaLauncher) {
        vm.prank(creator);
        address addr = portal.newLauncher{value: portal.SALT_LOCK_FEE()}(
            address(launcherFactory), abi.encode(_defaultConfig(salt, handle, target))
        );
        return ClaimArenaLauncher(payable(addr));
    }

    function test_factory_specAndAccessControl() public {
        assertEq(launcherFactory.factorySpecVersion(), "lf-v1");
        assertEq(vaultFactory.factorySpecVersion(), "pl-v1");
        assertTrue(vaultFactory.isQuoteTokenSupported(address(0)));
        assertFalse(vaultFactory.isQuoteTokenSupported(address(stable)));

        // Non-hub cannot call newLauncher or newVault
        vm.expectRevert();
        launcherFactory.newLauncher(creator, "");
        vm.expectRevert();
        vaultFactory.newVault(address(1), creator, 0, "");

        // Uppercase X handle rejected
        uint256 saltFee = portal.SALT_LOCK_FEE();
        bytes memory badCfg = abi.encode(_defaultConfig(bytes32(uint256(1)), "CZ_Binance", 0.5 ether));
        vm.prank(creator);
        vm.expectRevert(ClaimArenaLauncherFactory.InvalidXHandle.selector);
        portal.newLauncher{value: saltFee}(address(launcherFactory), badCfg);

        // Non-guardian cannot update config
        vm.prank(alice);
        vm.expectRevert();
        launcherFactory.setPlatformConfig(alice, 200, 1000, 0.005 ether, 10 ether);

        // Guardian can update config
        vm.prank(guardian);
        launcherFactory.setPlatformConfig(treasury, 150, 1000, 0.01 ether, 15 ether);
        assertEq(launcherFactory.launchFeeBps(), 150);
    }

    function test_launcher_contributeRefundAndGuards() public {
        ClaimArenaLauncher l = _createLauncher(bytes32(uint256(2)), "cz_demo", 1 ether);

        vm.prank(alice);
        l.contribute{value: 0.4 ether}();
        assertEq(l.raised(), 0.4 ether);
        assertEq(l.contributorsCount(), 1);

        // Refund blocked before deadline
        vm.prank(alice);
        vm.expectRevert(ClaimArenaLauncher.RefundUnavailable.selector);
        l.refund();

        // Warp past saleDeadline -> refund returns 100%
        vm.warp(block.timestamp + 1 hours + 1);
        uint256 beforeBal = alice.balance;
        vm.prank(alice);
        l.refund();
        assertEq(alice.balance - beforeBal, 0.4 ether);
        assertEq(l.raised(), 0);
    }

    function test_launcher_atomicLaunchFeeDockAndClaim() public {
        ClaimArenaLauncher l = _createLauncher(bytes32(uint256(3)), "cz_demo", 1 ether);
        uint256 treasuryBefore = treasury.balance;

        vm.prank(alice);
        l.contribute{value: 0.4 ether}();
        vm.prank(bob);
        l.contribute{value: 0.6 ether}();

        assertTrue(l.launched());
        assertEq(portal.lastPoolQuote(), 0.98 ether); // 98% into DEX pool
        // 2% of 1 ether = 0.02 ether, minus 0.0002 ether TriggerService fee = 0.0198 ether
        assertEq(treasury.balance - treasuryBefore, 0.0198 ether);

        ClaimArenaVault v = ClaimArenaVault(payable(l.vault()));
        assertTrue(v.dockDeposited());
        assertTrue(v.triggerScheduled());
        assertEq(dockRouter.balanceOf(l.token(), address(v)), 150_000 ether);

        // Contributors claim pro rata from 350,000 ether
        vm.prank(alice);
        l.claim();
        vm.prank(bob);
        l.claim();
        assertEq(MockTaxToken(l.token()).balanceOf(alice), 140_000 ether);
        assertEq(MockTaxToken(l.token()).balanceOf(bob), 210_000 ether);
    }

    function testFuzz_launchFeeAndAllocationMath(uint96 rawTarget) public {
        uint256 target = bound(uint256(rawTarget), 0.02 ether, 50 ether);
        ClaimArenaLauncher l = _createLauncher(bytes32(target), "fuzz_handle", target);

        uint256 treasuryBefore = treasury.balance;
        uint256 part1 = target / 3;
        uint256 part2 = target - part1;

        vm.prank(alice);
        l.contribute{value: part1}();
        vm.prank(bob);
        l.contribute{value: part2}();

        assertTrue(l.launched());
        uint256 fee = (target * 200) / 10_000;
        assertEq(portal.lastPoolQuote(), target - fee);
        assertEq(treasury.balance - treasuryBefore, fee - triggerSvc.getFee());
        assertEq(address(l).balance, 0);
    }

    function test_vault_balanceDeltaAndVaultExSplit() public {
        ClaimArenaLauncher l = _createLauncher(bytes32(uint256(4)), "cz_demo", 1 ether);
        vm.prank(alice);
        l.contribute{value: 1 ether}();
        ClaimArenaVault v = ClaimArenaVault(payable(l.vault()));

        // Simulate native tax arriving at Vault
        (bool ok,) = address(v).call{value: 0.2 ether}("");
        assertTrue(ok);
        assertEq(v.totalNativeRecognized(), 0.2 ether);

        uint256 reqId = v.convertTaxToStable();
        // Non-VaultEX callback must revert
        vm.prank(alice);
        vm.expectRevert(ClaimArenaVault.NotFlapVaultEx.selector);
        v.onFlapVaultExSettled(reqId, 2, address(stable), 100 ether);

        // VaultEX settles 100 tUSDT -> 65 creator, 25 shill, 10 platform
        vaultEx.fulfillMock(reqId, 100 ether);
        assertEq(v.creatorEscrowUsd(), 65 ether);
        assertEq(v.shillPoolUsd(), 25 ether);
        assertEq(v.platformTotalUsd(), 10 ether);
        assertEq(stable.balanceOf(treasury), 10 ether);

        // Test REFUNDED path unwraps WBNB back into native balance cleanly
        (bool ok2,) = address(v).call{value: 0.1 ether}("");
        assertTrue(ok2);
        uint256 reqId2 = v.convertTaxToStable();
        vaultEx.refundMock(reqId2, 0.0995 ether);
        assertEq(address(v).balance, 0.0995 ether);
    }

    function test_vault_creatorClaimViaXVerifier() public {
        ClaimArenaLauncher l = _createLauncher(bytes32(uint256(5)), "cz_demo", 1 ether);
        vm.prank(alice);
        l.contribute{value: 1 ether}();
        ClaimArenaVault v = ClaimArenaVault(payable(l.vault()));

        (bool ok,) = address(v).call{value: 0.2 ether}("");
        assertTrue(ok);
        uint256 reqId = v.convertTaxToStable();
        vaultEx.fulfillMock(reqId, 100 ether);

        string memory expectedSub = v.expectedCreatorSubstring(targetCreatorWallet);

        // Wrong handle reverts
        vm.prank(targetCreatorWallet);
        vm.expectRevert(ClaimArenaVault.WrongXHandle.selector);
        v.claimAsCreator(XGeneralProof(1001, "other_user", 77, expectedSub), "");

        // Wrong substring (e.g. front-runner trying to steal tweet) reverts
        vm.prank(alice);
        vm.expectRevert(ClaimArenaVault.WrongSubstring.selector);
        v.claimAsCreator(XGeneralProof(1001, "cz_demo", 77, expectedSub), "");

        // Valid creator claim succeeds
        vm.prank(targetCreatorWallet);
        v.claimAsCreator(XGeneralProof(1001, "cz_demo", 77, expectedSub), hex"1234");
        assertEq(uint8(v.vaultStatus()), uint8(ClaimArenaVault.VaultStatus.CLAIMED_BY_CREATOR));
        assertEq(stable.balanceOf(targetCreatorWallet), 65 ether);
        assertEq(MockTaxToken(l.token()).balanceOf(targetCreatorWallet), 150_000 ether);
        assertEq(dockRouter.balanceOf(l.token(), address(v)), 0);

        // Replay reverts
        vm.prank(targetCreatorWallet);
        vm.expectRevert(ClaimArenaVault.InvalidState.selector);
        v.claimAsCreator(XGeneralProof(1002, "cz_demo", 77, expectedSub), hex"1234");
    }

    function test_vault_shillBountyArena() public {
        ClaimArenaLauncher l = _createLauncher(bytes32(uint256(6)), "cz_demo", 1 ether);
        vm.prank(alice);
        l.contribute{value: 1 ether}();
        ClaimArenaVault v = ClaimArenaVault(payable(l.vault()));

        (bool ok,) = address(v).call{value: 0.2 ether}("");
        assertTrue(ok);
        uint256 reqId = v.convertTaxToStable();
        vaultEx.fulfillMock(reqId, 100 ether); // shillPool = 25 tUSDT, reward = 10 tUSDT

        string memory sub1 = v.expectedShillSubstring(shiller1);
        vm.prank(shiller1);
        v.claimShillBounty(XGeneralProof(2001, "shiller_one", 501, sub1), "");
        assertEq(stable.balanceOf(shiller1), 10 ether);
        assertEq(v.shillPoolUsd(), 15 ether);

        // Same X user cannot claim again with another wallet
        string memory sub2 = v.expectedShillSubstring(shiller2);
        vm.prank(shiller2);
        vm.expectRevert(ClaimArenaVault.ShillAlreadyClaimed.selector);
        v.claimShillBounty(XGeneralProof(2002, "shiller_one", 501, sub2), "");

        // Second user gets 10, leaving 5
        vm.prank(shiller2);
        v.claimShillBounty(XGeneralProof(2003, "shiller_two", 502, sub2), "");
        assertEq(stable.balanceOf(shiller2), 10 ether);
        assertEq(v.shillPoolUsd(), 5 ether);
        assertEq(v.shillRecordsCount(), 2);
    }

    function test_vault_triggerExpiryAndLootDividends() public {
        ClaimArenaLauncher l = _createLauncher(bytes32(uint256(7)), "cz_demo", 1 ether);
        vm.prank(alice);
        l.contribute{value: 1 ether}();
        ClaimArenaVault v = ClaimArenaVault(payable(l.vault()));

        (bool ok,) = address(v).call{value: 0.2 ether}("");
        assertTrue(ok);
        uint256 reqId = v.convertTaxToStable();
        vaultEx.fulfillMock(reqId, 100 ether); // 65 tUSDT creator escrow

        // Trigger before deadline reverts
        uint256 trigId = v.expiryTriggerRequestId();
        vm.expectRevert();
        triggerSvc.executeTrigger(trigId);

        // Non-triggerService caller reverts
        vm.prank(alice);
        vm.expectRevert(ClaimArenaVault.NotTriggerService.selector);
        v.trigger(trigId);

        // Warp past claimDuration (120s) -> TriggerService fires
        vm.warp(block.timestamp + 121);
        triggerSvc.executeTrigger(trigId);
        assertEq(uint8(v.vaultStatus()), uint8(ClaimArenaVault.VaultStatus.LOOTED_BY_COMMUNITY));
        assertEq(v.creatorEscrowUsd(), 0);
        assertEq(v.lootPendingStableUsd(), 65 ether);

        // Late creator claim reverts
        string memory creatorSub = v.expectedCreatorSubstring(targetCreatorWallet);
        vm.prank(targetCreatorWallet);
        vm.expectRevert(ClaimArenaVault.InvalidState.selector);
        v.claimAsCreator(XGeneralProof(9999, "cz_demo", 77, creatorSub), "");

        // Convert looted stablecoin -> WBNB via VaultEX -> flush into IDividend for FlapTokenLocker!
        uint256 lootReqId = v.convertLootToWbnb();
        vaultEx.fulfillMock(lootReqId, 0.13 ether);
        assertEq(v.lootWbnbReady(), 0.13 ether);

        v.flushLootDividends();
        assertEq(v.totalLootDividendsFlushed(), 0.13 ether);
        MockDividend div = MockDividend(MockTaxToken(l.token()).dividendContract());
        assertEq(div.totalDeposited(), 0.13 ether);
    }

    function test_factory_relayCreatorAndShillClaims() public {
        ClaimArenaLauncher l = _createLauncher(bytes32(uint256(8)), "cz_demo", 1 ether);
        vm.prank(alice);
        l.contribute{value: 1 ether}();
        ClaimArenaVault v = ClaimArenaVault(payable(l.vault()));

        (bool ok,) = address(v).call{value: 0.2 ether}("");
        assertTrue(ok);
        uint256 reqId = v.convertTaxToStable();
        vaultEx.fulfillMock(reqId, 100 ether);

        // Relay Shill Claim via fixed LauncherFactory root
        string memory shillSub = v.expectedShillSubstring(shiller1);
        vm.prank(shiller1);
        launcherFactory.relayShillClaim(
            address(l), shiller1, XGeneralProof(3001, "shiller_one", 701, shillSub), ""
        );
        assertEq(stable.balanceOf(shiller1), 10 ether);

        // Relay Creator Claim via fixed LauncherFactory root
        string memory creatorSub = v.expectedCreatorSubstring(targetCreatorWallet);
        vm.prank(alice); // even a relayer/different msg.sender works if recipient matches verified tweet!
        launcherFactory.relayCreatorClaim(
            address(l), targetCreatorWallet, XGeneralProof(3002, "cz_demo", 77, creatorSub), ""
        );
        assertEq(stable.balanceOf(targetCreatorWallet), 65 ether);
        assertEq(MockTaxToken(l.token()).balanceOf(targetCreatorWallet), 150_000 ether);
    }
}
