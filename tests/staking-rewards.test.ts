import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const alice = accounts.get("wallet_1")!;
const bob = accounts.get("wallet_2")!;

/*
  Staking & Rewards Contract Tests
  
  This test suite covers the staking and rewards contract functionality including:
  - Token staking and unstaking
  - Stake locking and unlocking
  - Stake slashing
  - Reward distribution and claiming
  - Authorization management
*/

describe("Staking & Rewards Contract", () => {
  beforeEach(() => {
    // Reset the simnet state before each test
    simnet.setEpoch("3.0");
  });

  describe("Token Staking", () => {
    it("should allow users to stake tokens", () => {
      // Alice stakes 2 STX
      const stakeAmount = 2000000; // 2 STX in microSTX
      const stakeResult = simnet.callPublicFn(
        "staking-rewards",
        "stake-tokens",
        [Cl.uint(stakeAmount)],
        alice
      );
      expect(stakeResult.result).toBeOk(Cl.bool(true));

      // Verify stake was recorded
      const stake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(stake.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(stakeAmount),
          "locked-until": Cl.uint(0),
          "locked-by": Cl.none(),
          "created-at": Cl.uint(simnet.blockHeight - 1),
          "updated-at": Cl.uint(simnet.blockHeight - 1)
        })
      );

      // Verify total staked amount
      const totalStaked = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-total-staked",
        [],
        deployer
      );
      expect(totalStaked.result).toBeOk(Cl.uint(stakeAmount));
    });

    it("should reject stakes below minimum amount", () => {
      // Try to stake less than minimum (1 STX)
      const smallStake = simnet.callPublicFn(
        "staking-rewards",
        "stake-tokens",
        [Cl.uint(500000)], // 0.5 STX
        alice
      );
      expect(smallStake.result).toBeErr(Cl.uint(3007)); // ERR-INVALID-AMOUNT
    });

    it("should allow multiple stakes from same user", () => {
      // Alice stakes 1 STX first
      simnet.callPublicFn(
        "staking-rewards",
        "stake-tokens",
        [Cl.uint(1000000)],
        alice
      );

      // Alice stakes another 1 STX
      const secondStake = simnet.callPublicFn(
        "staking-rewards",
        "stake-tokens",
        [Cl.uint(1000000)],
        alice
      );
      expect(secondStake.result).toBeOk(Cl.bool(true));

      // Verify total stake is 2 STX
      const stake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(stake.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(2000000),
          "locked-until": Cl.uint(0),
          "locked-by": Cl.none(),
          "created-at": Cl.uint(simnet.blockHeight - 1),
          "updated-at": Cl.uint(simnet.blockHeight - 1)
        })
      );
    });
  });

  describe("Token Unstaking", () => {
    beforeEach(() => {
      // Alice stakes 2 STX for testing
      simnet.callPublicFn(
        "staking-rewards",
        "stake-tokens",
        [Cl.uint(2000000)],
        alice
      );
    });

    it("should allow users to unstake tokens", () => {
      // Alice unstakes 1 STX
      const unstakeResult = simnet.callPublicFn(
        "staking-rewards",
        "unstake-tokens",
        [Cl.uint(1000000)],
        alice
      );
      expect(unstakeResult.result).toBeOk(Cl.bool(true));

      // Verify remaining stake
      const stake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(stake.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(1000000),
          "locked-until": Cl.uint(0),
          "locked-by": Cl.none(),
          "created-at": Cl.uint(simnet.blockHeight - 2),
          "updated-at": Cl.uint(simnet.blockHeight - 1)
        })
      );

      // Verify total staked decreased
      const totalStaked = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-total-staked",
        [],
        deployer
      );
      expect(totalStaked.result).toBeOk(Cl.uint(1000000));
    });

    it("should reject unstaking more than staked", () => {
      // Try to unstake more than staked
      const excessiveUnstake = simnet.callPublicFn(
        "staking-rewards",
        "unstake-tokens",
        [Cl.uint(3000000)], // 3 STX, but only 2 STX staked
        alice
      );
      expect(excessiveUnstake.result).toBeErr(Cl.uint(3003)); // ERR-INSUFFICIENT-STAKE
    });

    it("should reject unstaking zero amount", () => {
      // Try to unstake zero
      const zeroUnstake = simnet.callPublicFn(
        "staking-rewards",
        "unstake-tokens",
        [Cl.uint(0)],
        alice
      );
      expect(zeroUnstake.result).toBeErr(Cl.uint(3007)); // ERR-INVALID-AMOUNT
    });

    it("should reject unstaking from non-existent stake", () => {
      // Bob tries to unstake without having staked
      const noStakeUnstake = simnet.callPublicFn(
        "staking-rewards",
        "unstake-tokens",
        [Cl.uint(1000000)],
        bob
      );
      expect(noStakeUnstake.result).toBeErr(Cl.uint(3004)); // ERR-STAKE-NOT-FOUND
    });
  });

  describe("Stake Locking", () => {
    beforeEach(() => {
      // Alice stakes 2 STX and deployer is added as authorized slasher
      simnet.callPublicFn("staking-rewards", "stake-tokens", [Cl.uint(2000000)], alice);
      simnet.callPublicFn("staking-rewards", "add-authorized-slasher", [Cl.principal(deployer)], deployer);
    });

    it("should allow authorized contracts to lock stakes", () => {
      // Deployer (authorized) locks Alice's stake for 100 blocks
      const lockResult = simnet.callPublicFn(
        "staking-rewards",
        "lock-stake",
        [Cl.principal(alice), Cl.uint(100), Cl.some(Cl.stringAscii("Moderation process"))],
        deployer
      );
      expect(lockResult.result).toBeOk(Cl.bool(true));

      // Verify stake is locked
      const stake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(stake.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(2000000),
          "locked-until": Cl.uint(simnet.blockHeight + 99), // 100 blocks from when lock was called
          "locked-by": Cl.some(Cl.principal(deployer)),
          "created-at": Cl.uint(simnet.blockHeight - 2),
          "updated-at": Cl.uint(simnet.blockHeight - 2)
        })
      );

      // Verify available stake is zero
      const availableStake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-available-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(availableStake.result).toBeOk(Cl.uint(0));
    });

    it("should reject locking by unauthorized contracts", () => {
      // Alice (unauthorized) tries to lock her own stake
      const unauthorizedLock = simnet.callPublicFn(
        "staking-rewards",
        "lock-stake",
        [Cl.principal(alice), Cl.uint(100), Cl.none()],
        alice
      );
      expect(unauthorizedLock.result).toBeErr(Cl.uint(3001)); // ERR-UNAUTHORIZED
    });

    it("should allow unlocking by the same contract that locked", () => {
      // First lock the stake
      simnet.callPublicFn(
        "staking-rewards",
        "lock-stake",
        [Cl.principal(alice), Cl.uint(100), Cl.none()],
        deployer
      );

      // Then unlock it
      const unlockResult = simnet.callPublicFn(
        "staking-rewards",
        "unlock-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(unlockResult.result).toBeOk(Cl.bool(true));

      // Verify stake is unlocked
      const stake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(stake.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(2000000),
          "locked-until": Cl.uint(0),
          "locked-by": Cl.none(),
          "created-at": Cl.uint(simnet.blockHeight - 3),
          "updated-at": Cl.uint(simnet.blockHeight - 3)
        })
      );
    });

    it("should reject unlocking by different contract", () => {
      // First lock the stake
      simnet.callPublicFn(
        "staking-rewards",
        "lock-stake",
        [Cl.principal(alice), Cl.uint(100), Cl.none()],
        deployer
      );

      // Add Bob as authorized slasher
      simnet.callPublicFn("staking-rewards", "add-authorized-slasher", [Cl.principal(bob)], deployer);

      // Bob tries to unlock Alice's stake (locked by deployer)
      const unauthorizedUnlock = simnet.callPublicFn(
        "staking-rewards",
        "unlock-stake",
        [Cl.principal(alice)],
        bob
      );
      expect(unauthorizedUnlock.result).toBeErr(Cl.uint(3001)); // ERR-UNAUTHORIZED
    });

    it("should prevent unstaking locked tokens", () => {
      // Lock Alice's stake
      simnet.callPublicFn(
        "staking-rewards",
        "lock-stake",
        [Cl.principal(alice), Cl.uint(100), Cl.none()],
        deployer
      );

      // Alice tries to unstake locked tokens
      const lockedUnstake = simnet.callPublicFn(
        "staking-rewards",
        "unstake-tokens",
        [Cl.uint(1000000)],
        alice
      );
      expect(lockedUnstake.result).toBeErr(Cl.uint(3006)); // ERR-STAKE-LOCKED
    });
  });

  describe("Stake Slashing", () => {
    beforeEach(() => {
      // Alice stakes 2 STX and deployer is added as authorized slasher
      simnet.callPublicFn("staking-rewards", "stake-tokens", [Cl.uint(2000000)], alice);
      simnet.callPublicFn("staking-rewards", "add-authorized-slasher", [Cl.principal(deployer)], deployer);
    });

    it("should allow authorized contracts to slash stakes", () => {
      // Deployer slashes 1 STX from Alice's stake
      const slashResult = simnet.callPublicFn(
        "staking-rewards",
        "slash-stake",
        [Cl.principal(alice), Cl.uint(1000000), Cl.stringAscii("Malicious behavior")],
        deployer
      );
      expect(slashResult.result).toBeOk(Cl.uint(1000000)); // Returns actual slashed amount

      // Verify stake was reduced
      const stake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(stake.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(1000000), // 1 STX remaining
          "locked-until": Cl.uint(0),
          "locked-by": Cl.none(),
          "created-at": Cl.uint(simnet.blockHeight - 2),
          "updated-at": Cl.uint(simnet.blockHeight - 2)
        })
      );

      // Verify total staked decreased
      const totalStaked = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-total-staked",
        [],
        deployer
      );
      expect(totalStaked.result).toBeOk(Cl.uint(1000000));

      // Verify rewards pool increased
      const totalRewards = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-total-rewards",
        [],
        deployer
      );
      expect(totalRewards.result).toBeOk(Cl.uint(1000000)); // Slashed amount added to rewards
    });

    it("should reject slashing by unauthorized contracts", () => {
      // Alice tries to slash her own stake
      const unauthorizedSlash = simnet.callPublicFn(
        "staking-rewards",
        "slash-stake",
        [Cl.principal(alice), Cl.uint(1000000), Cl.stringAscii("Self-slash")],
        alice
      );
      expect(unauthorizedSlash.result).toBeErr(Cl.uint(3001)); // ERR-UNAUTHORIZED
    });

    it("should handle slashing more than available stake", () => {
      // Try to slash 3 STX when only 2 STX is staked
      const excessiveSlash = simnet.callPublicFn(
        "staking-rewards",
        "slash-stake",
        [Cl.principal(alice), Cl.uint(3000000), Cl.stringAscii("Excessive slash")],
        deployer
      );
      expect(excessiveSlash.result).toBeOk(Cl.uint(2000000)); // Returns actual slashed amount (all stake)

      // Verify all stake was slashed
      const stake = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-stake",
        [Cl.principal(alice)],
        deployer
      );
      expect(stake.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(0),
          "locked-until": Cl.uint(0),
          "locked-by": Cl.none(),
          "created-at": Cl.uint(simnet.blockHeight - 2),
          "updated-at": Cl.uint(simnet.blockHeight - 2)
        })
      );
    });
  });

  describe("Reward Distribution", () => {
    beforeEach(() => {
      // Set up rewards pool by slashing some stake
      simnet.callPublicFn("staking-rewards", "stake-tokens", [Cl.uint(2000000)], alice);
      simnet.callPublicFn("staking-rewards", "add-authorized-slasher", [Cl.principal(deployer)], deployer);
      simnet.callPublicFn("staking-rewards", "add-authorized-rewarder", [Cl.principal(deployer)], deployer);
      simnet.callPublicFn(
        "staking-rewards",
        "slash-stake",
        [Cl.principal(alice), Cl.uint(1000000), Cl.stringAscii("Create rewards pool")],
        deployer
      );
    });

    it("should allow authorized contracts to distribute rewards", () => {
      // Distribute 500,000 microSTX to Bob
      const distributeResult = simnet.callPublicFn(
        "staking-rewards",
        "distribute-reward",
        [Cl.principal(bob), Cl.uint(500000), Cl.stringAscii("Good behavior")],
        deployer
      );
      expect(distributeResult.result).toBeOk(Cl.bool(true));

      // Verify Bob's rewards
      const rewards = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-rewards",
        [Cl.principal(bob)],
        deployer
      );
      expect(rewards.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(500000),
          "last-claimed": Cl.uint(0),
          "total-earned": Cl.uint(500000)
        })
      );

      // Verify rewards pool decreased
      const totalRewards = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-total-rewards",
        [],
        deployer
      );
      expect(totalRewards.result).toBeOk(Cl.uint(500000)); // 1M - 500K = 500K
    });

    it("should reject reward distribution by unauthorized contracts", () => {
      // Alice tries to distribute rewards
      const unauthorizedDistribute = simnet.callPublicFn(
        "staking-rewards",
        "distribute-reward",
        [Cl.principal(bob), Cl.uint(500000), Cl.stringAscii("Unauthorized")],
        alice
      );
      expect(unauthorizedDistribute.result).toBeErr(Cl.uint(3001)); // ERR-UNAUTHORIZED
    });

    it("should reject distribution when insufficient rewards pool", () => {
      // Try to distribute more than available in rewards pool
      const excessiveDistribute = simnet.callPublicFn(
        "staking-rewards",
        "distribute-reward",
        [Cl.principal(bob), Cl.uint(2000000), Cl.stringAscii("Too much")],
        deployer
      );
      expect(excessiveDistribute.result).toBeErr(Cl.uint(3002)); // ERR-INSUFFICIENT-BALANCE
    });
  });

  describe("Reward Claiming", () => {
    beforeEach(() => {
      // Set up rewards for Bob
      simnet.callPublicFn("staking-rewards", "stake-tokens", [Cl.uint(2000000)], alice);
      simnet.callPublicFn("staking-rewards", "add-authorized-slasher", [Cl.principal(deployer)], deployer);
      simnet.callPublicFn("staking-rewards", "add-authorized-rewarder", [Cl.principal(deployer)], deployer);
      simnet.callPublicFn(
        "staking-rewards",
        "slash-stake",
        [Cl.principal(alice), Cl.uint(1000000), Cl.stringAscii("Create rewards pool")],
        deployer
      );
      simnet.callPublicFn(
        "staking-rewards",
        "distribute-reward",
        [Cl.principal(bob), Cl.uint(500000), Cl.stringAscii("Good behavior")],
        deployer
      );
    });

    it("should allow users to claim their rewards", () => {
      // Bob claims his rewards
      const claimResult = simnet.callPublicFn(
        "staking-rewards",
        "claim-rewards",
        [],
        bob
      );
      expect(claimResult.result).toBeOk(Cl.uint(500000)); // Returns claimed amount

      // Verify rewards were reset
      const rewards = simnet.callReadOnlyFn(
        "staking-rewards",
        "get-rewards",
        [Cl.principal(bob)],
        deployer
      );
      expect(rewards.result).toBeOk(
        Cl.tuple({
          amount: Cl.uint(0), // Claimable amount reset
          "total-earned": Cl.uint(500000), // Total earned preserved
          "last-claimed": Cl.uint(simnet.blockHeight - 1) // Claim time recorded
        })
      );
    });

    it("should reject claiming when no rewards available", () => {
      // Alice tries to claim rewards without having any
      const noRewardsClaim = simnet.callPublicFn(
        "staking-rewards",
        "claim-rewards",
        [],
        alice
      );
      expect(noRewardsClaim.result).toBeErr(Cl.uint(3008)); // ERR-REWARD-NOT-FOUND
    });

    it("should reject claiming zero rewards", () => {
      // Bob claims his rewards first
      simnet.callPublicFn("staking-rewards", "claim-rewards", [], bob);

      // Bob tries to claim again with zero rewards
      const zeroClaim = simnet.callPublicFn(
        "staking-rewards",
        "claim-rewards",
        [],
        bob
      );
      expect(zeroClaim.result).toBeErr(Cl.uint(3007)); // ERR-INVALID-AMOUNT
    });
  });

  describe("Authorization Management", () => {
    it("should allow deployer to add authorized slashers", () => {
      // Add Alice as authorized slasher
      const addSlasher = simnet.callPublicFn(
        "staking-rewards",
        "add-authorized-slasher",
        [Cl.principal(alice)],
        deployer
      );
      expect(addSlasher.result).toBeOk(Cl.bool(true));

      // Verify Alice is authorized slasher
      const isSlasher = simnet.callReadOnlyFn(
        "staking-rewards",
        "is-authorized-slasher",
        [Cl.principal(alice)],
        deployer
      );
      expect(isSlasher.result).toStrictEqual(Cl.bool(true));
    });

    it("should allow deployer to add authorized rewarders", () => {
      // Add Alice as authorized rewarder
      const addRewarder = simnet.callPublicFn(
        "staking-rewards",
        "add-authorized-rewarder",
        [Cl.principal(alice)],
        deployer
      );
      expect(addRewarder.result).toBeOk(Cl.bool(true));

      // Verify Alice is authorized rewarder
      const isRewarder = simnet.callReadOnlyFn(
        "staking-rewards",
        "is-authorized-rewarder",
        [Cl.principal(alice)],
        deployer
      );
      expect(isRewarder.result).toStrictEqual(Cl.bool(true));
    });

    it("should reject unauthorized attempts to add slashers/rewarders", () => {
      // Alice tries to add herself as slasher
      const unauthorizedSlasher = simnet.callPublicFn(
        "staking-rewards",
        "add-authorized-slasher",
        [Cl.principal(alice)],
        alice
      );
      expect(unauthorizedSlasher.result).toBeErr(Cl.uint(3001)); // ERR-UNAUTHORIZED

      // Alice tries to add herself as rewarder
      const unauthorizedRewarder = simnet.callPublicFn(
        "staking-rewards",
        "add-authorized-rewarder",
        [Cl.principal(alice)],
        alice
      );
      expect(unauthorizedRewarder.result).toBeErr(Cl.uint(3001)); // ERR-UNAUTHORIZED
    });
  });
});
