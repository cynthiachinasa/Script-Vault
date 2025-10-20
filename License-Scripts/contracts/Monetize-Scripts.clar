;; Script Rights Marketplace - A decentralized platform for trading screenplay licenses
;; Writers can monetize their scripts through multiple licensing models with automated royalty distribution
;; Supports personal, commercial, exclusive, and unlimited licensing options with built-in review system

;; Error codes for contract operations
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-SCRIPT-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u102))
(define-constant ERR-SCRIPT-ALREADY-EXISTS (err u103))
(define-constant ERR-INVALID-LICENSE-TYPE (err u104))
(define-constant ERR-LICENSE-EXPIRED (err u105))
(define-constant ERR-SCRIPT-NOT-ACTIVE (err u106))
(define-constant ERR-INVALID-PRICE (err u107))
(define-constant ERR-TRANSFER-FAILED (err u108))
(define-constant ERR-ALREADY-PURCHASED (err u109))
(define-constant ERR-INVALID-ROYALTY-RATE (err u110))
(define-constant ERR-INVALID-INPUT (err u111))
(define-constant ERR-INVALID-RATING (err u112))

;; Platform configuration constants
(define-constant contract-deployer tx-sender)
(define-constant platform-fee-percentage u250) ;; 2.5% represented as 250 basis points out of 10000
(define-constant maximum-royalty-percentage u1000) ;; 10% maximum royalty cap
(define-constant seconds-in-day u86400)

;; License tier identifiers
(define-constant license-tier-personal u1)
(define-constant license-tier-commercial u2)
(define-constant license-tier-exclusive u3)
(define-constant license-tier-unlimited u4)

;; Global state variables
(define-data-var script-id-counter uint u1)
(define-data-var platform-revenue-address principal contract-deployer)

;; Core data structure for screenplay metadata and pricing
(define-map screenplay-registry
    uint ;; unique screenplay identifier
    {
        creator: principal,
        screenplay-title: (string-utf8 100),
        synopsis: (string-utf8 500),
        category: (string-utf8 50),
        content-hash: (string-ascii 64), ;; IPFS content identifier
        personal-tier-cost: uint,
        commercial-tier-cost: uint,
        exclusive-tier-cost: uint,
        creator-royalty-bps: uint, ;; royalty in basis points
        available-for-purchase: bool,
        listing-timestamp: uint,
        purchase-count: uint
    }
)

;; Tracks all license purchases and their validity periods
(define-map license-ownership-records
    {screenplay-id: uint, licensee: principal, tier: uint}
    {
        acquired-at-block: uint,
        valid-until-block: (optional uint),
        currently-active: bool,
        payment-amount: uint
    }
)

;; Financial tracking for screenplay creators
(define-map creator-revenue-ledger
    principal
    {
        lifetime-revenue: uint,
        pending-withdrawal: uint,
        cumulative-withdrawals: uint
    }
)

;; Aggregated platform metrics
(define-map marketplace-analytics
    (string-ascii 20)
    uint
)

;; User-generated reviews and ratings for screenplays
(define-map screenplay-feedback
    {screenplay-id: uint, critic: principal}
    {
        star-rating: uint, ;; scale of 1-5
        written-feedback: (string-utf8 300),
        submitted-at-block: uint
    }
)

;; Validates that a UTF-8 string contains actual content
(define-private (has-valid-string-content (input (string-utf8 500)))
    (> (len input) u0)
)

;; Validates ASCII string format and length constraints
(define-private (has-valid-ascii-format (input (string-ascii 64)))
    (and 
        (> (len input) u0)
        (<= (len input) u64)
    )
)

;; Verifies IPFS hash meets minimum format requirements
(define-private (is-valid-content-hash (hash (string-ascii 64)))
    (and 
        (>= (len hash) u44) ;; IPFS CIDv0 minimum length
        (<= (len hash) u64) ;; maximum supported length
        (> (len hash) u0)
    )
)

;; Ensures principal is not a contract address
(define-private (is-user-principal (address principal))
    (not (is-eq address (as-contract tx-sender)))
)

;; Confirms license tier is within supported options
(define-private (is-supported-license-tier (tier uint))
    (or 
        (is-eq tier license-tier-personal)
        (is-eq tier license-tier-commercial)
        (is-eq tier license-tier-exclusive)
        (is-eq tier license-tier-unlimited)
    )
)

;; Validates rating is within 1-5 star range
(define-private (is-acceptable-rating (stars uint))
    (and (>= stars u1) (<= stars u5))
)

;; Retrieves the appropriate price based on selected license tier
(define-private (fetch-tier-pricing (screenplay-id uint) (tier uint))
    (match (map-get? screenplay-registry screenplay-id)
        screenplay-info
        (if (is-eq tier license-tier-personal)
            (ok (get personal-tier-cost screenplay-info))
            (if (is-eq tier license-tier-commercial)
                (ok (get commercial-tier-cost screenplay-info))
                (if (or (is-eq tier license-tier-exclusive) 
                        (is-eq tier license-tier-unlimited))
                    (ok (get exclusive-tier-cost screenplay-info))
                    ERR-INVALID-LICENSE-TYPE
                )
            )
        )
        ERR-SCRIPT-NOT-FOUND
    )
)

;; Computes platform commission from transaction amount
(define-private (compute-platform-commission (total-amount uint))
    (/ (* total-amount platform-fee-percentage) u10000)
)

;; Calculates net payment to screenplay creator after fees
(define-private (compute-creator-net-payment (total-amount uint))
    (- total-amount (compute-platform-commission total-amount))
)

;; Updates creator's revenue tracking after successful sale
(define-private (credit-creator-account (creator principal) (payment-amount uint))
    (let ((existing-records (default-to {lifetime-revenue: u0, pending-withdrawal: u0, cumulative-withdrawals: u0}
                                      (map-get? creator-revenue-ledger creator))))
        (map-set creator-revenue-ledger creator
            {
                lifetime-revenue: (+ (get lifetime-revenue existing-records) payment-amount),
                pending-withdrawal: (+ (get pending-withdrawal existing-records) payment-amount),
                cumulative-withdrawals: (get cumulative-withdrawals existing-records)
            }
        )
    )
)

;; Registers a new screenplay on the marketplace
;; Creator sets pricing for different license tiers and royalty preferences
(define-public (register-screenplay 
    (screenplay-title (string-utf8 100))
    (synopsis (string-utf8 500))
    (category (string-utf8 50))
    (content-hash (string-ascii 64))
    (personal-tier-cost uint)
    (commercial-tier-cost uint)
    (exclusive-tier-cost uint)
    (creator-royalty-bps uint))
    (let ((new-screenplay-id (var-get script-id-counter)))
        ;; Validate all text inputs contain proper content
        (asserts! (has-valid-string-content screenplay-title) ERR-INVALID-INPUT)
        (asserts! (has-valid-string-content synopsis) ERR-INVALID-INPUT)
        (asserts! (has-valid-string-content category) ERR-INVALID-INPUT)
        (asserts! (is-valid-content-hash content-hash) ERR-INVALID-INPUT)
        
        ;; Ensure all pricing tiers are set to positive values
        (asserts! (> personal-tier-cost u0) ERR-INVALID-PRICE)
        (asserts! (> commercial-tier-cost u0) ERR-INVALID-PRICE)
        (asserts! (> exclusive-tier-cost u0) ERR-INVALID-PRICE)
        (asserts! (<= creator-royalty-bps maximum-royalty-percentage) ERR-INVALID-ROYALTY-RATE)
        (asserts! (is-none (map-get? screenplay-registry new-screenplay-id)) ERR-SCRIPT-ALREADY-EXISTS)
        
        ;; Store screenplay details in registry
        (map-set screenplay-registry new-screenplay-id
            {
                creator: tx-sender,
                screenplay-title: screenplay-title,
                synopsis: synopsis,
                category: category,
                content-hash: content-hash,
                personal-tier-cost: personal-tier-cost,
                commercial-tier-cost: commercial-tier-cost,
                exclusive-tier-cost: exclusive-tier-cost,
                creator-royalty-bps: creator-royalty-bps,
                available-for-purchase: true,
                listing-timestamp: block-height,
                purchase-count: u0
            }
        )
        
        ;; Increment counter for next screenplay
        (var-set script-id-counter (+ new-screenplay-id u1))
        (ok new-screenplay-id)
    )
)

;; Acquires a license for a screenplay with automatic payment distribution
;; Handles fee splitting between creator and platform treasury
(define-public (acquire-screenplay-license (screenplay-id uint) (tier uint))
    (let (
        (screenplay-info (unwrap! (map-get? screenplay-registry screenplay-id) ERR-SCRIPT-NOT-FOUND))
        (license-cost (unwrap! (fetch-tier-pricing screenplay-id tier) ERR-INVALID-LICENSE-TYPE))
        (platform-commission (compute-platform-commission license-cost))
        (creator-payment (compute-creator-net-payment license-cost))
        (ownership-key {screenplay-id: screenplay-id, licensee: tx-sender, tier: tier})
    )
        ;; Verify screenplay is available and license tier is valid
        (asserts! (get available-for-purchase screenplay-info) ERR-SCRIPT-NOT-ACTIVE)
        (asserts! (is-supported-license-tier tier) ERR-INVALID-LICENSE-TYPE)
        (asserts! (is-none (map-get? license-ownership-records ownership-key)) ERR-ALREADY-PURCHASED)
        
        ;; Execute payment from buyer to contract
        (unwrap! (stx-transfer? license-cost tx-sender (as-contract tx-sender)) ERR-TRANSFER-FAILED)
        
        ;; Distribute creator's share of payment
        (unwrap! (as-contract (stx-transfer? creator-payment tx-sender (get creator screenplay-info))) ERR-TRANSFER-FAILED)
        
        ;; Send platform fee to treasury
        (unwrap! (as-contract (stx-transfer? platform-commission tx-sender (var-get platform-revenue-address))) ERR-TRANSFER-FAILED)
        
        ;; Create license record with expiration for non-exclusive tiers
        (map-set license-ownership-records ownership-key
            {
                acquired-at-block: block-height,
                valid-until-block: (if (or (is-eq tier license-tier-exclusive) 
                                   (is-eq tier license-tier-unlimited))
                               none
                               (some (+ block-height (* u365 seconds-in-day)))), ;; one year validity
                currently-active: true,
                payment-amount: license-cost
            }
        )
        
        ;; Update screenplay's total purchase counter
        (map-set screenplay-registry screenplay-id
            (merge screenplay-info {purchase-count: (+ (get purchase-count screenplay-info) u1)})
        )
        
        ;; Record creator earnings
        (credit-creator-account (get creator screenplay-info) creator-payment)
        
        (ok true)
    )
)

;; Allows creators to withdraw accumulated earnings
;; Transfers pending balance and updates withdrawal history
(define-public (withdraw-creator-earnings)
    (let ((revenue-info (unwrap! (map-get? creator-revenue-ledger tx-sender) ERR-UNAUTHORIZED-ACCESS)))
        (asserts! (> (get pending-withdrawal revenue-info) u0) ERR-INSUFFICIENT-PAYMENT)
        
        ;; Transfer pending balance to creator
        (unwrap! (as-contract (stx-transfer? (get pending-withdrawal revenue-info) tx-sender tx-sender)) ERR-TRANSFER-FAILED)
        
        ;; Update ledger to reflect withdrawal
        (map-set creator-revenue-ledger tx-sender
            {
                lifetime-revenue: (get lifetime-revenue revenue-info),
                pending-withdrawal: u0,
                cumulative-withdrawals: (+ (get cumulative-withdrawals revenue-info) (get pending-withdrawal revenue-info))
            }
        )
        
        (ok (get pending-withdrawal revenue-info))
    )
)

;; Toggles screenplay availability status
;; Only the original creator can modify availability
(define-public (toggle-screenplay-availability (screenplay-id uint) (available-for-purchase bool))
    (let ((screenplay-info (unwrap! (map-get? screenplay-registry screenplay-id) ERR-SCRIPT-NOT-FOUND)))
        (asserts! (is-eq tx-sender (get creator screenplay-info)) ERR-UNAUTHORIZED-ACCESS)
        
        ;; Update availability status
        (map-set screenplay-registry screenplay-id
            (merge screenplay-info {available-for-purchase: available-for-purchase})
        )
        
        (ok true)
    )
)

;; Submits a review and rating for a screenplay
;; Only licensees can leave reviews to prevent spam
(define-public (submit-screenplay-review (screenplay-id uint) (star-rating uint) (written-feedback (string-utf8 300)))
    (let (
        (screenplay-info (unwrap! (map-get? screenplay-registry screenplay-id) ERR-SCRIPT-NOT-FOUND))
        (feedback-key {screenplay-id: screenplay-id, critic: tx-sender})
        (owns-license (is-some (map-get? license-ownership-records {screenplay-id: screenplay-id, licensee: tx-sender, tier: license-tier-personal})))
    )
        ;; Verify screenplay is active and reviewer has license
        (asserts! (get available-for-purchase screenplay-info) ERR-SCRIPT-NOT-ACTIVE)
        (asserts! (is-acceptable-rating star-rating) ERR-INVALID-RATING)
        (asserts! (has-valid-string-content written-feedback) ERR-INVALID-INPUT)
        (asserts! owns-license ERR-UNAUTHORIZED-ACCESS)
        
        ;; Store review in feedback registry
        (map-set screenplay-feedback feedback-key
            {
                star-rating: star-rating,
                written-feedback: written-feedback,
                submitted-at-block: block-height
            }
        )
        
        (ok true)
    )
)

;; Updates the platform treasury address
;; Restricted to contract deployer only
(define-public (configure-revenue-address (new-treasury-address principal))
    (begin
        (asserts! (is-eq tx-sender contract-deployer) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-user-principal new-treasury-address) ERR-INVALID-INPUT)
        (var-set platform-revenue-address new-treasury-address)
        (ok true)
    )
)

;; Retrieves complete screenplay information
(define-read-only (fetch-screenplay-details (screenplay-id uint))
    (map-get? screenplay-registry screenplay-id)
)

;; Checks license validity including expiration status
(define-read-only (fetch-license-details (screenplay-id uint) (licensee principal) (tier uint))
    (match (map-get? license-ownership-records {screenplay-id: screenplay-id, licensee: licensee, tier: tier})
        license-info
        (let ((has-expired (match (get valid-until-block license-info)
                            expiration-block (> block-height expiration-block)
                            false)))
            (some {
                is-valid: (and (get currently-active license-info) (not has-expired)),
                acquired-at-block: (get acquired-at-block license-info),
                valid-until-block: (get valid-until-block license-info),
                payment-amount: (get payment-amount license-info)
            })
        )
        none
    )
)

;; Returns creator's financial summary
(define-read-only (fetch-creator-revenue (creator-address principal))
    (map-get? creator-revenue-ledger creator-address)
)

;; Retrieves specific review for a screenplay
(define-read-only (fetch-screenplay-feedback (screenplay-id uint) (critic principal))
    (map-get? screenplay-feedback {screenplay-id: screenplay-id, critic: critic})
)

;; Quick verification of license validity
(define-read-only (confirm-license-validity (screenplay-id uint) (licensee principal) (tier uint))
    (match (fetch-license-details screenplay-id licensee tier)
        license-details (get is-valid license-details)
        false
    )
)

;; Returns the next available screenplay identifier
(define-read-only (fetch-next-screenplay-id)
    (var-get script-id-counter)
)

;; Returns current platform treasury address
(define-read-only (fetch-treasury-address)
    (var-get platform-revenue-address)
)