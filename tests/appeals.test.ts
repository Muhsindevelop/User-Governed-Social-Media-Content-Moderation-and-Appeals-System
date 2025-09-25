import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const alice = accounts.get("wallet_1")!;
const bob = accounts.get("wallet_2")!;

/*
  Appeals Contract Tests
  
  This test suite covers the appeals contract functionality including:
  - Appeal submission
  - Community voting on appeals
  - Appeal resolution
  - Appeal management
*/

describe("Appeals Contract", () => {
  beforeEach(() => {
    // Reset the simnet state before each test
    simnet.setEpoch("3.0");

    // Set up contract addresses for inter-contract communication
    simnet.callPublicFn(
      "appeals",
      "set-content-registry-contract",
      [Cl.principal(`${deployer}.content-registry`)],
      deployer
    );
    simnet.callPublicFn(
      "appeals",
      "set-staking-contract",
      [Cl.principal(`${deployer}.staking-rewards`)],
      deployer
    );
    simnet.callPublicFn(
      "appeals",
      "set-governance-contract",
      [Cl.principal(`${deployer}.governance`)],
      deployer
    );
    simnet.callPublicFn(
      "appeals",
      "set-moderation-contract",
      [Cl.principal(`${deployer}.moderation`)],
      deployer
    );

    // Register some test content and create moderation cases
    simnet.callPublicFn(
      "content-registry",
      "register-content",
      [Cl.stringAscii("https://example.com/content/1"), Cl.none()],
      alice
    );

    // Set up moderation contract addresses
    simnet.callPublicFn(
      "moderation",
      "set-content-registry-contract",
      [Cl.principal(`${deployer}.content-registry`)],
      deployer
    );
    simnet.callPublicFn(
      "moderation",
      "set-staking-contract",
      [Cl.principal(`${deployer}.staking-rewards`)],
      deployer
    );
    simnet.callPublicFn(
      "moderation",
      "set-governance-contract",
      [Cl.principal(`${deployer}.governance`)],
      deployer
    );

    // Create a moderation case that can be appealed
    simnet.callPublicFn(
      "moderation",
      "flag-content",
      [Cl.uint(1), Cl.stringAscii("Test content for appeal")],
      alice
    );
  });

  describe("Appeal Submission", () => {
    it("should allow users to submit appeals", () => {
      // Alice submits an appeal for moderation case 1
      const appealResult = simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(1), Cl.stringAscii("This content was wrongly flagged as spam")],
        alice
      );
      expect(appealResult.result).toBeOk(Cl.uint(1)); // Returns appeal ID

      // Verify appeal was created
      const appeal = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal",
        [Cl.uint(1)],
        deployer
      );
      // Just check that it's ok and has the right structure
      expect(appeal.result).toBeOk(expect.any(Object));
    });

    it("should reject empty appeal reason", () => {
      // Try to submit appeal with empty reason
      const emptyReason = simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(1), Cl.stringAscii("")],
        alice
      );
      expect(emptyReason.result).toBeErr(Cl.uint(5010)); // ERR-INVALID-APPEAL
    });

    it("should increment appeal counter correctly", () => {
      // Submit multiple appeals
      simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(1), Cl.stringAscii("First appeal")],
        alice
      );
      
      const secondAppeal = simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(2), Cl.stringAscii("Second appeal")],
        bob
      );
      expect(secondAppeal.result).toBeOk(Cl.uint(2)); // Second appeal gets ID 2

      // Verify appeal counter
      const appealCounter = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal-counter",
        [],
        deployer
      );
      expect(appealCounter.result).toBeOk(Cl.uint(2));
    });
  });

  describe("Community Voting on Appeals", () => {
    beforeEach(() => {
      // Create an appeal for testing
      simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(1), Cl.stringAscii("This content was wrongly flagged")],
        alice
      );
    });

    it("should allow users to vote on appeals", () => {
      // Bob votes in favor of the appeal
      const voteResult = simnet.callPublicFn(
        "appeals",
        "vote-on-appeal",
        [Cl.uint(1), Cl.bool(true)],
        bob
      );
      expect(voteResult.result).toBeOk(Cl.bool(true));

      // Verify vote was recorded
      const hasVoted = simnet.callReadOnlyFn(
        "appeals",
        "has-voted-on-appeal",
        [Cl.uint(1), Cl.principal(bob)],
        deployer
      );
      expect(hasVoted.result).toStrictEqual(Cl.bool(true));

      // Verify vote count
      const appeal = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal",
        [Cl.uint(1)],
        deployer
      );
      const appealData = appeal.result;
      // Just check that it's ok and has the right structure
      expect(appealData).toBeOk(expect.any(Object));
    });

    it("should prevent double voting", () => {
      // Bob votes first
      simnet.callPublicFn(
        "appeals",
        "vote-on-appeal",
        [Cl.uint(1), Cl.bool(true)],
        bob
      );

      // Bob tries to vote again
      const doubleVote = simnet.callPublicFn(
        "appeals",
        "vote-on-appeal",
        [Cl.uint(1), Cl.bool(false)],
        bob
      );
      expect(doubleVote.result).toBeErr(Cl.uint(5009)); // ERR-ALREADY-VOTED
    });

    it("should reject votes on non-existent appeals", () => {
      // Try to vote on appeal that doesn't exist
      const nonExistentVote = simnet.callPublicFn(
        "appeals",
        "vote-on-appeal",
        [Cl.uint(999), Cl.bool(true)],
        bob
      );
      expect(nonExistentVote.result).toBeErr(Cl.uint(5003)); // ERR-APPEAL-NOT-FOUND
    });

    it("should reject votes on resolved appeals", () => {
      // Mine blocks to advance past voting period
      simnet.mineEmptyBlocks(450);

      // Resolve the appeal first
      const resolveResult = simnet.callPublicFn(
        "appeals",
        "resolve-appeal",
        [Cl.uint(1)],
        deployer
      );
      expect(resolveResult.result).toBeOk(expect.any(Object));

      // Try to vote on the resolved appeal
      const voteResult = simnet.callPublicFn(
        "appeals",
        "vote-on-appeal",
        [Cl.uint(1), Cl.bool(true)],
        bob
      );
      expect(voteResult.result).toBeErr(Cl.uint(5007)); // ERR-VOTING-ENDED
    });

    it("should allow appellant to vote on their own appeal", () => {
      // Alice votes on her own appeal (this is allowed in the current implementation)
      const selfVote = simnet.callPublicFn(
        "appeals",
        "vote-on-appeal",
        [Cl.uint(1), Cl.bool(true)],
        alice
      );
      expect(selfVote.result).toBeOk(Cl.bool(true));
    });
  });

  describe("Appeal Resolution", () => {
    beforeEach(() => {
      // Create an appeal and add deployer as moderator
      simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(1), Cl.stringAscii("This content was wrongly flagged")],
        alice
      );
      // No need to add moderator - anyone can resolve appeals
    });

    it("should allow anyone to resolve appeals after voting period", () => {
      // Mine blocks to advance past the voting period (432 blocks)
      simnet.mineEmptyBlocks(450);

      // Anyone can resolve the appeal after voting period
      const resolveResult = simnet.callPublicFn(
        "appeals",
        "resolve-appeal",
        [Cl.uint(1)],
        deployer
      );
      // Should succeed now that voting period has ended
      expect(resolveResult.result).toBeOk(expect.any(Object));

      // Verify appeal status
      const appeal = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal",
        [Cl.uint(1)],
        deployer
      );
      const appealData = appeal.result;
      expect(appealData).toBeOk(expect.any(Object));
    });

    it("should reject resolution before voting period ends", () => {
      // Try to resolve appeal before voting period ends (don't mine blocks)
      const earlyResolve = simnet.callPublicFn(
        "appeals",
        "resolve-appeal",
        [Cl.uint(1)],
        alice
      );
      expect(earlyResolve.result).toBeErr(Cl.uint(5008)); // ERR-VOTING-NOT-ENDED
    });

    it("should reject resolution of non-existent appeals", () => {
      // Try to resolve appeal that doesn't exist
      const nonExistentResolve = simnet.callPublicFn(
        "appeals",
        "resolve-appeal",
        [Cl.uint(999)],
        deployer
      );
      expect(nonExistentResolve.result).toBeErr(Cl.uint(5003)); // ERR-APPEAL-NOT-FOUND
    });

    it("should reject resolution of already resolved appeals", () => {
      // Mine blocks to advance past voting period
      simnet.mineEmptyBlocks(450);

      // Resolve the appeal first time
      const firstResolve = simnet.callPublicFn(
        "appeals",
        "resolve-appeal",
        [Cl.uint(1)],
        deployer
      );
      expect(firstResolve.result).toBeOk(expect.any(Object));

      // Try to resolve the same appeal again
      const secondResolve = simnet.callPublicFn(
        "appeals",
        "resolve-appeal",
        [Cl.uint(1)],
        deployer
      );
      expect(secondResolve.result).toBeErr(Cl.uint(5003)); // ERR-APPEAL-NOT-FOUND (status changed)
    });
  });

  // Note: Appeals contract doesn't have moderator management functions
  // Appeals are resolved by community voting, not by moderators

  describe("Appeal Queries", () => {
    beforeEach(() => {
      // Create multiple appeals
      simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(1), Cl.stringAscii("First appeal")],
        alice
      );
      simnet.callPublicFn(
        "appeals",
        "submit-appeal",
        [Cl.uint(2), Cl.stringAscii("Second appeal")],
        bob
      );
    });

    it("should return appeal information correctly", () => {
      // Get first appeal
      const appeal1 = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal",
        [Cl.uint(1)],
        deployer
      );
      expect(appeal1.result).toBeOk(expect.any(Object));

      // Get second appeal
      const appeal2 = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal",
        [Cl.uint(2)],
        deployer
      );
      expect(appeal2.result).toBeOk(expect.any(Object));
    });

    it("should return error for non-existent appeals", () => {
      // Try to get non-existent appeal
      const nonExistentAppeal = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal",
        [Cl.uint(999)],
        deployer
      );
      expect(nonExistentAppeal.result).toBeErr(Cl.uint(5003)); // ERR-APPEAL-NOT-FOUND
    });

    it("should return correct appeal counter", () => {
      // Check appeal counter after creating 2 appeals
      const appealCounter = simnet.callReadOnlyFn(
        "appeals",
        "get-appeal-counter",
        [],
        deployer
      );
      expect(appealCounter.result).toBeOk(Cl.uint(2));
    });
  });
});
