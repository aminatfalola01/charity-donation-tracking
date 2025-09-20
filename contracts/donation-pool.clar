;; Donation Pool Smart Contract
;; Manages donation collection, distribution, and transparent fund allocation for charities

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_INVALID_DONATION (err u301))
(define-constant ERR_CHARITY_NOT_FOUND (err u302))
(define-constant ERR_INSUFFICIENT_FUNDS (err u303))
(define-constant ERR_CHARITY_INACTIVE (err u304))
(define-constant ERR_INVALID_ALLOCATION (err u305))
(define-constant ERR_DONATION_NOT_FOUND (err u306))
(define-constant ERR_ALREADY_EXISTS (err u307))
(define-constant ERR_INVALID_PERCENTAGE (err u308))
(define-constant ERR_WITHDRAWAL_DENIED (err u309))

;; Constants
(define-constant MIN_DONATION u10000) ;; 0.01 STX minimum donation
(define-constant MAX_DONATION u1000000000) ;; 1000 STX maximum donation
(define-constant PLATFORM_FEE_RATE u5) ;; 5% platform fee
(define-constant CHARITY_VERIFICATION_DEPOSIT u100000) ;; 0.1 STX registration deposit
(define-constant DONATION_EXPIRY_BLOCKS u144000) ;; ~100 days
(define-constant MAX_ALLOCATIONS_PER_DONATION u10)

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var total-donations uint u0)
(define-data-var total-charities uint u0)
(define-data-var platform-balance uint u0)
(define-data-var total-distributed uint u0)

;; Charity categories
;; 1: Education, 2: Healthcare, 3: Poverty, 4: Environment, 5: Disaster Relief, 6: Other

;; Charity registration structure
(define-map registered-charities
  { charity-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    category: uint,
    wallet-address: principal,
    is-active: bool,
    verification-status: (string-ascii 20), ;; "pending", "verified", "rejected"
    total-received: uint,
    total-donors: uint,
    registration-block: uint,
    last-activity: uint,
    impact-score: uint
  }
)

;; Donation records
(define-map donations
  { donation-id: uint }
  {
    donor: principal,
    amount: uint,
    charity-id: uint,
    donation-type: (string-ascii 20), ;; "direct", "pooled", "recurring"
    message: (string-ascii 200),
    timestamp: uint,
    tax-deductible: bool,
    anonymous: bool,
    processed: bool
  }
)

;; Donor tracking
(define-map donor-profiles
  { donor: principal }
  {
    total-donated: uint,
    donation-count: uint,
    favorite-categories: (list 6 uint),
    last-donation: uint,
    tax-receipts-requested: bool,
    anonymity-preference: bool
  }
)

;; Fund allocation rules
(define-map allocation-rules
  { rule-id: uint }
  {
    rule-name: (string-ascii 50),
    category-weights: (list 6 uint), ;; Weights for each category
    min-charity-score: uint,
    max-allocation-per-charity: uint,
    is-active: bool,
    created-by: principal
  }
)

;; Charity fund balances
(define-map charity-balances
  { charity-id: uint }
  {
    available-balance: uint,
    pending-balance: uint,
    total-withdrawn: uint,
    last-withdrawal: uint
  }
)

;; Donation receipts
(define-map tax-receipts
  { receipt-id: uint }
  {
    donation-id: uint,
    donor: principal,
    charity-id: uint,
    amount: uint,
    issue-date: uint,
    tax-year: uint,
    receipt-hash: (buff 32)
  }
)

;; Read-only functions

(define-read-only (get-charity-info (charity-id uint))
  (map-get? registered-charities { charity-id: charity-id })
)

(define-read-only (get-donation (donation-id uint))
  (map-get? donations { donation-id: donation-id })
)

(define-read-only (get-donor-profile (donor principal))
  (default-to
    { total-donated: u0, donation-count: u0, favorite-categories: (list), last-donation: u0, tax-receipts-requested: false, anonymity-preference: false }
    (map-get? donor-profiles { donor: donor })
  )
)

(define-read-only (get-charity-balance (charity-id uint))
  (default-to
    { available-balance: u0, pending-balance: u0, total-withdrawn: u0, last-withdrawal: u0 }
    (map-get? charity-balances { charity-id: charity-id })
  )
)

(define-read-only (get-platform-stats)
  {
    total-donations: (var-get total-donations),
    total-charities: (var-get total-charities),
    platform-balance: (var-get platform-balance),
    total-distributed: (var-get total-distributed),
    owner: (var-get contract-owner)
  }
)

(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM_FEE_RATE) u100)
)

(define-read-only (calculate-net-donation (amount uint))
  (- amount (calculate-platform-fee amount))
)

(define-read-only (is-charity-active (charity-id uint))
  (match (map-get? registered-charities { charity-id: charity-id })
    charity-data (and
      (get is-active charity-data)
      (is-eq (get verification-status charity-data) "verified")
    )
    false
  )
)

(define-read-only (get-charity-impact-score (charity-id uint))
  (match (map-get? registered-charities { charity-id: charity-id })
    charity-data (get impact-score charity-data)
    u0
  )
)

;; Public functions

(define-public (register-charity
  (name (string-ascii 100))
  (description (string-ascii 500))
  (category uint)
  (wallet-address principal)
)
  (let (
    (charity-id (+ (var-get total-charities) u1))
    (caller tx-sender)
  )
    (asserts! (and (<= category u6) (>= category u1)) ERR_INVALID_ALLOCATION)
    (asserts! (>= (len name) u3) ERR_INVALID_DONATION)
    
    ;; Require verification deposit
    (try! (stx-transfer? CHARITY_VERIFICATION_DEPOSIT caller (as-contract tx-sender)))
    
    ;; Register charity
    (map-set registered-charities
      { charity-id: charity-id }
      {
        name: name,
        description: description,
        category: category,
        wallet-address: wallet-address,
        is-active: false, ;; Inactive until verified
        verification-status: "pending",
        total-received: u0,
        total-donors: u0,
        registration-block: block-height,
        last-activity: block-height,
        impact-score: u50 ;; Default score
      }
    )
    
    ;; Initialize charity balance
    (map-set charity-balances
      { charity-id: charity-id }
      {
        available-balance: u0,
        pending-balance: u0,
        total-withdrawn: u0,
        last-withdrawal: u0
      }
    )
    
    (var-set total-charities charity-id)
    (var-set platform-balance (+ (var-get platform-balance) CHARITY_VERIFICATION_DEPOSIT))
    
    (ok charity-id)
  )
)

(define-public (donate-to-charity
  (charity-id uint)
  (amount uint)
  (message (string-ascii 200))
  (anonymous bool)
)
  (let (
    (donor tx-sender)
    (donation-id (+ (var-get total-donations) u1))
    (platform-fee (calculate-platform-fee amount))
    (net-amount (calculate-net-donation amount))
    (charity (unwrap! (map-get? registered-charities { charity-id: charity-id }) ERR_CHARITY_NOT_FOUND))
  )
    (asserts! (>= amount MIN_DONATION) ERR_INVALID_DONATION)
    (asserts! (<= amount MAX_DONATION) ERR_INVALID_DONATION)
    (asserts! (is-charity-active charity-id) ERR_CHARITY_INACTIVE)
    
    ;; Transfer donation to contract
    (try! (stx-transfer? amount donor (as-contract tx-sender)))
    
    ;; Record donation
    (map-set donations
      { donation-id: donation-id }
      {
        donor: donor,
        amount: amount,
        charity-id: charity-id,
        donation-type: "direct",
        message: message,
        timestamp: block-height,
        tax-deductible: true,
        anonymous: anonymous,
        processed: false
      }
    )
    
    ;; Update charity balance
    (let (
      (current-balance (get-charity-balance charity-id))
    )
      (map-set charity-balances
        { charity-id: charity-id }
        (merge current-balance {
          available-balance: (+ (get available-balance current-balance) net-amount)
        })
      )
    )
    
    ;; Update charity stats
    (map-set registered-charities
      { charity-id: charity-id }
      (merge charity {
        total-received: (+ (get total-received charity) net-amount),
        total-donors: (+ (get total-donors charity) u1),
        last-activity: block-height
      })
    )
    
    ;; Update donor profile
    (let (
      (donor-data (get-donor-profile donor))
    )
      (map-set donor-profiles
        { donor: donor }
        (merge donor-data {
          total-donated: (+ (get total-donated donor-data) amount),
          donation-count: (+ (get donation-count donor-data) u1),
          last-donation: block-height
        })
      )
    )
    
    ;; Update platform stats
    (var-set total-donations donation-id)
    (var-set platform-balance (+ (var-get platform-balance) platform-fee))
    
    (ok donation-id)
  )
)

(define-public (withdraw-charity-funds (charity-id uint) (amount uint))
  (let (
    (caller tx-sender)
    (charity (unwrap! (map-get? registered-charities { charity-id: charity-id }) ERR_CHARITY_NOT_FOUND))
    (balance-info (get-charity-balance charity-id))
  )
    (asserts! (is-eq caller (get wallet-address charity)) ERR_UNAUTHORIZED)
    (asserts! (is-charity-active charity-id) ERR_CHARITY_INACTIVE)
    (asserts! (>= (get available-balance balance-info) amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Transfer funds to charity
    (try! (as-contract (stx-transfer? amount tx-sender caller)))
    
    ;; Update charity balance
    (map-set charity-balances
      { charity-id: charity-id }
      (merge balance-info {
        available-balance: (- (get available-balance balance-info) amount),
        total-withdrawn: (+ (get total-withdrawn balance-info) amount),
        last-withdrawal: block-height
      })
    )
    
    ;; Update platform stats
    (var-set total-distributed (+ (var-get total-distributed) amount))
    
    (ok amount)
  )
)

(define-public (verify-charity (charity-id uint) (approved bool))
  (let (
    (caller tx-sender)
    (charity (unwrap! (map-get? registered-charities { charity-id: charity-id }) ERR_CHARITY_NOT_FOUND))
  )
    (asserts! (is-eq caller (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (map-set registered-charities
      { charity-id: charity-id }
      (merge charity {
        is-active: approved,
        verification-status: (if approved "verified" "rejected")
      })
    )
    
    (ok approved)
  )
)

(define-public (update-impact-score (charity-id uint) (new-score uint))
  (let (
    (caller tx-sender)
    (charity (unwrap! (map-get? registered-charities { charity-id: charity-id }) ERR_CHARITY_NOT_FOUND))
  )
    (asserts! (is-eq caller (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (<= new-score u100) ERR_INVALID_PERCENTAGE)
    
    (map-set registered-charities
      { charity-id: charity-id }
      (merge charity { impact-score: new-score })
    )
    
    (ok new-score)
  )
)

(define-public (generate-tax-receipt (donation-id uint))
  (let (
    (caller tx-sender)
    (donation (unwrap! (map-get? donations { donation-id: donation-id }) ERR_DONATION_NOT_FOUND))
    (receipt-id (+ (var-get total-donations) u1000)) ;; Use offset to avoid collision
  )
    (asserts! (is-eq caller (get donor donation)) ERR_UNAUTHORIZED)
    (asserts! (get tax-deductible donation) ERR_INVALID_DONATION)
    
    (map-set tax-receipts
      { receipt-id: receipt-id }
      {
        donation-id: donation-id,
        donor: caller,
        charity-id: (get charity-id donation),
        amount: (get amount donation),
        issue-date: block-height,
        tax-year: (/ block-height u52560), ;; Approximate year calculation
        receipt-hash: (keccak256 (concat (unwrap-panic (to-consensus-buff? donation-id)) (unwrap-panic (to-consensus-buff? block-height))))
      }
    )
    
    (ok receipt-id)
  )
)

(define-public (donate-to-pool (amount uint) (categories (list 6 uint)))
  (let (
    (donor tx-sender)
    (donation-id (+ (var-get total-donations) u1))
    (platform-fee (calculate-platform-fee amount))
    (net-amount (calculate-net-donation amount))
  )
    (asserts! (>= amount MIN_DONATION) ERR_INVALID_DONATION)
    (asserts! (<= amount MAX_DONATION) ERR_INVALID_DONATION)
    (asserts! (<= (len categories) u6) ERR_INVALID_ALLOCATION)
    
    ;; Transfer donation to contract
    (try! (stx-transfer? amount donor (as-contract tx-sender)))
    
    ;; Record pooled donation
    (map-set donations
      { donation-id: donation-id }
      {
        donor: donor,
        amount: amount,
        charity-id: u0, ;; 0 indicates pooled donation
        donation-type: "pooled",
        message: "Pooled donation for automatic allocation",
        timestamp: block-height,
        tax-deductible: true,
        anonymous: false,
        processed: false
      }
    )
    
    ;; Update donor profile
    (let (
      (donor-data (get-donor-profile donor))
    )
      (map-set donor-profiles
        { donor: donor }
        (merge donor-data {
          total-donated: (+ (get total-donated donor-data) amount),
          donation-count: (+ (get donation-count donor-data) u1),
          favorite-categories: categories,
          last-donation: block-height
        })
      )
    )
    
    ;; Update platform stats  
    (var-set total-donations donation-id)
    (var-set platform-balance (+ (var-get platform-balance) (+ platform-fee net-amount)))
    
    (ok donation-id)
  )
)

(define-public (withdraw-platform-fees (amount uint))
  (let (
    (caller tx-sender)
  )
    (asserts! (is-eq caller (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (>= (var-get platform-balance) amount) ERR_INSUFFICIENT_FUNDS)
    
    (try! (as-contract (stx-transfer? amount tx-sender caller)))
    (var-set platform-balance (- (var-get platform-balance) amount))
    
    (ok amount)
  )
)

(define-public (update-contract-owner (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; Emergency functions

(define-public (pause-charity (charity-id uint))
  (let (
    (caller tx-sender)
    (charity (unwrap! (map-get? registered-charities { charity-id: charity-id }) ERR_CHARITY_NOT_FOUND))
  )
    (asserts! (is-eq caller (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (map-set registered-charities
      { charity-id: charity-id }
      (merge charity { is-active: false })
    )
    
    (ok true)
  )
)

;; Initialize contract
(begin
  (var-set contract-owner tx-sender)
)


;; title: donation-pool
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

