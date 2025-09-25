import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const alice = accounts.get("wallet_1")!;
const bob = accounts.get("wallet_2")!;

/*
  Governance Contract Tests
  
  This test suite covers the governance contract functionality including:
  - Parameter management and updates
  - Proposal creation and voting
  - Proposal execution
  - Admin functions
*/

describe("Governance Contract", () => {
  beforeEach(() => {
    // Reset the simnet state before each test
    simnet.setEpoch("3.0");
  });

  describe("Parameter Management", () => {
    it("should return default parameter values", () => {
      // Test getting default min-stake
      const minStake = simnet.callReadOnlyFn(
        "governance",
        "get-min-stake",
        [],
        deployer
      );
      expect(minStake.result).toBeOk(Cl.uint(1000000)); // 1 STX in microSTX

      // Test getting default quorum threshold
      const quorum = simnet.callReadOnlyFn(
        "governance",
        "get-quorum-threshold",
        [],
        deployer
      );
      expect(quorum.result).toBeOk(Cl.uint(51)); // 51%

      // Test getting default voting period
      const votingPeriod = simnet.callReadOnlyFn(
        "governance",
        "get-voting-period",
        [],
        deployer
      );
      expect(votingPeriod.result).toBeOk(Cl.uint(144)); // ~24 hours

      // Test getting default appeal window
      const appealWindow = simnet.callReadOnlyFn(
        "governance",
        "get-appeal-window",
        [],
        deployer
      );
      expect(appealWindow.result).toBeOk(Cl.uint(1008)); // ~1 week
    });

    it("should allow admin to update parameters", () => {
      // Admin updates min-stake parameter
      const updateResult = simnet.callPublicFn(
        "governance",
        "admin-update-parameter",
        [Cl.stringAscii("min-stake"), Cl.uint(2000000)],
        deployer
      );
      expect(updateResult.result).toBeOk(Cl.bool(true));

      // Verify the parameter was updated
      const newMinStake = simnet.callReadOnlyFn(
        "governance",
        "get-min-stake",
        [],
        deployer
      );
      expect(newMinStake.result).toBeOk(Cl.uint(2000000));
    });

    it("should reject invalid parameter updates", () => {
      // Try to set invalid parameter name
      const invalidParam = simnet.callPublicFn(
        "governance",
        "admin-update-parameter",
        [Cl.stringAscii("invalid-param"), Cl.uint(1000)],
        deployer
      );
      expect(invalidParam.result).toBeErr(Cl.uint(1007)); // ERR-INVALID-PARAMETER

      // Try to set invalid value (quorum > 100%)
      const invalidValue = simnet.callPublicFn(
        "governance",
        "admin-update-parameter",
        [Cl.stringAscii("quorum-threshold"), Cl.uint(150)],
        deployer
      );
      expect(invalidValue.result).toBeErr(Cl.uint(1007)); // ERR-INVALID-PARAMETER
    });

    it("should reject non-admin parameter updates", () => {
      // Non-admin tries to update parameter
      const unauthorizedUpdate = simnet.callPublicFn(
        "governance",
        "admin-update-parameter",
        [Cl.stringAscii("min-stake"), Cl.uint(2000000)],
        alice
      );
      expect(unauthorizedUpdate.result).toBeErr(Cl.uint(1001)); // ERR-UNAUTHORIZED
    });
  });

  describe("Proposal Creation", () => {
    it("should allow anyone to create valid proposals", () => {
      // Alice creates a proposal to increase min-stake
      const createProposal = simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("min-stake"),
          Cl.uint(1500000),
          Cl.stringAscii("Increase minimum stake for better security")
        ],
        alice
      );
      expect(createProposal.result).toBeOk(Cl.uint(1)); // First proposal ID

      // Verify proposal was created
      const proposal = simnet.callReadOnlyFn(
        "governance",
        "get-proposal",
        [Cl.uint(1)],
        deployer
      );
      expect(proposal.result).toBeOk(
        Cl.tuple({
          proposer: Cl.principal(alice),
          parameter: Cl.stringAscii("min-stake"),
          "new-value": Cl.uint(1500000),
          description: Cl.stringAscii("Increase minimum stake for better security"),
          "start-block": Cl.uint(simnet.blockHeight),
          "end-block": Cl.uint(simnet.blockHeight + 1008),
          "votes-for": Cl.uint(0),
          "votes-against": Cl.uint(0),
          executed: Cl.bool(false)
        })
      );
    });

    it("should reject proposals with invalid parameters", () => {
      // Try to create proposal with invalid parameter
      const invalidProposal = simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("invalid-param"),
          Cl.uint(1000),
          Cl.stringAscii("Invalid proposal")
        ],
        alice
      );
      expect(invalidProposal.result).toBeErr(Cl.uint(1007)); // ERR-INVALID-PARAMETER
    });

    it("should increment proposal counter correctly", () => {
      // Create first proposal
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("min-stake"),
          Cl.uint(1500000),
          Cl.stringAscii("First proposal")
        ],
        alice
      );

      // Create second proposal
      const secondProposal = simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("quorum-threshold"),
          Cl.uint(60),
          Cl.stringAscii("Second proposal")
        ],
        bob
      );
      expect(secondProposal.result).toBeOk(Cl.uint(2)); // Second proposal ID

      // Check proposal counter
      const counter = simnet.callReadOnlyFn(
        "governance",
        "get-proposal-counter",
        [],
        deployer
      );
      expect(counter.result).toBeOk(Cl.uint(2));
    });
  });

  describe("Proposal Voting", () => {
    beforeEach(() => {
      // Create a proposal for testing
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("min-stake"),
          Cl.uint(1500000),
          Cl.stringAscii("Test proposal")
        ],
        alice
      );
    });

    it("should allow users to vote on active proposals", () => {
      // Alice votes for the proposal
      const voteResult = simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(true)],
        alice
      );
      expect(voteResult.result).toBeOk(Cl.bool(true));

      // Check that vote was recorded
      const hasVoted = simnet.callReadOnlyFn(
        "governance",
        "has-voted",
        [Cl.uint(1), Cl.principal(alice)],
        deployer
      );
      expect(hasVoted.result).toBe(Cl.bool(true));

      // Check proposal vote count
      const proposal = simnet.callReadOnlyFn(
        "governance",
        "get-proposal",
        [Cl.uint(1)],
        deployer
      );
      const proposalData = proposal.result.expectOk().expectTuple();
      expect(proposalData["votes-for"]).toStrictEqual(Cl.uint(1));
    });

    it("should prevent double voting", () => {
      // Alice votes first time
      simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(true)],
        alice
      );

      // Alice tries to vote again
      const doubleVote = simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(false)],
        alice
      );
      expect(doubleVote.result).toBeErr(Cl.uint(1005)); // ERR-ALREADY-VOTED
    });

    it("should reject votes on expired proposals", () => {
      // Fast forward past proposal end time
      simnet.mineEmptyBlocks(1010); // More than PROPOSAL-DURATION

      // Try to vote on expired proposal
      const expiredVote = simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(true)],
        bob
      );
      expect(expiredVote.result).toBeErr(Cl.uint(1004)); // ERR-PROPOSAL-EXPIRED
    });
  });

  describe("Proposal Execution", () => {
    beforeEach(() => {
      // Create and vote on a proposal
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("min-stake"),
          Cl.uint(1500000),
          Cl.stringAscii("Test proposal")
        ],
        alice
      );

      // Add enough votes to pass
      simnet.callPublicFn("governance", "vote-on-proposal", [Cl.uint(1), Cl.bool(true)], alice);
      simnet.callPublicFn("governance", "vote-on-proposal", [Cl.uint(1), Cl.bool(true)], bob);
    });

    it("should execute passed proposals after voting period", () => {
      // Fast forward past voting period
      simnet.mineEmptyBlocks(1010);

      // Execute the proposal
      const executeResult = simnet.callPublicFn(
        "governance",
        "execute-proposal",
        [Cl.uint(1)],
        deployer
      );
      expect(executeResult.result).toBeOk(Cl.bool(true));

      // Verify parameter was updated
      const newMinStake = simnet.callReadOnlyFn(
        "governance",
        "get-min-stake",
        [],
        deployer
      );
      expect(newMinStake.result).toBeOk(Cl.uint(1500000));

      // Verify proposal is marked as executed
      const proposal = simnet.callReadOnlyFn(
        "governance",
        "get-proposal",
        [Cl.uint(1)],
        deployer
      );
      const proposalData = proposal.result.expectOk().expectTuple();
      expect(proposalData.executed).toStrictEqual(Cl.bool(true));
    });

    it("should reject execution of failed proposals", () => {
      // Create a new proposal that will fail
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("quorum-threshold"),
          Cl.uint(60),
          Cl.stringAscii("Failing proposal")
        ],
        alice
      );

      // Vote against it
      simnet.callPublicFn("governance", "vote-on-proposal", [Cl.uint(2), Cl.bool(false)], alice);
      simnet.callPublicFn("governance", "vote-on-proposal", [Cl.uint(2), Cl.bool(false)], bob);

      // Fast forward past voting period
      simnet.mineEmptyBlocks(1010);

      // Try to execute failed proposal
      const executeResult = simnet.callPublicFn(
        "governance",
        "execute-proposal",
        [Cl.uint(2)],
        deployer
      );
      expect(executeResult.result).toBeErr(Cl.uint(1006)); // ERR-INSUFFICIENT-VOTES
    });
  });

  describe("Admin Functions", () => {
    it("should allow admin transfer", () => {
      // Transfer admin to Alice
      const transferResult = simnet.callPublicFn(
        "governance",
        "transfer-admin",
        [Cl.principal(alice)],
        deployer
      );
      expect(transferResult.result).toBeOk(Cl.bool(true));

      // Verify admin was transferred
      const newAdmin = simnet.callReadOnlyFn(
        "governance",
        "get-admin",
        [],
        deployer
      );
      expect(newAdmin.result).toBeOk(Cl.principal(alice));
    });

    it("should reject unauthorized admin transfer", () => {
      // Non-admin tries to transfer admin
      const unauthorizedTransfer = simnet.callPublicFn(
        "governance",
        "transfer-admin",
        [Cl.principal(bob)],
        alice
      );
      expect(unauthorizedTransfer.result).toBeErr(Cl.uint(1001)); // ERR-UNAUTHORIZED
    });
  });
});
