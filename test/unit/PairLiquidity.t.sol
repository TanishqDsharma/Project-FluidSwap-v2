// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";
import {Base} from "../Base.t.sol";

contract PairLiquidityTest is Base {
    function _assertReserves(uint256 expected0, uint256 expected1) private view {
        (uint112 reserve0, uint112 reserve1, uint32 updated) = pair.getReserves();
        assertEq(reserve0, expected0);
        assertEq(reserve1, expected1);
        assertEq(updated, uint32(block.timestamp));
    }

    // -------------------------------------------------------------------- mint

    function test_FirstDeposit_MintsTheGeometricMeanMinusLockedLiquidity() public {
        token0.mint(address(pair), 1 ether);
        token1.mint(address(pair), 4 ether);

        vm.expectEmit(address(pair));
        emit IFluidSwapV2Pair.Sync(1 ether, 4 ether);
        vm.expectEmit(address(pair));
        emit IFluidSwapV2Pair.Mint(address(this), 1 ether, 4 ether);
        uint256 minted = pair.mint(lp);

        // sqrt(1 * 4) = 2
        assertEq(minted, 2 ether - MIN_LIQUIDITY);
        assertEq(pair.balanceOf(lp), 2 ether - MIN_LIQUIDITY);
        assertEq(pair.balanceOf(DEAD), MIN_LIQUIDITY);
        assertEq(pair.totalSupply(), 2 ether);
        _assertReserves(1 ether, 4 ether);
    }

    function test_LaterDeposit_MintsInProportion() public {
        _deposit(1 ether, 4 ether, lp);
        assertEq(_deposit(2 ether, 8 ether, trader), 4 ether);
        assertEq(pair.totalSupply(), 6 ether);
        _assertReserves(3 ether, 12 ether);
    }

    function test_UnbalancedDeposit_IsPaidForTheSmallerSide() public {
        _deposit(1 ether, 4 ether, lp);
        // Twice token0 but only half of token1: counts as half.
        assertEq(_deposit(2 ether, 2 ether, trader), 1 ether);
        // The other way round: token0 is now the smaller side. 0.3 / 3 of a supply of 3.
        assertEq(_deposit(0.3 ether, 6 ether, trader), 0.3 ether);
    }

    function test_RevertWhen_FirstDepositOnlyCoversLockedLiquidity() public {
        token0.mint(address(pair), MIN_LIQUIDITY);
        token1.mint(address(pair), MIN_LIQUIDITY);
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidityMinted.selector);
        pair.mint(lp);
    }

    function test_RevertWhen_DepositIsWorthNothing() public {
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidityMinted.selector);
        pair.mint(lp);

        _deposit(1 ether, 4 ether, lp);
        token0.mint(address(pair), 1 ether);
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidityMinted.selector);
        pair.mint(lp);
    }

    function test_RevertWhen_EitherReserveWouldOverflow() public {
        uint256 tooMuch = uint256(type(uint112).max) + 1;
        uint256 snapshot = vm.snapshotState();
        token0.mint(address(pair), tooMuch);
        token1.mint(address(pair), 1 ether);
        vm.expectRevert(IFluidSwapV2Pair.ReserveOverflow.selector);
        pair.mint(lp);

        vm.revertToState(snapshot);
        token0.mint(address(pair), 1 ether);
        token1.mint(address(pair), tooMuch);
        vm.expectRevert(IFluidSwapV2Pair.ReserveOverflow.selector);
        pair.mint(lp);
    }

    // -------------------------------------------------------------------- burn

    function test_Burn_PaysAProportionalShare() public {
        _deposit(1 ether, 4 ether, lp);
        vm.prank(lp);
        assertTrue(pair.transfer(address(pair), 0.5 ether));

        vm.expectEmit(address(pair));
        emit IFluidSwapV2Pair.Sync(0.75 ether, 3 ether);
        vm.expectEmit(address(pair));
        emit IFluidSwapV2Pair.Burn(address(this), 0.25 ether, 1 ether, recipient);
        (uint256 amount0, uint256 amount1) = pair.burn(recipient);

        assertEq(amount0, 0.25 ether);
        assertEq(amount1, 1 ether);
        assertEq(token0.balanceOf(recipient), 0.25 ether);
        assertEq(token1.balanceOf(recipient), 1 ether);
        assertEq(pair.balanceOf(address(pair)), 0);
        assertEq(pair.totalSupply(), 1.5 ether);
        _assertReserves(0.75 ether, 3 ether);
    }

    function test_Burn_ByEveryoneLeavesThePoolUsable() public {
        uint256 minted = _deposit(1 ether, 4 ether, lp);
        _withdraw(lp, minted, lp);
        assertEq(pair.totalSupply(), MIN_LIQUIDITY);
        // Only the share behind the locked LP tokens is left: 1000 of 2e18.
        _assertReserves(500, 2000);
        assertEq(_deposit(1 ether, 4 ether, trader), 2 ether);
    }

    function test_RevertWhen_NothingIsBurned() public {
        _deposit(1 ether, 4 ether, lp);
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidityBurned.selector);
        pair.burn(lp);
    }

    function test_RevertWhen_BurnPaysNothingOfOneToken() public {
        uint256 snapshot = vm.snapshotState();
        _deposit(1 ether, 1000, lp);
        vm.prank(lp);
        assertTrue(pair.transfer(address(pair), 1e6));
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidityBurned.selector);
        pair.burn(lp);

        vm.revertToState(snapshot);
        _deposit(1000, 1 ether, lp);
        vm.prank(lp);
        assertTrue(pair.transfer(address(pair), 1e6));
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidityBurned.selector);
        pair.burn(lp);
    }

    // ----------------------------------------------------------- skim and sync

    function test_Skim_SendsOnlyTheExcess() public {
        _deposit(1 ether, 4 ether, lp);
        token0.mint(address(pair), 3);
        token1.mint(address(pair), 5);
        pair.skim(recipient);
        assertEq(token0.balanceOf(recipient), 3);
        assertEq(token1.balanceOf(recipient), 5);
        assertEq(token0.balanceOf(address(pair)), 1 ether);
        assertEq(token1.balanceOf(address(pair)), 4 ether);
    }

    function test_Sync_AdoptsTheCurrentBalances() public {
        _deposit(1 ether, 4 ether, lp);
        token0.mint(address(pair), 1 ether);
        token1.burn(address(pair), 1 ether);
        pair.sync();
        _assertReserves(2 ether, 3 ether);
    }

    // ----------------------------------------------------------------- permits

    function test_Permit_ApprovesWithASignature() public {
        (address owner, uint256 key) = makeAddrAndKey("signer");
        bytes32 digest = _permitDigest(owner, trader, 5, block.timestamp);
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, digest);

        pair.permit(owner, trader, 5, block.timestamp, v, r, s);
        assertEq(pair.allowance(owner, trader), 5);
        assertEq(pair.nonces(owner), 1);

        // The nonce moved on, so the same signature cannot be used twice.
        vm.expectPartialRevert(ERC20Permit.ERC2612InvalidSigner.selector);
        pair.permit(owner, trader, 5, block.timestamp, v, r, s);
    }

    function test_LpToken_Metadata() public view {
        assertEq(pair.name(), "FluidSwap V2");
        assertEq(pair.symbol(), "FLUID-V2");
        assertEq(pair.decimals(), 18);
    }

    function _permitDigest(address owner, address spender, uint256 value, uint256 deadline)
        private
        view
        returns (bytes32)
    {
        bytes32 typeHash =
            keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");
        bytes32 structHash = keccak256(abi.encode(typeHash, owner, spender, value, pair.nonces(owner), deadline));
        return keccak256(abi.encodePacked("\x19\x01", pair.DOMAIN_SEPARATOR(), structHash));
    }
}
