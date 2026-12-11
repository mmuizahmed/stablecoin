// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface ICollateral {
    function transfer(address to, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

interface IPriceFeed {
    function latestAnswer() external view returns (int256);
}

contract StableCoin {
    string public name = "Muiz Stablecoin";
    string public symbol = "MSC";
    uint8 public decimals = 18;
    uint256 public totalSupply;
    address public engine;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    function setEngine(address _engine) public {
        require(engine == address(0), "engine already set");
        engine = _engine;
    }

    function mint(address to, uint256 value) public {
        require(msg.sender == engine, "only engine");
        totalSupply += value;
        balanceOf[to] += value;
        emit Transfer(address(0), to, value);
    }

    function burn(address from, uint256 value) public {
        require(msg.sender == engine, "only engine");
        require(balanceOf[from] >= value, "not enough balance");
        balanceOf[from] -= value;
        totalSupply -= value;
        emit Transfer(from, address(0), value);
    }

    function transfer(address to, uint256 value) public returns (bool) {
        _transfer(msg.sender, to, value);
        return true;
    }

    function approve(address spender, uint256 value) public returns (bool) {
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) public returns (bool) {
        require(allowance[from][msg.sender] >= value, "allowance too low");
        allowance[from][msg.sender] -= value;
        _transfer(from, to, value);
        return true;
    }

    function _transfer(address from, address to, uint256 value) internal {
        require(balanceOf[from] >= value, "not enough balance");
        balanceOf[from] -= value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
    }
}

contract StablecoinEngine {
    ICollateral public collateralToken;
    IPriceFeed public priceFeed;
    StableCoin public stablecoin;

    uint256 public constant LIQUIDATION_THRESHOLD = 50;
    uint256 public constant LIQUIDATION_BONUS = 10;
    uint256 public constant MIN_HEALTH_FACTOR = 1e18;

    mapping(address => uint256) public collateralOf;
    mapping(address => uint256) public debtOf;

    event CollateralDeposited(address indexed user, uint256 amount);
    event Minted(address indexed user, uint256 amount);
    event Burned(address indexed user, uint256 amount);
    event CollateralRedeemed(address indexed user, uint256 amount);
    event Liquidated(address indexed user, address indexed liquidator, uint256 debtCovered);

    constructor(address _collateral, address _feed, address _stablecoin) {
        collateralToken = ICollateral(_collateral);
        priceFeed = IPriceFeed(_feed);
        stablecoin = StableCoin(_stablecoin);
    }

    function depositCollateral(uint256 amount) public {
        require(amount > 0, "zero amount");
        collateralOf[msg.sender] += amount;
        require(collateralToken.transferFrom(msg.sender, address(this), amount), "transfer failed");
        emit CollateralDeposited(msg.sender, amount);
    }

    function mint(uint256 amount) public {
        require(amount > 0, "zero amount");
        debtOf[msg.sender] += amount;
        require(healthFactor(msg.sender) >= MIN_HEALTH_FACTOR, "health factor too low");
        stablecoin.mint(msg.sender, amount);
        emit Minted(msg.sender, amount);
    }

    function burn(uint256 amount) public {
        require(debtOf[msg.sender] >= amount, "burn more than debt");
        debtOf[msg.sender] -= amount;
        stablecoin.burn(msg.sender, amount);
        emit Burned(msg.sender, amount);
    }

    function redeemCollateral(uint256 amount) public {
        require(collateralOf[msg.sender] >= amount, "not enough collateral");
        collateralOf[msg.sender] -= amount;
        require(healthFactor(msg.sender) >= MIN_HEALTH_FACTOR, "health factor too low");
        require(collateralToken.transfer(msg.sender, amount), "transfer failed");
        emit CollateralRedeemed(msg.sender, amount);
    }

    function collateralValueUsd(address user) public view returns (uint256) {
        uint256 price = uint256(priceFeed.latestAnswer());
        return (collateralOf[user] * price) / 1e8;
    }

    function healthFactor(address user) public view returns (uint256) {
        if (debtOf[user] == 0) return type(uint256).max;
        uint256 adjusted = (collateralValueUsd(user) * LIQUIDATION_THRESHOLD) / 100;
        return (adjusted * 1e18) / debtOf[user];
    }

    function liquidate(address user, uint256 debtToCover) public {
        require(healthFactor(user) < MIN_HEALTH_FACTOR, "position is healthy");
        require(debtOf[user] >= debtToCover, "cover more than debt");
        uint256 price = uint256(priceFeed.latestAnswer());
        uint256 tokenAmount = (debtToCover * 1e8) / price;
        uint256 seized = tokenAmount + (tokenAmount * LIQUIDATION_BONUS) / 100;
        if (seized > collateralOf[user]) seized = collateralOf[user];
        collateralOf[user] -= seized;
        debtOf[user] -= debtToCover;
        stablecoin.burn(msg.sender, debtToCover);
        require(collateralToken.transfer(msg.sender, seized), "transfer failed");
        emit Liquidated(user, msg.sender, debtToCover);
    }
}
