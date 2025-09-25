;; Staking & Rewards Contract
;; This contract manages economic incentives for moderators and appellants
;; It handles staking, slashing, and reward distribution in a modular way
;; Following modular design principles - this contract focuses solely on economic layer

;; ===========================================
;; CONSTANTS & ERROR CODES
;; ===========================================

;; Error codes following standardized patterns
(define-constant ERR-UNAUTHORIZED (err u3001))
(define-constant ERR-INSUFFICIENT-BALANCE (err u3002))
(define-constant ERR-INSUFFICIENT-STAKE (err u3003))
(define-constant ERR-STAKE-NOT-FOUND (err u3004))
(define-constant ERR-ALREADY-STAKED (err u3005))
(define-constant ERR-STAKE-LOCKED (err u3006))
(define-constant ERR-INVALID-AMOUNT (err u3007))
(define-constant ERR-REWARD-NOT-FOUND (err u3008))

;; Contract deployer for initial setup
(define-constant CONTRACT-DEPLOYER tx-sender)

;; Minimum stake amount (1 STX in microSTX)
(define-constant MIN-STAKE-AMOUNT u1000000)

;; Lock period for stakes (in blocks, approximately 24 hours)
(define-constant STAKE-LOCK-PERIOD u144)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Total staked amount in the system
(define-data-var total-staked uint u0)

;; Total rewards pool
(define-data-var total-rewards uint u0)

;; Authorized contracts that can slash stakes or distribute rewards
(define-data-var authorized-slashers (list 10 principal) (list))
(define-data-var authorized-rewarders (list 10 principal) (list))

;; ===========================================
;; DATA MAPS
;; ===========================================

;; User stakes tracking
(define-map stakes
  { user: principal }
  {
    amount: uint,
    locked-until: uint,
    locked-by: (optional principal), ;; Which contract locked the stake
    created-at: uint,
    updated-at: uint
  }
)

;; User rewards tracking
(define-map rewards
  { user: principal }
  {
    amount: uint,
    last-claimed: uint,
    total-earned: uint
  }
)

;; Stake history for transparency
(define-map stake-history
  { user: principal, action-id: uint }
  {
    action: (string-ascii 32), ;; "stake", "unstake", "slash", "reward"
    amount: uint,
    block-height: uint,
    reason: (optional (string-ascii 256))
  }
)

;; Action counter for unique history IDs
(define-data-var action-counter uint u0)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get user's stake information
(define-read-only (get-stake (user principal))
  (match (map-get? stakes { user: user })
    stake (ok stake)
    ERR-STAKE-NOT-FOUND
  )
)

;; Get user's available stake (not locked)
(define-read-only (get-available-stake (user principal))
  (match (map-get? stakes { user: user })
    stake (if (and 
                (is-some (get locked-by stake))
                (<= burn-block-height (get locked-until stake))
              )
            (ok u0) ;; Stake is locked
            (ok (get amount stake)) ;; Stake is available
          )
    (ok u0) ;; No stake
  )
)

;; Get user's rewards information
(define-read-only (get-rewards (user principal))
  (match (map-get? rewards { user: user })
    reward (ok reward)
    ERR-REWARD-NOT-FOUND
  )
)

;; Get total staked amount
(define-read-only (get-total-staked)
  (ok (var-get total-staked))
)

;; Get total rewards pool
(define-read-only (get-total-rewards)
  (ok (var-get total-rewards))
)

;; Check if principal is authorized slasher
(define-read-only (is-authorized-slasher (slasher principal))
  (is-some (index-of (var-get authorized-slashers) slasher))
)

;; Check if principal is authorized rewarder
(define-read-only (is-authorized-rewarder (rewarder principal))
  (is-some (index-of (var-get authorized-rewarders) rewarder))
)

;; Get stake history for a user
(define-read-only (get-stake-history (user principal) (action-id uint))
  (map-get? stake-history { user: user, action-id: action-id })
)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Helper function to get minimum of two values
(define-private (min (a uint) (b uint))
  (if (<= a b) a b)
)

;; Record stake action in history
(define-private (record-stake-action 
  (user principal)
  (action (string-ascii 32))
  (amount uint)
  (reason (optional (string-ascii 256)))
)
  (let
    (
      (action-id (+ (var-get action-counter) u1))
    )
    (map-set stake-history
      { user: user, action-id: action-id }
      {
        action: action,
        amount: amount,
        block-height: burn-block-height,
        reason: reason
      }
    )
    (var-set action-counter action-id)
    action-id
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS
;; ===========================================

;; Stake STX tokens
;; Users can stake STX to participate in moderation and appeals
(define-public (stake-tokens (amount uint))
  (let
    (
      (user contract-caller)
      (current-block burn-block-height)
      (existing-stake (default-to 
        { amount: u0, locked-until: u0, locked-by: none, created-at: u0, updated-at: u0 }
        (map-get? stakes { user: user })
      ))
    )
    ;; Validate amount
    (asserts! (>= amount MIN-STAKE-AMOUNT) ERR-INVALID-AMOUNT)
    
    ;; Transfer STX from user to contract
    (try! (stx-transfer? amount user (as-contract tx-sender)))
    
    ;; Update or create stake
    (map-set stakes
      { user: user }
      {
        amount: (+ (get amount existing-stake) amount),
        locked-until: (get locked-until existing-stake),
        locked-by: (get locked-by existing-stake),
        created-at: (if (is-eq (get amount existing-stake) u0) current-block (get created-at existing-stake)),
        updated-at: current-block
      }
    )
    
    ;; Update total staked
    (var-set total-staked (+ (var-get total-staked) amount))
    
    ;; Record action
    (record-stake-action user "stake" amount none)
    
    ;; Emit event
    (print {
      event: "tokens-staked",
      user: user,
      amount: amount,
      total-stake: (+ (get amount existing-stake) amount)
    })
    
    (ok true)
  )
)

;; Unstake STX tokens
;; Users can unstake their tokens if they're not locked
(define-public (unstake-tokens (amount uint))
  (let
    (
      (user contract-caller)
      (current-block burn-block-height)
      (stake (unwrap! (map-get? stakes { user: user }) ERR-STAKE-NOT-FOUND))
    )
    ;; Check if stake is locked
    (asserts! (or
      (is-none (get locked-by stake))
      (> current-block (get locked-until stake))
    ) ERR-STAKE-LOCKED)

    ;; Check sufficient stake
    (asserts! (>= (get amount stake) amount) ERR-INSUFFICIENT-STAKE)

    ;; Validate amount
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)

    ;; Update stake
    (map-set stakes
      { user: user }
      (merge stake {
        amount: (- (get amount stake) amount),
        updated-at: current-block
      })
    )

    ;; Update total staked
    (var-set total-staked (- (var-get total-staked) amount))

    ;; Transfer STX back to user
    (try! (as-contract (stx-transfer? amount tx-sender user)))

    ;; Record action
    (record-stake-action user "unstake" amount none)

    ;; Emit event
    (print {
      event: "tokens-unstaked",
      user: user,
      amount: amount,
      remaining-stake: (- (get amount stake) amount)
    })

    (ok true)
  )
)

;; Lock user's stake (only authorized contracts can call)
;; This is used by moderation and appeals contracts to lock stakes during processes
(define-public (lock-stake (user principal) (lock-duration uint) (reason (optional (string-ascii 256))))
  (let
    (
      (stake (unwrap! (map-get? stakes { user: user }) ERR-STAKE-NOT-FOUND))
      (current-block burn-block-height)
      (lock-until (+ current-block lock-duration))
    )
    ;; Only authorized slashers can lock stakes
    (asserts! (is-authorized-slasher contract-caller) ERR-UNAUTHORIZED)

    ;; Check if stake is already locked by another contract
    (asserts! (or
      (is-none (get locked-by stake))
      (> current-block (get locked-until stake))
    ) ERR-STAKE-LOCKED)

    ;; Lock the stake
    (map-set stakes
      { user: user }
      (merge stake {
        locked-until: lock-until,
        locked-by: (some contract-caller),
        updated-at: current-block
      })
    )

    ;; Record action
    (record-stake-action user "lock" (get amount stake) reason)

    ;; Emit event
    (print {
      event: "stake-locked",
      user: user,
      locked-by: contract-caller,
      lock-until: lock-until,
      reason: reason
    })

    (ok true)
  )
)

;; Unlock user's stake (only the contract that locked it can unlock)
(define-public (unlock-stake (user principal))
  (let
    (
      (stake (unwrap! (map-get? stakes { user: user }) ERR-STAKE-NOT-FOUND))
      (current-block burn-block-height)
    )
    ;; Only the contract that locked the stake can unlock it
    (asserts! (is-eq (some contract-caller) (get locked-by stake)) ERR-UNAUTHORIZED)

    ;; Unlock the stake
    (map-set stakes
      { user: user }
      (merge stake {
        locked-until: u0,
        locked-by: none,
        updated-at: current-block
      })
    )

    ;; Record action
    (record-stake-action user "unlock" (get amount stake) none)

    ;; Emit event
    (print {
      event: "stake-unlocked",
      user: user,
      unlocked-by: contract-caller
    })

    (ok true)
  )
)

;; Slash user's stake (only authorized contracts can call)
;; This is used to penalize dishonest behavior in moderation/appeals
(define-public (slash-stake (user principal) (slash-amount uint) (reason (string-ascii 256)))
  (let
    (
      (stake (unwrap! (map-get? stakes { user: user }) ERR-STAKE-NOT-FOUND))
      (current-block burn-block-height)
      (actual-slash (min slash-amount (get amount stake)))
    )
    ;; Only authorized slashers can slash stakes
    (asserts! (is-authorized-slasher contract-caller) ERR-UNAUTHORIZED)

    ;; Validate slash amount
    (asserts! (> slash-amount u0) ERR-INVALID-AMOUNT)

    ;; Update stake
    (map-set stakes
      { user: user }
      (merge stake {
        amount: (- (get amount stake) actual-slash),
        updated-at: current-block
      })
    )

    ;; Update total staked
    (var-set total-staked (- (var-get total-staked) actual-slash))

    ;; Add slashed amount to rewards pool for redistribution
    (var-set total-rewards (+ (var-get total-rewards) actual-slash))

    ;; Record action
    (record-stake-action user "slash" actual-slash (some reason))

    ;; Emit event
    (print {
      event: "stake-slashed",
      user: user,
      slashed-amount: actual-slash,
      reason: reason,
      slashed-by: contract-caller,
      remaining-stake: (- (get amount stake) actual-slash)
    })

    (ok actual-slash)
  )
)

;; Distribute rewards to user (only authorized contracts can call)
;; This is used to reward honest behavior in moderation/appeals
(define-public (distribute-reward (user principal) (reward-amount uint) (reason (string-ascii 256)))
  (let
    (
      (current-block burn-block-height)
      (existing-rewards (default-to
        { amount: u0, last-claimed: u0, total-earned: u0 }
        (map-get? rewards { user: user })
      ))
    )
    ;; Only authorized rewarders can distribute rewards
    (asserts! (is-authorized-rewarder contract-caller) ERR-UNAUTHORIZED)

    ;; Validate reward amount
    (asserts! (> reward-amount u0) ERR-INVALID-AMOUNT)

    ;; Check if enough rewards in pool
    (asserts! (>= (var-get total-rewards) reward-amount) ERR-INSUFFICIENT-BALANCE)

    ;; Update user rewards
    (map-set rewards
      { user: user }
      {
        amount: (+ (get amount existing-rewards) reward-amount),
        last-claimed: (get last-claimed existing-rewards),
        total-earned: (+ (get total-earned existing-rewards) reward-amount)
      }
    )

    ;; Update total rewards pool
    (var-set total-rewards (- (var-get total-rewards) reward-amount))

    ;; Record action
    (record-stake-action user "reward" reward-amount (some reason))

    ;; Emit event
    (print {
      event: "reward-distributed",
      user: user,
      reward-amount: reward-amount,
      reason: reason,
      distributed-by: contract-caller,
      total-rewards: (+ (get amount existing-rewards) reward-amount)
    })

    (ok true)
  )
)

;; Claim rewards (users can claim their accumulated rewards)
(define-public (claim-rewards)
  (let
    (
      (user contract-caller)
      (current-block burn-block-height)
      (user-rewards (unwrap! (map-get? rewards { user: user }) ERR-REWARD-NOT-FOUND))
      (claimable-amount (get amount user-rewards))
    )
    ;; Check if there are rewards to claim
    (asserts! (> claimable-amount u0) ERR-INVALID-AMOUNT)

    ;; Transfer rewards to user
    (try! (as-contract (stx-transfer? claimable-amount tx-sender user)))

    ;; Update rewards record
    (map-set rewards
      { user: user }
      (merge user-rewards {
        amount: u0,
        last-claimed: current-block
      })
    )

    ;; Record action
    (record-stake-action user "claim" claimable-amount none)

    ;; Emit event
    (print {
      event: "rewards-claimed",
      user: user,
      amount: claimable-amount,
      claimed-at: current-block
    })

    (ok claimable-amount)
  )
)

;; Add authorized slasher (only deployer can call initially)
(define-public (add-authorized-slasher (slasher principal))
  (let
    (
      (current-slashers (var-get authorized-slashers))
    )
    ;; Only deployer can add slashers initially
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)

    ;; Add to authorized list
    (match (as-max-len? (append current-slashers slasher) u10)
      new-list (begin
        (var-set authorized-slashers new-list)
        (print { event: "authorized-slasher-added", slasher: slasher })
        (ok true)
      )
      ERR-UNAUTHORIZED
    )
  )
)

;; Add authorized rewarder (only deployer can call initially)
(define-public (add-authorized-rewarder (rewarder principal))
  (let
    (
      (current-rewarders (var-get authorized-rewarders))
    )
    ;; Only deployer can add rewarders initially
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)

    ;; Add to authorized list
    (match (as-max-len? (append current-rewarders rewarder) u10)
      new-list (begin
        (var-set authorized-rewarders new-list)
        (print { event: "authorized-rewarder-added", rewarder: rewarder })
        (ok true)
      )
      ERR-UNAUTHORIZED
    )
  )
)
