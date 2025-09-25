;; SIP-010 Fungible Token Trait Definition
;; This trait defines the standard interface for Fungible Tokens on Stacks
;; Following the official SIP-010 specification for maximum compatibility

(define-trait sip010-ft-trait
  (
    ;; Transfer from the caller to a new principal
    ;; Transfers an amount of tokens from one principal to another
    ;; If balance is insufficient, must return an err response
    ;; May optionally include a memo which should be emitted using print
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))

    ;; The human readable name of the token
    ;; Returns a human-readable name that may be used in other contracts or off-chain apps
    ;; This function should never return an error response
    (get-name () (response (string-ascii 32) uint))

    ;; The ticker symbol, or empty if none
    ;; Returns the ticker symbol for the token (like "STX" for Stacks)
    ;; This function should never return an error response
    (get-symbol () (response (string-ascii 32) uint))

    ;; The number of decimals used, e.g. 6 would mean 1_000_000 represents 1 token
    ;; Returns the number of decimal places for display purposes
    ;; Token amounts are always represented as unsigned integers internally
    ;; This function should never return an error response
    (get-decimals () (response uint uint))

    ;; The balance of the passed principal
    ;; Returns the token balance of the provided principal
    ;; This function should never return an error response
    (get-balance (principal) (response uint uint))

    ;; The current total supply (which does not need to be a constant)
    ;; Returns the current total supply of the token
    ;; Total supply need not be static and can change over time
    ;; This function should never return an error response
    (get-total-supply () (response uint uint))

    ;; An optional URI that represents metadata of this token
    ;; Returns a valid URI which resolves to a metadata file for the token
    ;; Returns none if the token does not have any off-chain metadata
    ;; Uses string-utf8 instead of string-ascii for broader character support
    ;; This function should never return an error response
    (get-token-uri () (response (optional (string-utf8 256)) uint))
  )
)
