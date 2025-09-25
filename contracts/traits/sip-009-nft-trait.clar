;; SIP-009 NFT Trait Definition
;; This trait defines the standard interface for Non-Fungible Tokens on Stacks
;; Following the official SIP-009 specification for maximum compatibility

(define-trait nft-trait
  (
    ;; Last token ID, limited to uint range
    ;; Returns the identifier for the last NFT registered using the contract
    ;; This function must never return an error response
    (get-last-token-id () (response uint uint))

    ;; URI for metadata associated with the token
    ;; Takes an NFT identifier and returns a valid URI which resolves to the NFT's metadata
    ;; Returns (ok none) if no metadata exists, (ok (some "<URI>")) if metadata exists
    ;; This function must never return an error response
    (get-token-uri (uint) (response (optional (string-ascii 256)) uint))

    ;; Owner of a given token identifier
    ;; Takes an NFT identifier and returns the principal owning the NFT
    ;; Returns (ok none) if NFT doesn't exist, (ok (some principal)) if it exists
    ;; This function must never return an error response
    (get-owner (uint) (response (optional principal) uint))

    ;; Transfer from the sender to a new principal
    ;; Changes ownership of the NFT from sender to recipient
    ;; Must be defined with define-public and externally callable
    ;; After successful transfer, get-owner must return the recipient as new owner
    (transfer (uint principal principal) (response bool uint))
  )
)
