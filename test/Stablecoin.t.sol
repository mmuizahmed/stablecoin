// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/Stablecoin.sol";

contract MockWETH {
    string public name = "Wrapped Ether";
    string public symbol = "WETH";
    uint8 public decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    function mint(address to, uint256 value) public {
        totalSupply += value;
        balanceOf[to] += value;
        emit Transfer(address(0), to, value);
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

contract MockPriceFeed {
    int256 public price;

    constructor(int256 _price) {
        price = _price;
    }

    function setPrice(int256 _price) public {
        price = _price;
    }

    function latestAnswer() public view returns (int256) {
        return price;
    }
}

contract StablecoinTest is Test {
    MockWETH weth;
    MockPriceFeed feed;
    StableCoin msc;
    StablecoinEngine engine;
    address user = makeAddr("user");
    address liquidator = makeAddr("liquidator");

    function setUp() public {
        weth = new MockWETH();
        feed = new MockPriceFeed(2000e8);
        msc = new StableCoin();
        engine = new StablecoinEngine(address(weth), address(feed), address(msc));
        msc.setEngine(address(engine));
        weth.mint(user, 10 ether);
        weth.mint(liquidator, 10 ether);
    }

    function depositAndMint(address who, uint256 collateral, uint256 mintAmount) internal {
        vm.startPrank(who);
        weth.approve(address(engine), collateral);
        engine.depositCollateral(collateral);
        engine.mint(mintAmount);
        vm.stopPrank();
    }

    function testDepositAndMint() public {
        depositAndMint(user, 10 ether, 5000 ether);
        assertEq(msc.balanceOf(user), 5000 ether);
        assertEq(engine.debtOf(user), 5000 ether);
        assertEq(engine.healthFactor(user), 2e18);
    }

    function testPriceDropLowersHealthFactorAndBlocksMint() public {
        depositAndMint(user, 10 ether, 5000 ether);
        feed.setPrice(800e8);
        assertEq(engine.healthFactor(user), 0.8e18);
        vm.prank(user);
        vm.expectRevert("health factor too low");
        engine.mint(100 ether);
    }

    function testLiquidationAfterPriceDrop() public {
        depositAndMint(user, 10 ether, 5000 ether);
        depositAndMint(liquidator, 10 ether, 2000 ether);
        feed.setPrice(800e8);
        uint256 wethBefore = weth.balanceOf(liquidator);
        vm.prank(liquidator);
        engine.liquidate(user, 1000 ether);
        assertEq(engine.debtOf(user), 4000 ether);
        assertEq(msc.balanceOf(liquidator), 1000 ether);
        assertEq(weth.balanceOf(liquidator) - wethBefore, 1.375 ether);
    }

    function testHealthyPositionCannotBeLiquidated() public {
        depositAndMint(user, 10 ether, 5000 ether);
        depositAndMint(liquidator, 10 ether, 2000 ether);
        vm.prank(liquidator);
        vm.expectRevert("position is healthy");
        engine.liquidate(user, 1000 ether);
    }

    function testBurnAndRedeem() public {
        depositAndMint(user, 10 ether, 5000 ether);
        vm.startPrank(user);
        engine.burn(5000 ether);
        engine.redeemCollateral(10 ether);
        vm.stopPrank();
        assertEq(engine.debtOf(user), 0);
        assertEq(weth.balanceOf(user), 10 ether);
    }
}
