;; Content Registry Contract
;; This contract serves as a neutral data storage layer for all content and its moderation status
;; It maintains separation of concerns by only handling content metadata, not moderation logic
;; Following modular design principles - this contract is purely for data storage

;; ===========================================
;; CONSTANTS & ERROR CODES
;; ===========================================

;; Error codes following standardized patterns
(define-constant ERR-UNAUTHORIZED (err u2001))
(define-constant ERR-CONTENT-NOT-FOUND (err u2002))
(define-constant ERR-INVALID-STATUS (err u2003))
(define-constant ERR-CONTENT-ALREADY-EXISTS (err u2004))
(define-constant ERR-INVALID-URI (err u2005))

;; Content status constants
(define-constant STATUS-ACTIVE "active")
(define-constant STATUS-FLAGGED "flagged")
(define-constant STATUS-REMOVED "removed")
(define-constant STATUS-UNDER-APPEAL "under-appeal")

;; Contract deployer for initial setup
(define-constant CONTRACT-DEPLOYER tx-sender)

;; ===========================================
;; DATA VARIABLES
;; ===========================================

;; Content counter for unique IDs
(define-data-var content-counter uint u0)

;; Authorized contracts that can update content status
;; This allows moderation and appeals contracts to update status without direct dependencies
(define-data-var authorized-updaters (list 10 principal) (list))

;; ===========================================
;; DATA MAPS
;; ===========================================

;; Main content registry - stores all content metadata
(define-map content-by-id
  { id: uint }
  {
    owner: principal,
    uri: (string-ascii 256),
    status: (string-ascii 32),
    created-at: uint,
    updated-at: uint,
    metadata-hash: (optional (buff 32)) ;; Optional hash for content integrity
  }
)

;; Content ownership tracking for efficient queries
(define-map content-by-owner
  { owner: principal, content-id: uint }
  { created-at: uint }
)

;; Status tracking for efficient filtering
(define-map content-by-status
  { status: (string-ascii 32), content-id: uint }
  { updated-at: uint }
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get content details by ID
(define-read-only (get-content (content-id uint))
  (match (map-get? content-by-id { id: content-id })
    content (ok content)
    ERR-CONTENT-NOT-FOUND
  )
)

;; Get current content counter
(define-read-only (get-content-counter)
  (ok (var-get content-counter))
)

;; Check if content exists
(define-read-only (content-exists (content-id uint))
  (is-some (map-get? content-by-id { id: content-id }))
)

;; Get content owner
(define-read-only (get-content-owner (content-id uint))
  (match (map-get? content-by-id { id: content-id })
    content (ok (some (get owner content)))
    (ok none)
  )
)

;; Get content status
(define-read-only (get-content-status (content-id uint))
  (match (map-get? content-by-id { id: content-id })
    content (ok (get status content))
    ERR-CONTENT-NOT-FOUND
  )
)

;; Get content URI
(define-read-only (get-content-uri (content-id uint))
  (match (map-get? content-by-id { id: content-id })
    content (ok (get uri content))
    ERR-CONTENT-NOT-FOUND
  )
)

;; Check if principal is authorized to update content status
(define-read-only (is-authorized-updater (updater principal))
  (is-some (index-of (var-get authorized-updaters) updater))
)

;; Get list of authorized updaters
(define-read-only (get-authorized-updaters)
  (ok (var-get authorized-updaters))
)

;; ===========================================
;; PRIVATE FUNCTIONS
;; ===========================================

;; Validate content status
(define-private (is-valid-status (status (string-ascii 32)))
  (or
    (is-eq status STATUS-ACTIVE)
    (is-eq status STATUS-FLAGGED)
    (is-eq status STATUS-REMOVED)
    (is-eq status STATUS-UNDER-APPEAL)
  )
)

;; Validate URI format (basic validation)
(define-private (is-valid-uri (uri (string-ascii 256)))
  (and
    (> (len uri) u0)
    (<= (len uri) u256)
  )
)

;; ===========================================
;; PUBLIC FUNCTIONS
;; ===========================================

;; Register new content
;; Anyone can register content, but only the owner can modify it
(define-public (register-content 
  (uri (string-ascii 256))
  (metadata-hash (optional (buff 32)))
)
  (let
    (
      (content-id (+ (var-get content-counter) u1))
      (owner contract-caller)
      (current-block burn-block-height) ;; Use burn-block-height for stability
    )
    ;; Validate URI
    (asserts! (is-valid-uri uri) ERR-INVALID-URI)
    
    ;; Create content entry
    (map-set content-by-id
      { id: content-id }
      {
        owner: owner,
        uri: uri,
        status: STATUS-ACTIVE,
        created-at: current-block,
        updated-at: current-block,
        metadata-hash: metadata-hash
      }
    )
    
    ;; Add to owner tracking
    (map-set content-by-owner
      { owner: owner, content-id: content-id }
      { created-at: current-block }
    )
    
    ;; Add to status tracking
    (map-set content-by-status
      { status: STATUS-ACTIVE, content-id: content-id }
      { updated-at: current-block }
    )
    
    ;; Update counter
    (var-set content-counter content-id)
    
    ;; Emit event
    (print {
      event: "content-registered",
      content-id: content-id,
      owner: owner,
      uri: uri,
      status: STATUS-ACTIVE
    })
    
    (ok content-id)
  )
)

;; Update content status (only authorized contracts can call this)
;; This allows moderation and appeals contracts to update status without direct dependencies
(define-public (update-content-status (content-id uint) (new-status (string-ascii 32)))
  (let
    (
      (content (unwrap! (map-get? content-by-id { id: content-id }) ERR-CONTENT-NOT-FOUND))
      (current-block burn-block-height)
      (old-status (get status content))
    )
    ;; Only authorized updaters can change status
    (asserts! (is-authorized-updater contract-caller) ERR-UNAUTHORIZED)

    ;; Validate new status
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)

    ;; Update content status
    (map-set content-by-id
      { id: content-id }
      (merge content {
        status: new-status,
        updated-at: current-block
      })
    )

    ;; Remove from old status tracking
    (map-delete content-by-status
      { status: old-status, content-id: content-id }
    )

    ;; Add to new status tracking
    (map-set content-by-status
      { status: new-status, content-id: content-id }
      { updated-at: current-block }
    )

    ;; Emit event
    (print {
      event: "content-status-updated",
      content-id: content-id,
      old-status: old-status,
      new-status: new-status,
      updater: contract-caller
    })

    (ok true)
  )
)

;; Update content URI (only content owner can call this)
(define-public (update-content-uri (content-id uint) (new-uri (string-ascii 256)))
  (let
    (
      (content (unwrap! (map-get? content-by-id { id: content-id }) ERR-CONTENT-NOT-FOUND))
      (current-block burn-block-height)
    )
    ;; Only content owner can update URI
    (asserts! (is-eq contract-caller (get owner content)) ERR-UNAUTHORIZED)

    ;; Validate new URI
    (asserts! (is-valid-uri new-uri) ERR-INVALID-URI)

    ;; Update content URI
    (map-set content-by-id
      { id: content-id }
      (merge content {
        uri: new-uri,
        updated-at: current-block
      })
    )

    ;; Emit event
    (print {
      event: "content-uri-updated",
      content-id: content-id,
      new-uri: new-uri,
      owner: contract-caller
    })

    (ok true)
  )
)

;; Add authorized updater (only deployer can call initially, later through governance)
(define-public (add-authorized-updater (updater principal))
  (let
    (
      (current-updaters (var-get authorized-updaters))
    )
    ;; Only deployer can add updaters initially (this should be governed later)
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)

    ;; Check if already authorized
    (asserts! (not (is-authorized-updater updater)) ERR-UNAUTHORIZED)

    ;; Add to authorized list (if space available)
    (match (as-max-len? (append current-updaters updater) u10)
      new-list (begin
        (var-set authorized-updaters new-list)
        (print {
          event: "authorized-updater-added",
          updater: updater,
          admin: contract-caller
        })
        (ok true)
      )
      ERR-UNAUTHORIZED ;; List is full
    )
  )
)

;; Remove authorized updater (only deployer can call initially, later through governance)
(define-public (remove-authorized-updater (updater principal))
  (let
    (
      (current-updaters (var-get authorized-updaters))
      (new-updaters (filter is-not-target current-updaters))
    )
    ;; Only deployer can remove updaters initially (this should be governed later)
    (asserts! (is-eq contract-caller CONTRACT-DEPLOYER) ERR-UNAUTHORIZED)

    ;; Check if currently authorized
    (asserts! (is-authorized-updater updater) ERR-UNAUTHORIZED)

    ;; Remove from authorized list
    (var-set authorized-updaters new-updaters)

    ;; Emit event
    (print {
      event: "authorized-updater-removed",
      updater: updater,
      admin: contract-caller
    })

    (ok true)
  )
)

;; Helper function for filtering
(define-private (is-not-target (item principal))
  (not (is-eq item (var-get target-for-removal)))
)

;; Temporary variable for removal filtering
(define-data-var target-for-removal principal 'SP000000000000000000002Q6VF78)
