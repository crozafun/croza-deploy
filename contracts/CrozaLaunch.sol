// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// Croza launchpad for X Layer (196) — Pons-style economics, no hook.
/// Base pool fee (Uniswap v4) is exactly 1%: creator 0.7%, Croza 0.3%.
/// Creator may add an additional tax (0-10%) on top; 100% of that addition
/// goes to creator. No additional tax: trader pays 1% all-in.
/// Example +2% additional tax: trader pays 3%, creator 2.7%, Croza 0.3%.

interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IPermit2 {
    function approve(address token, address spender, uint160 amount, uint48 expiration) external;
}

struct PoolKey {
    address currency0; // native OKB = address(0)
    address currency1; // launched token
    uint24 fee; // pips: 10000 = 1%
    int24 tickSpacing;
    address hooks;
}

interface IPoolManager {
    function initialize(PoolKey memory key, uint160 sqrtPriceX96) external returns (int24 tick);
}

interface IPositionManager {
    function modifyLiquidities(bytes calldata unlockData, uint256 deadline) external payable;
    function nextTokenId() external view returns (uint256);
}

contract CrozaToken {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(string memory name_, string memory symbol_, uint256 supply, address holder) {
        name = name_;
        symbol = symbol_;
        totalSupply = supply;
        balanceOf[holder] = supply;
        emit Transfer(address(0), holder, supply);
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _move(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "allowance");
            allowance[from][msg.sender] = allowed - amount;
        }
        _move(from, to, amount);
        return true;
    }

    function _move(address from, address to, uint256 amount) internal {
        require(to != address(0), "zero to");
        require(balanceOf[from] >= amount, "balance");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}

/// Holds LP position NFTs forever. No withdraw/transfer function exists.
/// Anyone may call collect(); fees are split to creator + Croza automatically.
contract CrozaLocker {
    IPositionManager public immutable positionManager;
    address public immutable crozaFeeWallet;
    address public factory;

    struct LaunchInfo {
        address token;
        address creator; // fee recipient
        uint16 additionalTaxBps;
        bool registered;
    }

    mapping(uint256 => LaunchInfo) public launches; // tokenId => info
    event Registered(uint256 indexed tokenId, address indexed token, address creator, uint16 additionalTaxBps);
    event Collected(uint256 indexed tokenId, uint256 okbFees, uint256 tokenFees, uint256 creatorOkb, uint256 crozaOkb);

    constructor(address positionManager_, address crozaFeeWallet_) {
        positionManager = IPositionManager(positionManager_);
        crozaFeeWallet = crozaFeeWallet_;
    }

    function setFactory(address factory_) external {
        require(factory == address(0), "factory set");
        factory = factory_;
    }

    function register(uint256 tokenId, address token, address creator, uint16 additionalTaxBps) external {
        require(msg.sender == factory, "only factory");
        require(!launches[tokenId].registered, "registered");
        launches[tokenId] = LaunchInfo(token, creator, additionalTaxBps, true);
        emit Registered(tokenId, token, creator, additionalTaxBps);
    }

    /// Split of total pool fee. Base 100bps is creator 70bps + Croza 30bps;
    /// additionalTaxBps is added on top and goes 100% to creator.
    function creatorShareBps(uint16 additionalTaxBps) public pure returns (uint256) {
        return ((70 + uint256(additionalTaxBps)) * 10_000) / (100 + uint256(additionalTaxBps));
    }

    function collect(uint256 tokenId) external {
        LaunchInfo memory info = launches[tokenId];
        require(info.registered, "unknown tokenId");
        uint256 ethBefore = address(this).balance;
        uint256 tokBefore = IERC20(info.token).balanceOf(address(this));

        // v4-periphery actions: DECREASE_LIQUIDITY=0x01 (0 liquidity = collect fees), TAKE_PAIR=0x11
        bytes memory actions = abi.encodePacked(bytes1(0x01), bytes1(0x11));
        bytes[] memory params = new bytes[](2);
        params[0] = abi.encode(tokenId, uint256(0), uint128(0), uint128(0), bytes(""));
        params[1] = abi.encode(address(0), info.token, address(this));
        positionManager.modifyLiquidities(abi.encode(actions, params), block.timestamp + 600);

        uint256 okbFees = address(this).balance - ethBefore;
        uint256 tokenFees = IERC20(info.token).balanceOf(address(this)) - tokBefore;
        uint256 share = creatorShareBps(info.additionalTaxBps);

        uint256 creatorOkb = (okbFees * share) / 10_000;
        uint256 creatorTok = (tokenFees * share) / 10_000;
        if (creatorOkb > 0) _sendOkb(info.creator, creatorOkb);
        if (okbFees > creatorOkb) _sendOkb(crozaFeeWallet, okbFees - creatorOkb);
        if (creatorTok > 0) require(IERC20(info.token).transfer(info.creator, creatorTok), "tok creator");
        if (tokenFees > creatorTok) {
            require(IERC20(info.token).transfer(crozaFeeWallet, tokenFees - creatorTok), "tok croza");
        }
        emit Collected(tokenId, okbFees, tokenFees, creatorOkb, okbFees - creatorOkb);
    }

    function _sendOkb(address to, uint256 amount) internal {
        (bool ok, ) = to.call{value: amount}("");
        require(ok, "okb send");
    }

    receive() external payable {}
}

contract CrozaFactory {
    // X Layer 196 Uniswap v4 deployments (@uniswap/sdk-core) (verify before mainnet deploy)
    address public constant POOL_MANAGER = 0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32;
    address public constant POSITION_MANAGER = 0xcF1EAFC6928dC385A342E7C6491d371d2871458b;
    address public constant PERMIT2 = 0x000000000022D473030F116dDEE9F6B43aC78BA3;

    uint256 public constant SUPPLY = 1_000_000_000 ether; // 1B
    uint256 public immutable launchFee; // OKB, set at factory deploy (suggested 0.02 OKB)
    uint16 public constant BASE_FEE_BPS = 100; // 1% total: creator 0.7%, Croza 0.3%
    uint16 public constant BASE_CREATOR_BPS = 70;
    uint16 public constant BASE_CROZA_BPS = 30;
    uint16 public constant MAX_ADDITIONAL_TAX_BPS = 1000; // additional creator tax max 10%
    int24 public constant TICK_SPACING = 200;
    int24 public constant TICK_LOWER = 118400;
    int24 public constant TICK_UPPER = 168000; // start tick: ~1.98e7 token/OKB, FDV ~$4.4k at OKB $87
    uint160 public constant SQRT_PRICE_X96 = 352184988101059782144656327686137;
    // getLiquidityForAmount1(sqrtLower, sqrtUpper, SUPPLY), precomputed
    uint256 public constant LIQUIDITY = 245525422391974941408638;

    CrozaLocker public immutable locker;
    address public immutable crozaFeeWallet;
    mapping(address => uint256) public tokenIdOf; // token => LP tokenId
    mapping(address => address) public creatorOf;

    event Launched(
        address indexed token, address indexed creator, uint256 tokenId,
        uint16 additionalTaxBps, uint24 poolFeePips, string name, string symbol
    );

    constructor(address crozaFeeWallet_, uint256 launchFee_) {
        launchFee = launchFee_;
        require(crozaFeeWallet_ != address(0), "fee wallet");
        crozaFeeWallet = crozaFeeWallet_;
        locker = new CrozaLocker(POSITION_MANAGER, crozaFeeWallet_);
        locker.setFactory(address(this));
    }

    function poolFeePips(uint16 additionalTaxBps) public pure returns (uint24) {
        return uint24(10_000 + uint256(additionalTaxBps) * 100); // 1% base + additional creator tax
    }

    function predictToken(address creator, bytes32 salt, string calldata name, string calldata symbol)
        external
        view
        returns (address)
    {
        bytes32 initHash = keccak256(
            abi.encodePacked(type(CrozaToken).creationCode, abi.encode(name, symbol, SUPPLY, address(this)))
        );
        bytes32 fullSalt = keccak256(abi.encode(creator, salt));
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), address(this), fullSalt, initHash)))));
    }

    /// One tx: deploy token, init v4 pool (ETH/token), mint single-sided LP to locker.
    /// Caller signs (Privy). Value must cover launchFee exactly; excess refunded.
    function launch(
        string calldata name,
        string calldata symbol,
        uint16 additionalTaxBps,
        address creatorFeeRecipient,
        bytes32 salt
    ) external payable returns (address token, uint256 tokenId) {
        require(additionalTaxBps <= MAX_ADDITIONAL_TAX_BPS, "additional tax max 10%");
        require(msg.value >= launchFee, "launch fee");
        address creator = creatorFeeRecipient == address(0) ? msg.sender : creatorFeeRecipient;

        bytes32 fullSalt = keccak256(abi.encode(msg.sender, salt));
        CrozaToken t = new CrozaToken{salt: fullSalt}(name, symbol, SUPPLY, address(this));
        token = address(t);
        require(tokenIdOf[token] == 0, "exists");

        PoolKey memory key = PoolKey({
            currency0: address(0),
            currency1: token,
            fee: poolFeePips(additionalTaxBps),
            tickSpacing: TICK_SPACING,
            hooks: address(0)
        });
        IPoolManager(POOL_MANAGER).initialize(key, SQRT_PRICE_X96);

        // approve exact supply via Permit2 to PositionManager
        require(IERC20(token).approve(PERMIT2, SUPPLY), "approve permit2");
        IPermit2(PERMIT2).approve(token, POSITION_MANAGER, uint160(SUPPLY), uint48(block.timestamp + 600));

        tokenId = IPositionManager(POSITION_MANAGER).nextTokenId();
        // actions: MINT_POSITION=0x02, SETTLE_PAIR=0x0d
        bytes memory actions = abi.encodePacked(bytes1(0x02), bytes1(0x0d));
        bytes[] memory params = new bytes[](2);
        params[0] = abi.encode(
            key, TICK_LOWER, TICK_UPPER, LIQUIDITY, uint128(0), uint128(SUPPLY), address(locker), bytes("")
        );
        params[1] = abi.encode(address(0), token);
        IPositionManager(POSITION_MANAGER).modifyLiquidities(
            abi.encode(actions, params), block.timestamp + 600
        );

        tokenIdOf[token] = tokenId;
        creatorOf[token] = creator;
        locker.register(tokenId, token, creator, additionalTaxBps);

        (bool okFee, ) = crozaFeeWallet.call{value: launchFee}("");
        require(okFee, "fee send");
        if (msg.value > launchFee) {
            (bool okRefund, ) = msg.sender.call{value: msg.value - launchFee}("");
            require(okRefund, "refund");
        }
        emit Launched(token, creator, tokenId, additionalTaxBps, key.fee, name, symbol);
    }
}
