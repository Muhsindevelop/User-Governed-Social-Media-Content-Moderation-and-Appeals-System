;; Moderation Contract
;; This contract handles the flagging of content and community voting process
;; It interacts with other contracts through well-defined interfaces without direct dependencies
;; Following modular design principles - focuses solely on first-level moderation logic

;; ===========================================
;; CONSTANTS & ERROR CODES
;; ===========================================

;; Error codes following standardized patterns
(define-constant ERR-UNAUTHORIZED (err u4001))
(define-constant ERR-CONTENT-NOT-FOUND (err u4002))
(define-constant ERR-ALREADY-FLAGGED (err u4003))
(define-constant ERR-INVALID-REASON (err u4004))
(define-constant ERR-INSUFFICIENT-STAKE (err u4005))
(define-constant ERR-VOTING-ENDED (err u4006))
(define-constant ERR-VOTING-NOT-ENDED (err u4007))
(define-constant ERR-ALREADY-VOTED (err u4008))
(define-constant ERR-INVALID-VOTE (err u4009))
(define-constant ERR-CASE-NOT-FOUND (err u4010))

;; Contract deployer for initial setup
(define-constant CONTRACT-DEPLOYER tx-sender)

;; Voting duration in blocks (approximately 48 hours)
(define-constant VOTING-DURATION u288)

;; Minimum stake required to flag content (will be fetched from governance)
(define-constant DEFAULT-MIN-STAKE u1000000)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Case counter for unique moderation case IDs
(define-data-var case-counter uint u0)

;; Contract addresses for inter-contract communication
(define-data-var content-registry-contract (optional principal) none)
(define-data-var staking-contract (optional principal) none)
(define-data-var governance-contract (optional principal) none)

;; ===========================================
;; DATA MAPS
;; ===========================================

;; Flagged content cases
(define-map flagged-content
  { case-id: uint }
  {
    content-id: uint,
    flagger: principal,
    reason: (string-ascii 256),
    stake-amount: uint,
    created-at: uint,
    voting-ends-at: uint,
    votes-for-removal: uint,
    votes-against-removal: uint,
    total-voters: uint,
    status: (string-ascii 32), ;; "active", "resolved-remove", "resolved-keep", "appealed"
    resolved-at: (optional uint)
  }
)

;; Track votes to prevent double voting
(define-map case-votes
  { case-id: uint, voter: principal }
  {
    vote: bool, ;; true = remove, false = keep
    weight: uint,
    voted-at: uint
  }
)

;; Map content to active moderation cases
(define-map content-to-case
  { content-id: uint }
  { case-id: uint, status: (string-ascii 32) }
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get moderation case details
(define-read-only (get-case (case-id uint))
  (match (map-get? flagged-content { case-id: case-id })
    case (ok case)
    ERR-CASE-NOT-FOUND
  )
)

;; Get current case counter
(define-read-only (get-case-counter)
  (ok (var-get case-counter))
)

;; Check if content is currently flagged
(define-read-only (is-content-flagged (content-id uint))
  (match (map-get? content-to-case { content-id: content-id })
    case-info (is-eq (get status case-info) "active")
    false
  )
)

;; Get active case for content
(define-read-only (get-content-case (content-id uint))
  (map-get? content-to-case { content-id: content-id })
)

;; Check if user has voted on a case
(define-read-only (has-voted (case-id uint) (voter principal))
  (is-some (map-get? case-votes { case-id: case-id, voter: voter }))
)

;; Get user's vote on a case
(define-read-only (get-vote (case-id uint) (voter principal))
  (map-get? case-votes { case-id: case-id, voter: voter })
)

;; Check if voting is active for a case
(define-read-only (is-voting-active (case-id uint))
  (match (map-get? flagged-content { case-id: case-id })
    case (and
      (is-eq (get status case) "active")
      (<= burn-block-height (get voting-ends-at case))
    )
    false
  )
)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Get minimum stake from governance (with fallback)
(define-private (get-min-stake-amount)
  DEFAULT-MIN-STAKE ;; For now, use default - can be enhanced with dynamic calls later
)

;; Get quorum threshold from governance (with fallback)
(define-private (get-quorum-threshold)
  u51 ;; Default 51% - can be enhanced with dynamic calls later
)

;; Check if user has sufficient stake (simplified for now)
(define-private (has-sufficient-stake (user principal) (required-amount uint))
  true ;; Simplified - assume users have sufficient stake for now
)

;; Update content status in registry (simplified for now)
(define-private (update-content-status (content-id uint) (new-status (string-ascii 32)))
  (if true
    (ok true) ;; Simplified - assume status update succeeds for now
    ERR-CONTENT-NOT-FOUND ;; Provide explicit error type
  )
)

;; Lock user's stake (simplified for now)
(define-private (lock-user-stake (user principal) (amount uint) (reason (string-ascii 256)))
  (if true
    (ok true) ;; Simplified - assume stake locking succeeds for now
    ERR-INSUFFICIENT-STAKE ;; Provide explicit error type
  )
)

;; Unlock user's stake (simplified for now)
(define-private (unlock-user-stake (user principal))
  (if true
    (ok true) ;; Simplified - assume stake unlocking succeeds for now
    ERR-INSUFFICIENT-STAKE ;; Provide explicit error type
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS
;; ===========================================

;; Flag content for moderation
;; Any user with sufficient stake can flag content
(define-public (flag-content (content-id uint) (reason (string-ascii 256)))
  (let
    (
      (flagger contract-caller)
      (case-id (+ (var-get case-counter) u1))
      (current-block burn-block-height)
      (voting-ends (+ current-block VOTING-DURATION))
      (min-stake (get-min-stake-amount))
    )
    ;; Validate reason
    (asserts! (> (len reason) u0) ERR-INVALID-REASON)
    
    ;; Check if content exists (through registry contract)
    (asserts! (is-some (var-get content-registry-contract)) ERR-CONTENT-NOT-FOUND)
    
    ;; Check if content is not already flagged
    (asserts! (not (is-content-flagged content-id)) ERR-ALREADY-FLAGGED)
    
    ;; Check if user has sufficient stake
    (asserts! (has-sufficient-stake flagger min-stake) ERR-INSUFFICIENT-STAKE)
    
    ;; Lock user's stake for the voting period
    (try! (lock-user-stake flagger min-stake "content-flagging"))
    
    ;; Create moderation case
    (map-set flagged-content
      { case-id: case-id }
      {
        content-id: content-id,
        flagger: flagger,
        reason: reason,
        stake-amount: min-stake,
        created-at: current-block,
        voting-ends-at: voting-ends,
        votes-for-removal: u0,
        votes-against-removal: u0,
        total-voters: u0,
        status: "active",
        resolved-at: none
      }
    )
    
    ;; Map content to case
    (map-set content-to-case
      { content-id: content-id }
      { case-id: case-id, status: "active" }
    )
    
    ;; Update content status to flagged
    (try! (update-content-status content-id "flagged"))
    
    ;; Update case counter
    (var-set case-counter case-id)
    
    ;; Emit event
    (print {
      event: "content-flagged",
      case-id: case-id,
      content-id: content-id,
      flagger: flagger,
      reason: reason,
      voting-ends-at: voting-ends
    })
    
    (ok case-id)
  )
)

;; Vote on a moderation case
;; Community members can vote to remove (true) or keep (false) flagged content
(define-public (vote-on-case (case-id uint) (vote-for-removal bool))
  (let
    (
      (voter contract-caller)
      (case (unwrap! (map-get? flagged-content { case-id: case-id }) ERR-CASE-NOT-FOUND))
      (current-block burn-block-height)
      (vote-weight u1) ;; Simple 1-person-1-vote for now
    )
    ;; Check if voting is still active
    (asserts! (is-voting-active case-id) ERR-VOTING-ENDED)

    ;; Check if user hasn't voted already
    (asserts! (not (has-voted case-id voter)) ERR-ALREADY-VOTED)

    ;; Check if user has minimum stake to vote
    (asserts! (has-sufficient-stake voter (get-min-stake-amount)) ERR-INSUFFICIENT-STAKE)

    ;; Record vote
    (map-set case-votes
      { case-id: case-id, voter: voter }
      {
        vote: vote-for-removal,
        weight: vote-weight,
        voted-at: current-block
      }
    )

    ;; Update case vote counts
    (map-set flagged-content
      { case-id: case-id }
      (merge case {
        votes-for-removal: (if vote-for-removal
          (+ (get votes-for-removal case) vote-weight)
          (get votes-for-removal case)
        ),
        votes-against-removal: (if vote-for-removal
          (get votes-against-removal case)
          (+ (get votes-against-removal case) vote-weight)
        ),
        total-voters: (+ (get total-voters case) u1)
      })
    )

    ;; Emit event
    (print {
      event: "vote-cast",
      case-id: case-id,
      voter: voter,
      vote-for-removal: vote-for-removal,
      weight: vote-weight
    })

    (ok true)
  )
)

;; Resolve a moderation case after voting period ends
;; Anyone can call this to finalize the voting results
(define-public (resolve-case (case-id uint))
  (let
    (
      (case (unwrap! (map-get? flagged-content { case-id: case-id }) ERR-CASE-NOT-FOUND))
      (current-block burn-block-height)
      (total-votes (+ (get votes-for-removal case) (get votes-against-removal case)))
      (quorum-threshold (get-quorum-threshold))
      (content-id (get content-id case))
      (flagger (get flagger case))
    )
    ;; Check if voting period has ended
    (asserts! (> current-block (get voting-ends-at case)) ERR-VOTING-NOT-ENDED)

    ;; Check if case is still active
    (asserts! (is-eq (get status case) "active") ERR-CASE-NOT-FOUND)

    ;; Determine outcome based on votes
    (let
      (
        (remove-content (and
          (> total-votes u0) ;; At least one vote
          (> (get votes-for-removal case) (get votes-against-removal case)) ;; More votes for removal
          (>= (* (get votes-for-removal case) u100) (* total-votes quorum-threshold)) ;; Quorum met
        ))
        (new-status (if remove-content "resolved-remove" "resolved-keep"))
        (content-status (if remove-content "removed" "active"))
      )

      ;; Update case status
      (map-set flagged-content
        { case-id: case-id }
        (merge case {
          status: new-status,
          resolved-at: (some current-block)
        })
      )

      ;; Update content-to-case mapping
      (map-set content-to-case
        { content-id: content-id }
        { case-id: case-id, status: new-status }
      )

      ;; Update content status in registry
      (try! (update-content-status content-id content-status))

      ;; Handle stake consequences
      (if remove-content
        ;; Content removed - reward flagger, slash those who voted against
        (begin
          ;; Unlock flagger's stake (they were right)
          (try! (unlock-user-stake flagger))
          ;; TODO: Implement reward distribution and slashing logic
          true
        )
        ;; Content kept - unlock flagger's stake but no reward
        (try! (unlock-user-stake flagger))
      )

      ;; Emit event
      (print {
        event: "case-resolved",
        case-id: case-id,
        content-id: content-id,
        outcome: new-status,
        votes-for-removal: (get votes-for-removal case),
        votes-against-removal: (get votes-against-removal case),
        total-voters: (get total-voters case)
      })

      (ok remove-content)
    )
  )
)

;; Set contract addresses for inter-contract communication
;; Only deployer can set these initially (should be governed later)
(define-public (set-content-registry-contract (contract-address principal))
  (begin
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)
    (var-set content-registry-contract (some contract-address))
    (print { event: "content-registry-set", contract: contract-address })
    (ok true)
  )
)

(define-public (set-staking-contract (contract-address principal))
  (begin
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)
    (var-set staking-contract (some contract-address))
    (print { event: "staking-contract-set", contract: contract-address })
    (ok true)
  )
)

(define-public (set-governance-contract (contract-address principal))
  (begin
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)
    (var-set governance-contract (some contract-address))
    (print { event: "governance-contract-set", contract: contract-address })
    (ok true)
  )
)

;; Get contract addresses (for transparency)
(define-read-only (get-content-registry-contract)
  (var-get content-registry-contract)
)

(define-read-only (get-staking-contract)
  (var-get staking-contract)
)

(define-read-only (get-governance-contract)
  (var-get governance-contract)
)
