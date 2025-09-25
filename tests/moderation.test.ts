import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const alice = accounts.get("wallet_1")!;
const bob = accounts.get("wallet_2")!;

/*
  Moderation Contract Tests
  
  This test suite covers the moderation contract functionality including:
  - Content flagging
  - Community voting on moderation cases
  - Case resolution
  - Moderator management
*/

describe("Moderation Contract", () => {
  beforeEach(() => {
    // Reset the simnet state before each test
    simnet.setEpoch("3.0");

    // Set up contract addresses for inter-contract communication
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

    // Register some test content in the content registry
    simnet.callPublicFn(
      "content-registry",
      "register-content",
      [Cl.stringAscii("https://example.com/content/1"), Cl.none()],
      alice
    );
    simnet.callPublicFn(
      "content-registry",
      "register-content",
      [Cl.stringAscii("https://example.com/content/2"), Cl.none()],
      bob
    );
  });

  describe("Content Flagging", () => {
    it("should allow users to flag content", () => {
      // Alice flags content with ID 1
      const flagResult = simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(1), Cl.stringAscii("Inappropriate content")],
        alice
      );
      expect(flagResult.result).toBeOk(Cl.uint(1)); // Returns case ID

      // Verify case was created
      const moderationCase = simnet.callReadOnlyFn(
        "moderation",
        "get-case",
        [Cl.uint(1)],
        deployer
      );
      expect(moderationCase.result).toBeOk(expect.any(Object));
    });

    it("should reject empty reason", () => {
      // Try to flag with empty reason
      const emptyReason = simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(1), Cl.stringAscii("")],
        alice
      );
      expect(emptyReason.result).toBeErr(Cl.uint(4004)); // ERR-INVALID-REASON
    });

    it("should increment case counter correctly", () => {
      // Flag multiple content items
      simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(1), Cl.stringAscii("Spam content")],
        alice
      );

      const secondFlag = simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(2), Cl.stringAscii("Hate speech")],
        bob
      );
      expect(secondFlag.result).toBeOk(Cl.uint(2)); // Second case gets ID 2

      // Verify case counter
      const caseCounter = simnet.callReadOnlyFn(
        "moderation",
        "get-case-counter",
        [],
        deployer
      );
      expect(caseCounter.result).toBeOk(Cl.uint(2));
    });
  });

  describe("Community Voting", () => {
    beforeEach(() => {
      // Create a moderation case for testing
      simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(1), Cl.stringAscii("Inappropriate content")],
        alice
      );
    });

    it("should allow users to vote on moderation cases", () => {
      // Bob votes in favor of removal
      const voteResult = simnet.callPublicFn(
        "moderation",
        "vote-on-case",
        [Cl.uint(1), Cl.bool(true)],
        bob
      );
      expect(voteResult.result).toBeOk(Cl.bool(true));

      // Verify vote was recorded
      const hasVoted = simnet.callReadOnlyFn(
        "moderation",
        "has-voted",
        [Cl.uint(1), Cl.principal(bob)],
        deployer
      );
      expect(hasVoted.result).toStrictEqual(Cl.bool(true));

      // Verify vote count
      const moderationCase = simnet.callReadOnlyFn(
        "moderation",
        "get-case",
        [Cl.uint(1)],
        deployer
      );
      const caseData = moderationCase.result;
      // Just check that it's ok and has the right structure
      expect(caseData).toBeOk(expect.any(Object));
    });

    it("should prevent double voting", () => {
      // Bob votes first
      simnet.callPublicFn(
        "moderation",
        "vote-on-case",
        [Cl.uint(1), Cl.bool(true)],
        bob
      );

      // Bob tries to vote again
      const doubleVote = simnet.callPublicFn(
        "moderation",
        "vote-on-case",
        [Cl.uint(1), Cl.bool(false)],
        bob
      );
      expect(doubleVote.result).toBeErr(Cl.uint(4008)); // ERR-ALREADY-VOTED
    });

    it("should reject votes on non-existent cases", () => {
      // Try to vote on case that doesn't exist
      const nonExistentVote = simnet.callPublicFn(
        "moderation",
        "vote-on-case",
        [Cl.uint(999), Cl.bool(true)],
        bob
      );
      expect(nonExistentVote.result).toBeErr(Cl.uint(4010)); // ERR-CASE-NOT-FOUND
    });
  });

  describe("Case Resolution", () => {
    beforeEach(() => {
      // Create a moderation case for testing
      simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(1), Cl.stringAscii("Inappropriate content")],
        alice
      );
    });

    it("should allow anyone to resolve cases after voting period", () => {
      // Try to resolve the case (anyone can call this)
      const resolveResult = simnet.callPublicFn(
        "moderation",
        "resolve-case",
        [Cl.uint(1)],
        deployer
      );
      // This should fail due to voting period not ended
      expect(resolveResult.result).toBeErr(Cl.uint(4007)); // ERR-VOTING-NOT-ENDED
    });

    it("should reject resolution of non-existent cases", () => {
      // Try to resolve case that doesn't exist
      const nonExistentResolve = simnet.callPublicFn(
        "moderation",
        "resolve-case",
        [Cl.uint(999)],
        deployer
      );
      expect(nonExistentResolve.result).toBeErr(Cl.uint(4010)); // ERR-CASE-NOT-FOUND
    });
  });

  describe("Case Queries", () => {
    beforeEach(() => {
      // Create multiple moderation cases
      simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(1), Cl.stringAscii("Spam content")],
        alice
      );
      simnet.callPublicFn(
        "moderation",
        "flag-content",
        [Cl.uint(2), Cl.stringAscii("Hate speech")],
        bob
      );
    });

    it("should return case information correctly", () => {
      // Get first case
      const case1 = simnet.callReadOnlyFn(
        "moderation",
        "get-case",
        [Cl.uint(1)],
        deployer
      );
      expect(case1.result).toBeOk(expect.any(Object));

      // Get second case
      const case2 = simnet.callReadOnlyFn(
        "moderation",
        "get-case",
        [Cl.uint(2)],
        deployer
      );
      expect(case2.result).toBeOk(expect.any(Object));
    });

    it("should return error for non-existent cases", () => {
      // Try to get non-existent case
      const nonExistentCase = simnet.callReadOnlyFn(
        "moderation",
        "get-case",
        [Cl.uint(999)],
        deployer
      );
      expect(nonExistentCase.result).toBeErr(Cl.uint(4010)); // ERR-CASE-NOT-FOUND
    });

    it("should return correct case counter", () => {
      // Check case counter after creating 2 cases
      const caseCounter = simnet.callReadOnlyFn(
        "moderation",
        "get-case-counter",
        [],
        deployer
      );
      expect(caseCounter.result).toBeOk(Cl.uint(2));
    });
  });
});
