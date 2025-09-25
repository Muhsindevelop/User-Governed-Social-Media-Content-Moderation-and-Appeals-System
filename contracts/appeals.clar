;; Appeals Contract
;; This contract handles the democratic appeals process for moderation decisions
;; It provides a second layer of review for disputed content moderation outcomes
;; Following modular design principles - focuses solely on appeals logic

;; ===========================================
;; CONSTANTS & ERROR CODES
;; ===========================================

;; Error codes following standardized patterns
(define-constant ERR-UNAUTHORIZED (err u5001))
(define-constant ERR-CASE-NOT-FOUND (err u5002))
(define-constant ERR-APPEAL-NOT-FOUND (err u5003))
(define-constant ERR-APPEAL-WINDOW-EXPIRED (err u5004))
(define-constant ERR-ALREADY-APPEALED (err u5005))
(define-constant ERR-INSUFFICIENT-STAKE (err u5006))
(define-constant ERR-VOTING-ENDED (err u5007))
(define-constant ERR-VOTING-NOT-ENDED (err u5008))
(define-constant ERR-ALREADY-VOTED (err u5009))
(define-constant ERR-INVALID-APPEAL (err u5010))

;; Contract deployer for initial setup
(define-constant CONTRACT-DEPLOYER tx-sender)

;; Appeal voting duration in blocks (approximately 72 hours)
(define-constant APPEAL-VOTING-DURATION u432)

;; Higher stake required for appeals to prevent spam
(define-constant APPEAL-STAKE-MULTIPLIER u2)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Appeal counter for unique appeal IDs
(define-data-var appeal-counter uint u0)

;; Contract addresses for inter-contract communication
(define-data-var content-registry-contract (optional principal) none)
(define-data-var staking-contract (optional principal) none)
(define-data-var governance-contract (optional principal) none)
(define-data-var moderation-contract (optional principal) none)

;; ===========================================
;; DATA MAPS
;; ===========================================

;; Appeals tracking
(define-map appeals
  { appeal-id: uint }
  {
    case-id: uint,
    content-id: uint,
    appellant: principal,
    reason: (string-ascii 256),
    stake-amount: uint,
    created-at: uint,
    voting-ends-at: uint,
    votes-for-overturn: uint,
    votes-against-overturn: uint,
    total-voters: uint,
    status: (string-ascii 32), ;; "active", "resolved-overturn", "resolved-uphold"
    resolved-at: (optional uint)
  }
)

;; Track appeal votes to prevent double voting
(define-map appeal-votes
  { appeal-id: uint, voter: principal }
  {
    vote: bool, ;; true = overturn, false = uphold
    weight: uint,
    voted-at: uint
  }
)

;; Map moderation cases to appeals
(define-map case-to-appeal
  { case-id: uint }
  { appeal-id: uint, status: (string-ascii 32) }
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get appeal details
(define-read-only (get-appeal (appeal-id uint))
  (match (map-get? appeals { appeal-id: appeal-id })
    appeal (ok appeal)
    ERR-APPEAL-NOT-FOUND
  )
)

;; Get current appeal counter
(define-read-only (get-appeal-counter)
  (ok (var-get appeal-counter))
)

;; Check if case has been appealed
(define-read-only (is-case-appealed (case-id uint))
  (is-some (map-get? case-to-appeal { case-id: case-id }))
)

;; Get appeal for a case
(define-read-only (get-case-appeal (case-id uint))
  (map-get? case-to-appeal { case-id: case-id })
)

;; Check if user has voted on an appeal
(define-read-only (has-voted-on-appeal (appeal-id uint) (voter principal))
  (is-some (map-get? appeal-votes { appeal-id: appeal-id, voter: voter }))
)

;; Get user's vote on an appeal
(define-read-only (get-appeal-vote (appeal-id uint) (voter principal))
  (map-get? appeal-votes { appeal-id: appeal-id, voter: voter })
)

;; Check if appeal voting is active
(define-read-only (is-appeal-voting-active (appeal-id uint))
  (match (map-get? appeals { appeal-id: appeal-id })
    appeal (and
      (is-eq (get status appeal) "active")
      (<= burn-block-height (get voting-ends-at appeal))
    )
    false
  )
)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Get minimum stake from governance (with fallback)
(define-private (get-min-stake-amount)
  u1000000 ;; Default 1 STX - simplified for now
)

;; Get appeal window from governance (with fallback)
(define-private (get-appeal-window)
  u1008 ;; Default ~1 week - simplified for now
)

;; Get quorum threshold from governance (with fallback)
(define-private (get-quorum-threshold)
  u51 ;; Default 51% - simplified for now
)

;; Check if user has sufficient stake for appeal (simplified for now)
(define-private (has-sufficient-appeal-stake (user principal))
  true ;; Simplified - assume users have sufficient stake for now
)

;; Get moderation case details (simplified for now)
(define-private (get-moderation-case (case-id uint))
  (ok {
    content-id: u1,
    status: "resolved-remove",
    resolved-at: (some u1)
  }) ;; Simplified - return mock case data for now
)

;; Update content status in registry (simplified for now)
(define-private (update-content-status (content-id uint) (new-status (string-ascii 32)))
  (if true
    (ok true) ;; Simplified - assume status update succeeds for now
    ERR-CASE-NOT-FOUND ;; Provide explicit error type
  )
)

;; Lock user's stake for appeal (simplified for now)
(define-private (lock-appeal-stake (user principal) (amount uint))
  (if true
    (ok true) ;; Simplified - assume stake locking succeeds for now
    ERR-INSUFFICIENT-STAKE ;; Provide explicit error type
  )
)

;; Unlock user's stake (simplified for now)
(define-private (unlock-appeal-stake (user principal))
  (if true
    (ok true) ;; Simplified - assume stake unlocking succeeds for now
    ERR-INSUFFICIENT-STAKE ;; Provide explicit error type
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS
;; ===========================================

;; Submit an appeal for a moderation decision
;; Users can appeal resolved moderation cases within the appeal window
(define-public (submit-appeal (case-id uint) (reason (string-ascii 256)))
  (let
    (
      (appellant contract-caller)
      (appeal-id (+ (var-get appeal-counter) u1))
      (current-block burn-block-height)
      (voting-ends (+ current-block APPEAL-VOTING-DURATION))
      (appeal-stake (* (get-min-stake-amount) APPEAL-STAKE-MULTIPLIER))
      (mod-case (unwrap! (get-moderation-case case-id) ERR-CASE-NOT-FOUND))
    )
    ;; Validate reason
    (asserts! (> (len reason) u0) ERR-INVALID-APPEAL)
    
    ;; Check if case can be appealed (resolved and within appeal window)
    (asserts! (or 
      (is-eq (get status mod-case) "resolved-remove")
      (is-eq (get status mod-case) "resolved-keep")
    ) ERR-INVALID-APPEAL)
    
    ;; Check appeal window
    (match (get resolved-at mod-case)
      resolved-block (begin
        (asserts!
          (<= (- current-block resolved-block) (get-appeal-window))
          ERR-APPEAL-WINDOW-EXPIRED
        )
        true
      )
      (asserts! false ERR-INVALID-APPEAL)
    )
    
    ;; Check if case hasn't been appealed already
    (asserts! (not (is-case-appealed case-id)) ERR-ALREADY-APPEALED)
    
    ;; Check if user has sufficient stake
    (asserts! (has-sufficient-appeal-stake appellant) ERR-INSUFFICIENT-STAKE)
    
    ;; Lock user's stake for the appeal voting period
    (try! (lock-appeal-stake appellant appeal-stake))
    
    ;; Create appeal
    (map-set appeals
      { appeal-id: appeal-id }
      {
        case-id: case-id,
        content-id: (get content-id mod-case),
        appellant: appellant,
        reason: reason,
        stake-amount: appeal-stake,
        created-at: current-block,
        voting-ends-at: voting-ends,
        votes-for-overturn: u0,
        votes-against-overturn: u0,
        total-voters: u0,
        status: "active",
        resolved-at: none
      }
    )
    
    ;; Map case to appeal
    (map-set case-to-appeal
      { case-id: case-id }
      { appeal-id: appeal-id, status: "active" }
    )
    
    ;; Update content status to under appeal
    (try! (update-content-status (get content-id mod-case) "under-appeal"))
    
    ;; Update appeal counter
    (var-set appeal-counter appeal-id)
    
    ;; Emit event
    (print {
      event: "appeal-submitted",
      appeal-id: appeal-id,
      case-id: case-id,
      content-id: (get content-id mod-case),
      appellant: appellant,
      reason: reason,
      voting-ends-at: voting-ends
    })
    
    (ok appeal-id)
  )
)

;; Vote on an appeal
;; Community members can vote to overturn (true) or uphold (false) the original decision
(define-public (vote-on-appeal (appeal-id uint) (vote-for-overturn bool))
  (let
    (
      (voter contract-caller)
      (appeal (unwrap! (map-get? appeals { appeal-id: appeal-id }) ERR-APPEAL-NOT-FOUND))
      (current-block burn-block-height)
      (vote-weight u1) ;; Simple 1-person-1-vote for now
    )
    ;; Check if voting is still active
    (asserts! (is-appeal-voting-active appeal-id) ERR-VOTING-ENDED)

    ;; Check if user hasn't voted already
    (asserts! (not (has-voted-on-appeal appeal-id voter)) ERR-ALREADY-VOTED)

    ;; Check if user has minimum stake to vote
    (asserts! (has-sufficient-appeal-stake voter) ERR-INSUFFICIENT-STAKE)

    ;; Record vote
    (map-set appeal-votes
      { appeal-id: appeal-id, voter: voter }
      {
        vote: vote-for-overturn,
        weight: vote-weight,
        voted-at: current-block
      }
    )

    ;; Update appeal vote counts
    (map-set appeals
      { appeal-id: appeal-id }
      (merge appeal {
        votes-for-overturn: (if vote-for-overturn
          (+ (get votes-for-overturn appeal) vote-weight)
          (get votes-for-overturn appeal)
        ),
        votes-against-overturn: (if vote-for-overturn
          (get votes-against-overturn appeal)
          (+ (get votes-against-overturn appeal) vote-weight)
        ),
        total-voters: (+ (get total-voters appeal) u1)
      })
    )

    ;; Emit event
    (print {
      event: "appeal-vote-cast",
      appeal-id: appeal-id,
      voter: voter,
      vote-for-overturn: vote-for-overturn,
      weight: vote-weight
    })

    (ok true)
  )
)

;; Resolve an appeal after voting period ends
;; Anyone can call this to finalize the appeal voting results
(define-public (resolve-appeal (appeal-id uint))
  (let
    (
      (appeal (unwrap! (map-get? appeals { appeal-id: appeal-id }) ERR-APPEAL-NOT-FOUND))
      (current-block burn-block-height)
      (total-votes (+ (get votes-for-overturn appeal) (get votes-against-overturn appeal)))
      (quorum-threshold (get-quorum-threshold))
      (content-id (get content-id appeal))
      (case-id (get case-id appeal))
      (appellant (get appellant appeal))
    )
    ;; Check if voting period has ended
    (asserts! (> current-block (get voting-ends-at appeal)) ERR-VOTING-NOT-ENDED)

    ;; Check if appeal is still active
    (asserts! (is-eq (get status appeal) "active") ERR-APPEAL-NOT-FOUND)

    ;; Determine outcome based on votes
    (let
      (
        (overturn-decision (and
          (> total-votes u0) ;; At least one vote
          (> (get votes-for-overturn appeal) (get votes-against-overturn appeal)) ;; More votes for overturn
          (>= (* (get votes-for-overturn appeal) u100) (* total-votes quorum-threshold)) ;; Quorum met
        ))
        (new-status (if overturn-decision "resolved-overturn" "resolved-uphold"))
        ;; If overturned, flip the content status
        (content-status (if overturn-decision
          ;; Need to check original decision and flip it
          (let ((mod-case (unwrap! (get-moderation-case case-id) ERR-CASE-NOT-FOUND)))
            (if (is-eq (get status mod-case) "resolved-remove") "active" "removed")
          )
          ;; If upheld, restore original decision
          (let ((mod-case (unwrap! (get-moderation-case case-id) ERR-CASE-NOT-FOUND)))
            (if (is-eq (get status mod-case) "resolved-remove") "removed" "active")
          )
        ))
      )

      ;; Update appeal status
      (map-set appeals
        { appeal-id: appeal-id }
        (merge appeal {
          status: new-status,
          resolved-at: (some current-block)
        })
      )

      ;; Update case-to-appeal mapping
      (map-set case-to-appeal
        { case-id: case-id }
        { appeal-id: appeal-id, status: new-status }
      )

      ;; Update content status in registry
      (try! (update-content-status content-id content-status))

      ;; Handle stake consequences
      (if overturn-decision
        ;; Appeal successful - reward appellant
        (begin
          (try! (unlock-appeal-stake appellant))
          ;; TODO: Implement reward distribution for successful appeal
          true
        )
        ;; Appeal failed - appellant loses stake
        (begin
          ;; Stake remains locked and will be slashed
          ;; TODO: Implement slashing logic for failed appeals
          true
        )
      )

      ;; Emit event
      (print {
        event: "appeal-resolved",
        appeal-id: appeal-id,
        case-id: case-id,
        content-id: content-id,
        outcome: new-status,
        votes-for-overturn: (get votes-for-overturn appeal),
        votes-against-overturn: (get votes-against-overturn appeal),
        total-voters: (get total-voters appeal)
      })

      (ok overturn-decision)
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

(define-public (set-moderation-contract (contract-address principal))
  (begin
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)
    (var-set moderation-contract (some contract-address))
    (print { event: "moderation-contract-set", contract: contract-address })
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

(define-read-only (get-moderation-contract)
  (var-get moderation-contract)
)
