import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const alice = accounts.get("wallet_1")!;
const bob = accounts.get("wallet_2")!;

/*
  Content Registry Contract Tests
  
  This test suite covers the content registry contract functionality including:
  - Content registration
  - Content status management
  - Content ownership
  - Authorized updater management
*/

describe("Content Registry Contract", () => {
  beforeEach(() => {
    // Reset the simnet state before each test
    simnet.setEpoch("3.0");
  });

  describe("Content Registration", () => {
    it("should allow users to register content", () => {
      // Alice registers content
      const registerResult = simnet.callPublicFn(
        "content-registry",
        "register-content",
        [
          Cl.stringAscii("https://example.com/content/1"),
          Cl.some(Cl.bufferFromHex("1234567890abcdef1234567890abcdef12345678"))
        ],
        alice
      );
      expect(registerResult.result).toBeOk(Cl.uint(1)); // First content ID

      // Verify content was registered
      const content = simnet.callReadOnlyFn(
        "content-registry",
        "get-content",
        [Cl.uint(1)],
        deployer
      );
      expect(content.result).toBeOk(
        Cl.tuple({
          owner: Cl.principal(alice),
          uri: Cl.stringAscii("https://example.com/content/1"),
          status: Cl.stringAscii("active"),
          "created-at": Cl.uint(simnet.blockHeight),
          "updated-at": Cl.uint(simnet.blockHeight),
          "metadata-hash": Cl.some(Cl.bufferFromHex("1234567890abcdef1234567890abcdef12345678"))
        })
      );
    });

    it("should register content without metadata hash", () => {
      // Bob registers content without metadata hash
      const registerResult = simnet.callPublicFn(
        "content-registry",
        "register-content",
        [
          Cl.stringAscii("https://example.com/content/2"),
          Cl.none()
        ],
        bob
      );
      expect(registerResult.result).toBeOk(Cl.uint(1));

      // Verify content was registered without metadata hash
      const content = simnet.callReadOnlyFn(
        "content-registry",
        "get-content",
        [Cl.uint(1)],
        deployer
      );
      const contentData = content.result.expectOk().expectTuple();
      expect(contentData["metadata-hash"]).toStrictEqual(Cl.none());
    });

    it("should reject empty URI", () => {
      // Try to register content with empty URI
      const emptyUriResult = simnet.callPublicFn(
        "content-registry",
        "register-content",
        [
          Cl.stringAscii(""),
          Cl.none()
        ],
        alice
      );
      expect(emptyUriResult.result).toBeErr(Cl.uint(2005)); // ERR-INVALID-URI
    });

    it("should increment content counter correctly", () => {
      // Register first content
      simnet.callPublicFn(
        "content-registry",
        "register-content",
        [Cl.stringAscii("https://example.com/content/1"), Cl.none()],
        alice
      );

      // Register second content
      const secondContent = simnet.callPublicFn(
        "content-registry",
        "register-content",
        [Cl.stringAscii("https://example.com/content/2"), Cl.none()],
        bob
      );
      expect(secondContent.result).toBeOk(Cl.uint(2));

      // Check content counter
      const counter = simnet.callReadOnlyFn(
        "content-registry",
        "get-content-counter",
        [],
        deployer
      );
      expect(counter.result).toBeOk(Cl.uint(2));
    });
  });

  describe("Content Ownership", () => {
    beforeEach(() => {
      // Register content for testing
      simnet.callPublicFn(
        "content-registry",
        "register-content",
        [Cl.stringAscii("https://example.com/content/1"), Cl.none()],
        alice
      );
    });

    it("should return correct content owner", () => {
      const owner = simnet.callReadOnlyFn(
        "content-registry",
        "get-content-owner",
        [Cl.uint(1)],
        deployer
      );
      expect(owner.result).toBeOk(Cl.some(Cl.principal(alice)));
    });

    it("should return none for non-existent content", () => {
      const owner = simnet.callReadOnlyFn(
        "content-registry",
        "get-content-owner",
        [Cl.uint(999)],
        deployer
      );
      expect(owner.result).toBeOk(Cl.none());
    });

    it("should allow owner to update content URI", () => {
      // Alice updates her content URI
      const updateResult = simnet.callPublicFn(
        "content-registry",
        "update-content-uri",
        [Cl.uint(1), Cl.stringAscii("https://example.com/updated-content/1")],
        alice
      );
      expect(updateResult.result).toBeOk(Cl.bool(true));

      // Verify URI was updated
      const uri = simnet.callReadOnlyFn(
        "content-registry",
        "get-content-uri",
        [Cl.uint(1)],
        deployer
      );
      expect(uri.result).toBeOk(Cl.stringAscii("https://example.com/updated-content/1"));
    });

    it("should reject URI update by non-owner", () => {
      // Bob tries to update Alice's content
      const unauthorizedUpdate = simnet.callPublicFn(
        "content-registry",
        "update-content-uri",
        [Cl.uint(1), Cl.stringAscii("https://malicious.com/content")],
        bob
      );
      expect(unauthorizedUpdate.result).toBeErr(Cl.uint(2001)); // ERR-UNAUTHORIZED
    });
  });

  describe("Content Status Management", () => {
    beforeEach(() => {
      // Register content and add deployer as authorized updater
      simnet.callPublicFn(
        "content-registry",
        "register-content",
        [Cl.stringAscii("https://example.com/content/1"), Cl.none()],
        alice
      );
      
      simnet.callPublicFn(
        "content-registry",
        "add-authorized-updater",
        [Cl.principal(deployer)],
        deployer
      );
    });

    it("should allow authorized updaters to change content status", () => {
      // Deployer (authorized) updates content status
      const updateResult = simnet.callPublicFn(
        "content-registry",
        "update-content-status",
        [Cl.uint(1), Cl.stringAscii("flagged")],
        deployer
      );
      expect(updateResult.result).toBeOk(Cl.bool(true));

      // Verify status was updated
      const status = simnet.callReadOnlyFn(
        "content-registry",
        "get-content-status",
        [Cl.uint(1)],
        deployer
      );
      expect(status.result).toBeOk(Cl.stringAscii("flagged"));
    });

    it("should reject status updates by unauthorized users", () => {
      // Alice (not authorized) tries to update status
      const unauthorizedUpdate = simnet.callPublicFn(
        "content-registry",
        "update-content-status",
        [Cl.uint(1), Cl.stringAscii("removed")],
        alice
      );
      expect(unauthorizedUpdate.result).toBeErr(Cl.uint(2001)); // ERR-UNAUTHORIZED
    });

    it("should reject invalid status values", () => {
      // Try to set invalid status
      const invalidStatus = simnet.callPublicFn(
        "content-registry",
        "update-content-status",
        [Cl.uint(1), Cl.stringAscii("invalid-status")],
        deployer
      );
      expect(invalidStatus.result).toBeErr(Cl.uint(2003)); // ERR-INVALID-STATUS
    });

    it("should handle all valid status transitions", () => {
      const validStatuses = ["active", "flagged", "removed", "under-appeal"];
      
      for (const status of validStatuses) {
        const updateResult = simnet.callPublicFn(
          "content-registry",
          "update-content-status",
          [Cl.uint(1), Cl.stringAscii(status)],
          deployer
        );
        expect(updateResult.result).toBeOk(Cl.bool(true));

        // Verify status was updated
        const currentStatus = simnet.callReadOnlyFn(
          "content-registry",
          "get-content-status",
          [Cl.uint(1)],
          deployer
        );
        expect(currentStatus.result).toBeOk(Cl.stringAscii(status));
      }
    });
  });

  describe("Authorized Updater Management", () => {
    it("should allow deployer to add authorized updaters", () => {
      // Add Alice as authorized updater
      const addResult = simnet.callPublicFn(
        "content-registry",
        "add-authorized-updater",
        [Cl.principal(alice)],
        deployer
      );
      expect(addResult.result).toBeOk(Cl.bool(true));

      // Verify Alice is now authorized
      const isAuthorized = simnet.callReadOnlyFn(
        "content-registry",
        "is-authorized-updater",
        [Cl.principal(alice)],
        deployer
      );
      expect(isAuthorized.result).toBe(Cl.bool(true));
    });

    it("should allow deployer to remove authorized updaters", () => {
      // First add Alice as authorized updater
      simnet.callPublicFn(
        "content-registry",
        "add-authorized-updater",
        [Cl.principal(alice)],
        deployer
      );

      // Then remove Alice
      const removeResult = simnet.callPublicFn(
        "content-registry",
        "remove-authorized-updater",
        [Cl.principal(alice)],
        deployer
      );
      expect(removeResult.result).toBeOk(Cl.bool(true));

      // Verify Alice is no longer authorized
      const isAuthorized = simnet.callReadOnlyFn(
        "content-registry",
        "is-authorized-updater",
        [Cl.principal(alice)],
        deployer
      );
      expect(isAuthorized.result).toBe(Cl.bool(false));
    });

    it("should reject unauthorized attempts to manage updaters", () => {
      // Alice tries to add herself as authorized updater
      const unauthorizedAdd = simnet.callPublicFn(
        "content-registry",
        "add-authorized-updater",
        [Cl.principal(alice)],
        alice
      );
      expect(unauthorizedAdd.result).toBeErr(Cl.uint(2001)); // ERR-UNAUTHORIZED

      // Alice tries to remove deployer as authorized updater
      const unauthorizedRemove = simnet.callPublicFn(
        "content-registry",
        "remove-authorized-updater",
        [Cl.principal(deployer)],
        alice
      );
      expect(unauthorizedRemove.result).toBeErr(Cl.uint(2001)); // ERR-UNAUTHORIZED
    });

    it("should return list of authorized updaters", () => {
      // Add multiple authorized updaters
      simnet.callPublicFn("content-registry", "add-authorized-updater", [Cl.principal(alice)], deployer);
      simnet.callPublicFn("content-registry", "add-authorized-updater", [Cl.principal(bob)], deployer);

      // Get list of authorized updaters
      const updaters = simnet.callReadOnlyFn(
        "content-registry",
        "get-authorized-updaters",
        [],
        deployer
      );
      
      const updatersList = updaters.result.expectOk().expectList();
      expect(updatersList).toHaveLength(2);
      expect(updatersList).toContain(Cl.principal(alice));
      expect(updatersList).toContain(Cl.principal(bob));
    });
  });

  describe("Content Queries", () => {
    beforeEach(() => {
      // Register multiple content items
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

    it("should check if content exists", () => {
      // Check existing content
      const exists1 = simnet.callReadOnlyFn(
        "content-registry",
        "content-exists",
        [Cl.uint(1)],
        deployer
      );
      expect(exists1.result).toBe(Cl.bool(true));

      // Check non-existing content
      const exists999 = simnet.callReadOnlyFn(
        "content-registry",
        "content-exists",
        [Cl.uint(999)],
        deployer
      );
      expect(exists999.result).toBe(Cl.bool(false));
    });

    it("should return error for non-existent content queries", () => {
      // Try to get non-existent content
      const nonExistent = simnet.callReadOnlyFn(
        "content-registry",
        "get-content",
        [Cl.uint(999)],
        deployer
      );
      expect(nonExistent.result).toBeErr(Cl.uint(2002)); // ERR-CONTENT-NOT-FOUND

      // Try to get status of non-existent content
      const nonExistentStatus = simnet.callReadOnlyFn(
        "content-registry",
        "get-content-status",
        [Cl.uint(999)],
        deployer
      );
      expect(nonExistentStatus.result).toBeErr(Cl.uint(2002)); // ERR-CONTENT-NOT-FOUND

      // Try to get URI of non-existent content
      const nonExistentUri = simnet.callReadOnlyFn(
        "content-registry",
        "get-content-uri",
        [Cl.uint(999)],
        deployer
      );
      expect(nonExistentUri.result).toBeErr(Cl.uint(2002)); // ERR-CONTENT-NOT-FOUND
    });
  });
});
