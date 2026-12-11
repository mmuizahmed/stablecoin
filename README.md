# Stablecoin

Deposit WETH collateral and mint MSC against it (50% liquidation threshold).
If price drops and health factor goes below 1, anyone can liquidate for a 10% bonus.
Mocks for local testing are in the test file: MockWETH and MockPriceFeed.

Run tests:
```bash
forge test
```
