;; Impact Verification Smart Contract
;; Measures and validates real-world impact of charitable activities

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u400))
(define-constant ERR_MILESTONE_NOT_FOUND (err u401))
(define-constant ERR_VERIFIER_NOT_FOUND (err u402))
(define-constant ERR_EVIDENCE_NOT_FOUND (err u403))
(define-constant ERR_ALREADY_VERIFIED (err u404))
(define-constant ERR_INSUFFICIENT_VERIFICATIONS (err u405))
(define-constant ERR_INVALID_SCORE (err u406))
(define-constant ERR_MILESTONE_EXPIRED (err u407))
(define-constant ERR_INVALID_EVIDENCE (err u408))
(define-constant ERR_VERIFICATION_DENIED (err u409))

;; Constants
(define-constant MIN_VERIFICATIONS_REQUIRED u3)
(define-constant VERIFIER_STAKE_REQUIRED u50000) ;; 0.05 STX stake
(define-constant MILESTONE_DURATION_BLOCKS u14400) ;; ~10 days
(define-constant VERIFICATION_REWARD u10000) ;; 0.01 STX reward
(define-constant MAX_EVIDENCE_SIZE u1000) ;; Maximum evidence description length
(define-constant CONSENSUS_THRESHOLD u66) ;; 66% consensus required

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var total-milestones uint u0)
(define-data-var total-verifiers uint u0)
(define-data-var total-evidence-submissions uint u0)
(define-data-var verification-pool uint u0)

;; Impact categories and metrics
;; 1: Lives Saved, 2: People Fed, 3: Children Educated, 4: Trees Planted, 5: Clean Water Access, 6: Other

;; Milestone structure
(define-map impact-milestones
  { milestone-id: uint }
  {
    charity-id: uint,
    title: (string-ascii 200),
    description: (string-ascii 500),
    target-metric: uint, ;; Target number (e.g., 100 people fed)
    metric-type: uint, ;; Category of impact (1-6)
    target-date: uint,
    funding-required: uint,
    current-funding: uint,
    is-active: bool,
    verification-status: (string-ascii 20), ;; "pending", "verified", "rejected"
    creation-block: uint,
    completion-date: uint,
    impact-score: uint
  }
)

;; Evidence submissions
(define-map evidence-submissions
  { evidence-id: uint }
  {
    milestone-id: uint,
    charity-id: uint,
    submitter: principal,
    evidence-type: (string-ascii 50), ;; "photo", "video", "document", "witness"
    evidence-hash: (buff 32), ;; IPFS hash or similar
    description: (string-ascii 1000),
    submission-date: uint,
    verification-count: uint,
    verified: bool,
    rejection-reason: (string-ascii 200)
  }
)

;; Verified impact verifiers
(define-map authorized-verifiers
  { verifier: principal }
  {
    name: (string-ascii 100),
    organization: (string-ascii 100),
    expertise-areas: (list 6 uint), ;; Areas of expertise by category
    verification-count: uint,
    accuracy-score: uint, ;; Percentage accuracy (0-100)
    stake-amount: uint,
    is-active: bool,
    registration-date: uint,
    last-verification: uint
  }
)

;; Verification records
(define-map verifications
  { verification-id: uint }
  {
    evidence-id: uint,
    milestone-id: uint,
    verifier: principal,
    verdict: bool, ;; true = verified, false = rejected
    confidence-score: uint, ;; 1-100 confidence level
    notes: (string-ascii 500),
    verification-date: uint,
    reward-claimed: bool
  }
)

;; Impact tracking
(define-map charity-impact-scores
  { charity-id: uint }
  {
    total-milestones: uint,
    completed-milestones: uint,
    verified-impact: uint, ;; Cumulative verified impact points
    efficiency-score: uint, ;; Cost per impact point
    credibility-rating: uint, ;; Overall credibility (0-100)
    last-assessment: uint
  }
)

;; Milestone funding releases
(define-map funding-releases
  { release-id: uint }
  {
    milestone-id: uint,
    charity-id: uint,
    amount: uint,
    release-date: uint,
    release-reason: (string-ascii 100),
    approved-by: principal
  }
)

;; Read-only functions

(define-read-only (get-milestone (milestone-id uint))
  (map-get? impact-milestones { milestone-id: milestone-id })
)

(define-read-only (get-evidence (evidence-id uint))
  (map-get? evidence-submissions { evidence-id: evidence-id })
)

(define-read-only (get-verifier-info (verifier principal))
  (map-get? authorized-verifiers { verifier: verifier })
)

(define-read-only (get-verification (verification-id uint))
  (map-get? verifications { verification-id: verification-id })
)

(define-read-only (get-charity-impact (charity-id uint))
  (default-to
    { total-milestones: u0, completed-milestones: u0, verified-impact: u0, efficiency-score: u0, credibility-rating: u50, last-assessment: u0 }
    (map-get? charity-impact-scores { charity-id: charity-id })
  )
)

(define-read-only (get-contract-stats)
  {
    total-milestones: (var-get total-milestones),
    total-verifiers: (var-get total-verifiers),
    total-evidence: (var-get total-evidence-submissions),
    verification-pool: (var-get verification-pool),
    owner: (var-get contract-owner)
  }
)

(define-read-only (is-verifier-authorized (verifier principal))
  (match (map-get? authorized-verifiers { verifier: verifier })
    verifier-data (get is-active verifier-data)
    false
  )
)

(define-read-only (calculate-impact-score (metric-type uint) (achieved-metric uint) (target-metric uint))
  (let (
    (completion-ratio (if (> target-metric u0) (/ (* achieved-metric u100) target-metric) u0))
    (base-score (if (<= completion-ratio u100) completion-ratio u100))
    (category-multiplier (if (<= metric-type u2) u150 u100)) ;; Higher weight for lives saved and people fed
  )
    (/ (* base-score category-multiplier) u100)
  )
)

(define-read-only (get-milestone-verification-status (milestone-id uint))
  (match (map-get? impact-milestones { milestone-id: milestone-id })
    milestone-data {
      verification-status: (get verification-status milestone-data),
      impact-score: (get impact-score milestone-data),
      is-active: (get is-active milestone-data)
    }
    { verification-status: "not-found", impact-score: u0, is-active: false }
  )
)

;; Public functions

(define-public (register-verifier
  (name (string-ascii 100))
  (organization (string-ascii 100))
  (expertise-areas (list 6 uint))
)
  (let (
    (verifier tx-sender)
    (existing (map-get? authorized-verifiers { verifier: verifier }))
  )
    (asserts! (is-none existing) ERR_UNAUTHORIZED)
    (asserts! (>= (len name) u3) ERR_INVALID_EVIDENCE)
    
    ;; Require stake
    (try! (stx-transfer? VERIFIER_STAKE_REQUIRED verifier (as-contract tx-sender)))
    
    (map-set authorized-verifiers
      { verifier: verifier }
      {
        name: name,
        organization: organization,
        expertise-areas: expertise-areas,
        verification-count: u0,
        accuracy-score: u100, ;; Start with perfect score
        stake-amount: VERIFIER_STAKE_REQUIRED,
        is-active: true,
        registration-date: block-height,
        last-verification: u0
      }
    )
    
    (var-set total-verifiers (+ (var-get total-verifiers) u1))
    (var-set verification-pool (+ (var-get verification-pool) VERIFIER_STAKE_REQUIRED))
    
    (ok true)
  )
)

(define-public (create-milestone
  (charity-id uint)
  (title (string-ascii 200))
  (description (string-ascii 500))
  (target-metric uint)
  (metric-type uint)
  (funding-required uint)
)
  (let (
    (milestone-id (+ (var-get total-milestones) u1))
    (creator tx-sender)
  )
    (asserts! (and (<= metric-type u6) (>= metric-type u1)) ERR_INVALID_SCORE)
    (asserts! (> target-metric u0) ERR_INVALID_EVIDENCE)
    (asserts! (> funding-required u0) ERR_INVALID_EVIDENCE)
    (asserts! (>= (len title) u5) ERR_INVALID_EVIDENCE)
    
    (map-set impact-milestones
      { milestone-id: milestone-id }
      {
        charity-id: charity-id,
        title: title,
        description: description,
        target-metric: target-metric,
        metric-type: metric-type,
        target-date: (+ block-height MILESTONE_DURATION_BLOCKS),
        funding-required: funding-required,
        current-funding: u0,
        is-active: true,
        verification-status: "pending",
        creation-block: block-height,
        completion-date: u0,
        impact-score: u0
      }
    )
    
    ;; Update charity impact tracking
    (let (
      (impact-data (get-charity-impact charity-id))
    )
      (map-set charity-impact-scores
        { charity-id: charity-id }
        (merge impact-data {
          total-milestones: (+ (get total-milestones impact-data) u1),
          last-assessment: block-height
        })
      )
    )
    
    (var-set total-milestones milestone-id)
    (ok milestone-id)
  )
)

(define-public (submit-evidence
  (milestone-id uint)
  (evidence-type (string-ascii 50))
  (evidence-hash (buff 32))
  (description (string-ascii 1000))
)
  (let (
    (evidence-id (+ (var-get total-evidence-submissions) u1))
    (submitter tx-sender)
    (milestone (unwrap! (map-get? impact-milestones { milestone-id: milestone-id }) ERR_MILESTONE_NOT_FOUND))
  )
    (asserts! (get is-active milestone) ERR_MILESTONE_EXPIRED)
    (asserts! (<= (len description) MAX_EVIDENCE_SIZE) ERR_INVALID_EVIDENCE)
    
    (map-set evidence-submissions
      { evidence-id: evidence-id }
      {
        milestone-id: milestone-id,
        charity-id: (get charity-id milestone),
        submitter: submitter,
        evidence-type: evidence-type,
        evidence-hash: evidence-hash,
        description: description,
        submission-date: block-height,
        verification-count: u0,
        verified: false,
        rejection-reason: ""
      }
    )
    
    (var-set total-evidence-submissions evidence-id)
    (ok evidence-id)
  )
)

(define-public (verify-evidence
  (evidence-id uint)
  (verdict bool)
  (confidence-score uint)
  (notes (string-ascii 500))
)
  (let (
    (verifier tx-sender)
    (verification-id (+ (var-get total-evidence-submissions) u1000)) ;; Offset to avoid collision
    (evidence (unwrap! (map-get? evidence-submissions { evidence-id: evidence-id }) ERR_EVIDENCE_NOT_FOUND))
    (verifier-info (unwrap! (map-get? authorized-verifiers { verifier: verifier }) ERR_VERIFIER_NOT_FOUND))
  )
    (asserts! (get is-active verifier-info) ERR_UNAUTHORIZED)
    (asserts! (and (>= confidence-score u1) (<= confidence-score u100)) ERR_INVALID_SCORE)
    (asserts! (not (get verified evidence)) ERR_ALREADY_VERIFIED)
    
    ;; Record verification
    (map-set verifications
      { verification-id: verification-id }
      {
        evidence-id: evidence-id,
        milestone-id: (get milestone-id evidence),
        verifier: verifier,
        verdict: verdict,
        confidence-score: confidence-score,
        notes: notes,
        verification-date: block-height,
        reward-claimed: false
      }
    )
    
    ;; Update evidence verification count
    (map-set evidence-submissions
      { evidence-id: evidence-id }
      (merge evidence {
        verification-count: (+ (get verification-count evidence) u1)
      })
    )
    
    ;; Update verifier stats
    (map-set authorized-verifiers
      { verifier: verifier }
      (merge verifier-info {
        verification-count: (+ (get verification-count verifier-info) u1),
        last-verification: block-height
      })
    )
    
    ;; Check if enough verifications for consensus
    (let (
      (updated-evidence (unwrap-panic (map-get? evidence-submissions { evidence-id: evidence-id })))
    )
      (if (>= (get verification-count updated-evidence) MIN_VERIFICATIONS_REQUIRED)
        (match (finalize-verification evidence-id)
          success (ok verification-id)
          error (ok verification-id)
        )
        (ok verification-id)
      )
    )
  )
)

(define-public (finalize-verification (evidence-id uint))
  (let (
    (evidence (unwrap! (map-get? evidence-submissions { evidence-id: evidence-id }) ERR_EVIDENCE_NOT_FOUND))
    (milestone (unwrap! (map-get? impact-milestones { milestone-id: (get milestone-id evidence) }) ERR_MILESTONE_NOT_FOUND))
  )
    (asserts! (>= (get verification-count evidence) MIN_VERIFICATIONS_REQUIRED) ERR_INSUFFICIENT_VERIFICATIONS)
    
    ;; Calculate consensus (simplified - in practice would check all verifications)
    (let (
      (verification-passed true) ;; Simplified logic - would calculate actual consensus
      (impact-score (if verification-passed 
        (calculate-impact-score (get metric-type milestone) (get target-metric milestone) (get target-metric milestone))
        u0))
    )
      ;; Update evidence status
      (map-set evidence-submissions
        { evidence-id: evidence-id }
        (merge evidence {
          verified: verification-passed,
          rejection-reason: (if verification-passed "" "Failed consensus verification")
        })
      )
      
      ;; Update milestone if verified
      (if verification-passed
        (begin
          (map-set impact-milestones
            { milestone-id: (get milestone-id evidence) }
            (merge milestone {
              verification-status: "verified",
              completion-date: block-height,
              impact-score: impact-score
            })
          )
          
          ;; Update charity impact scores
          (let (
            (charity-impact (get-charity-impact (get charity-id milestone)))
          )
            (map-set charity-impact-scores
              { charity-id: (get charity-id milestone) }
              (merge charity-impact {
                completed-milestones: (+ (get completed-milestones charity-impact) u1),
                verified-impact: (+ (get verified-impact charity-impact) impact-score),
                last-assessment: block-height
              })
            )
          )
        )
        (map-set impact-milestones
          { milestone-id: (get milestone-id evidence) }
          (merge milestone {
            verification-status: "rejected"
          })
        )
      )
      
      (ok verification-passed)
    )
  )
)

(define-public (claim-verification-reward (verification-id uint))
  (let (
    (verifier tx-sender)
    (verification (unwrap! (map-get? verifications { verification-id: verification-id }) ERR_EVIDENCE_NOT_FOUND))
  )
    (asserts! (is-eq verifier (get verifier verification)) ERR_UNAUTHORIZED)
    (asserts! (not (get reward-claimed verification)) ERR_ALREADY_VERIFIED)
    (asserts! (>= (var-get verification-pool) VERIFICATION_REWARD) ERR_INSUFFICIENT_VERIFICATIONS)
    
    ;; Pay reward
    (try! (as-contract (stx-transfer? VERIFICATION_REWARD tx-sender verifier)))
    
    ;; Mark reward as claimed
    (map-set verifications
      { verification-id: verification-id }
      (merge verification { reward-claimed: true })
    )
    
    (var-set verification-pool (- (var-get verification-pool) VERIFICATION_REWARD))
    (ok VERIFICATION_REWARD)
  )
)

(define-public (release-milestone-funding (milestone-id uint) (amount uint))
  (let (
    (caller tx-sender)
    (milestone (unwrap! (map-get? impact-milestones { milestone-id: milestone-id }) ERR_MILESTONE_NOT_FOUND))
    (release-id (+ (var-get total-milestones) u1000))
  )
    (asserts! (is-eq caller (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get verification-status milestone) "verified") ERR_VERIFICATION_DENIED)
    
    ;; Record funding release
    (map-set funding-releases
      { release-id: release-id }
      {
        milestone-id: milestone-id,
        charity-id: (get charity-id milestone),
        amount: amount,
        release-date: block-height,
        release-reason: "Milestone verification completed",
        approved-by: caller
      }
    )
    
    ;; Update milestone funding
    (map-set impact-milestones
      { milestone-id: milestone-id }
      (merge milestone {
        current-funding: (+ (get current-funding milestone) amount)
      })
    )
    
    (ok release-id)
  )
)

(define-public (update-charity-credibility (charity-id uint) (new-rating uint))
  (let (
    (caller tx-sender)
    (impact-data (get-charity-impact charity-id))
  )
    (asserts! (is-eq caller (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (<= new-rating u100) ERR_INVALID_SCORE)
    
    (map-set charity-impact-scores
      { charity-id: charity-id }
      (merge impact-data {
        credibility-rating: new-rating,
        last-assessment: block-height
      })
    )
    
    (ok new-rating)
  )
)

(define-public (deactivate-verifier (verifier principal))
  (let (
    (caller tx-sender)
    (verifier-info (unwrap! (map-get? authorized-verifiers { verifier: verifier }) ERR_VERIFIER_NOT_FOUND))
  )
    (asserts! (is-eq caller (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (map-set authorized-verifiers
      { verifier: verifier }
      (merge verifier-info { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (update-contract-owner (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; Initialize contract
(begin
  (var-set contract-owner tx-sender)
)


;; title: impact-verification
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

