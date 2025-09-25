;; Governance Contract
;; This contract manages system-wide parameters for the content moderation system
;; It provides a decentralized way to update critical system settings through proposals
;; Following modular design principles - this contract is stateless and parameter-focused

;; ===========================================
;; CONSTANTS & ERROR CODES
;; ===========================================

;; Error codes following standardized patterns
(define-constant ERR-UNAUTHORIZED (err u1001))
(define-constant ERR-INVALID-PROPOSAL (err u1002))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u1003))
(define-constant ERR-PROPOSAL-EXPIRED (err u1004))
(define-constant ERR-ALREADY-VOTED (err u1005))
(define-constant ERR-INSUFFICIENT-VOTES (err u1006))
(define-constant ERR-INVALID-PARAMETER (err u1007))

;; Contract deployer is initial admin (can be changed through governance)
(define-constant CONTRACT-DEPLOYER tx-sender)

;; Proposal duration in blocks (approximately 1 week assuming 10-minute blocks)
(define-constant PROPOSAL-DURATION u1008)

;; Minimum votes required for proposal to pass (can be updated via governance)
(define-constant DEFAULT-MIN-VOTES u100)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Current admin (can be updated through governance proposals)
(define-data-var admin principal CONTRACT-DEPLOYER)

;; System parameters that can be updated through governance
(define-data-var min-stake uint u1000000) ;; Minimum stake required (in microSTX)
(define-data-var quorum-threshold uint u51) ;; Percentage required for quorum (51%)
(define-data-var voting-period uint u144) ;; Voting period in blocks (~24 hours)
(define-data-var appeal-window uint u1008) ;; Appeal window in blocks (~1 week)
(define-data-var min-votes-required uint DEFAULT-MIN-VOTES)

;; Proposal counter for unique IDs
(define-data-var proposal-counter uint u0)

;; ===========================================
;; DATA MAPS
;; ===========================================

;; Governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer: principal,
    parameter: (string-ascii 32),
    new-value: uint,
    description: (string-ascii 256),
    start-block: uint,
    end-block: uint,
    votes-for: uint,
    votes-against: uint,
    executed: bool
  }
)

;; Track who voted on which proposal to prevent double voting
(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint }
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get current admin
(define-read-only (get-admin)
  (ok (var-get admin))
)

;; Get system parameter values
(define-read-only (get-min-stake)
  (ok (var-get min-stake))
)

(define-read-only (get-quorum-threshold)
  (ok (var-get quorum-threshold))
)

(define-read-only (get-voting-period)
  (ok (var-get voting-period))
)

(define-read-only (get-appeal-window)
  (ok (var-get appeal-window))
)

(define-read-only (get-min-votes-required)
  (ok (var-get min-votes-required))
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal (ok proposal)
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; Check if user has voted on a proposal
(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
)

;; Get current proposal counter
(define-read-only (get-proposal-counter)
  (ok (var-get proposal-counter))
)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Check if caller is admin
(define-private (is-admin (caller principal))
  (is-eq caller (var-get admin))
)

;; Validate parameter name and value
(define-private (is-valid-parameter (param (string-ascii 32)) (value uint))
  (or
    (and (is-eq param "min-stake") (>= value u100000)) ;; Min 0.1 STX
    (and (is-eq param "quorum-threshold") (and (>= value u1) (<= value u100)))
    (and (is-eq param "voting-period") (>= value u144)) ;; Min 24 hours
    (and (is-eq param "appeal-window") (>= value u144)) ;; Min 24 hours
    (and (is-eq param "min-votes-required") (>= value u1))
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS
;; ===========================================

;; Create a new governance proposal
;; Anyone can propose changes to system parameters
(define-public (create-proposal
  (parameter (string-ascii 32))
  (new-value uint)
  (description (string-ascii 256))
)
  (let
    (
      (proposal-id (+ (var-get proposal-counter) u1))
      (start-block burn-block-height) ;; Use burn-block-height for stability
      (end-block (+ burn-block-height PROPOSAL-DURATION))
    )
    ;; Validate parameter
    (asserts! (is-valid-parameter parameter new-value) ERR-INVALID-PARAMETER)

    ;; Create proposal
    (map-set proposals
      { proposal-id: proposal-id }
      {
        proposer: contract-caller,
        parameter: parameter,
        new-value: new-value,
        description: description,
        start-block: start-block,
        end-block: end-block,
        votes-for: u0,
        votes-against: u0,
        executed: false
      }
    )

    ;; Update counter
    (var-set proposal-counter proposal-id)

    ;; Emit event
    (print {
      event: "proposal-created",
      proposal-id: proposal-id,
      proposer: contract-caller,
      parameter: parameter,
      new-value: new-value
    })

    (ok proposal-id)
  )
)

;; Vote on a governance proposal
;; Users can vote for (true) or against (false) a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (voter contract-caller)
      (vote-weight u1) ;; Simple 1-person-1-vote for now, can be enhanced later
    )
    ;; Check proposal is active
    (asserts! (<= burn-block-height (get end-block proposal)) ERR-PROPOSAL-EXPIRED)
    (asserts! (>= burn-block-height (get start-block proposal)) ERR-INVALID-PROPOSAL)

    ;; Check user hasn't voted already
    (asserts! (not (has-voted proposal-id voter)) ERR-ALREADY-VOTED)

    ;; Record vote
    (map-set proposal-votes
      { proposal-id: proposal-id, voter: voter }
      { vote: vote, weight: vote-weight }
    )

    ;; Update proposal vote counts
    (if vote
      ;; Vote for the proposal
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { votes-for: (+ (get votes-for proposal) vote-weight) })
      )
      ;; Vote against the proposal
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { votes-against: (+ (get votes-against proposal) vote-weight) })
      )
    )

    ;; Emit event
    (print {
      event: "vote-cast",
      proposal-id: proposal-id,
      voter: voter,
      vote: vote,
      weight: vote-weight
    })

    (ok true)
  )
)

;; Execute a passed proposal
;; Can be called by anyone once proposal has passed and voting period ended
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
    )
    ;; Check proposal hasn't been executed
    (asserts! (not (get executed proposal)) ERR-INVALID-PROPOSAL)

    ;; Check voting period has ended
    (asserts! (> burn-block-height (get end-block proposal)) ERR-PROPOSAL-EXPIRED)

    ;; Check proposal passed (more votes for than against, minimum votes met)
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR-INSUFFICIENT-VOTES)
    (asserts! (>= (+ (get votes-for proposal) (get votes-against proposal)) (var-get min-votes-required)) ERR-INSUFFICIENT-VOTES)

    ;; Execute parameter change
    (try! (update-parameter (get parameter proposal) (get new-value proposal)))

    ;; Mark as executed
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal { executed: true })
    )

    ;; Emit event
    (print {
      event: "proposal-executed",
      proposal-id: proposal-id,
      parameter: (get parameter proposal),
      new-value: (get new-value proposal)
    })

    (ok true)
  )
)

;; Update system parameter (private function called by execute-proposal)
(define-private (update-parameter (param (string-ascii 32)) (value uint))
  (if (is-eq param "min-stake")
    (begin (var-set min-stake value) (ok true))
    (if (is-eq param "quorum-threshold")
      (begin (var-set quorum-threshold value) (ok true))
      (if (is-eq param "voting-period")
        (begin (var-set voting-period value) (ok true))
        (if (is-eq param "appeal-window")
          (begin (var-set appeal-window value) (ok true))
          (if (is-eq param "min-votes-required")
            (begin (var-set min-votes-required value) (ok true))
            ERR-INVALID-PARAMETER ;; Invalid parameter
          )
        )
      )
    )
  )
)

;; Emergency admin function to update parameters (only for initial setup)
;; This function should be removed or restricted in production
(define-public (admin-update-parameter (param (string-ascii 32)) (value uint))
  (begin
    ;; Only admin can call this
    (asserts! (is-admin contract-caller) ERR-UNAUTHORIZED)

    ;; Validate parameter
    (asserts! (is-valid-parameter param value) ERR-INVALID-PARAMETER)

    ;; Update parameter
    (try! (update-parameter param value))

    ;; Emit event
    (print {
      event: "admin-parameter-update",
      parameter: param,
      new-value: value,
      admin: contract-caller
    })

    (ok true)
  )
)

;; Transfer admin role (only current admin can call)
(define-public (transfer-admin (new-admin principal))
  (begin
    ;; Only current admin can transfer
    (asserts! (is-admin contract-caller) ERR-UNAUTHORIZED)

    ;; Update admin
    (var-set admin new-admin)

    ;; Emit event
    (print {
      event: "admin-transferred",
      old-admin: contract-caller,
      new-admin: new-admin
    })

    (ok true)
  )
)
