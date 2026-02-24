;; PackTrace - Sustainable Packaging Tracking Contract
;; Tracks recycling throughput and compliance metrics across circular material flows.
;; Tokenizes packaging lifecycle events and rewards sustainable behavior.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-REGISTERED   (err u101))
(define-constant ERR-NOT-REGISTERED       (err u102))
(define-constant ERR-INVALID-AMOUNT       (err u103))
(define-constant ERR-PACKAGE-NOT-FOUND    (err u104))
(define-constant ERR-INVALID-STATUS       (err u105))
(define-constant ERR-ALREADY-PROCESSED    (err u106))
(define-constant ERR-INSUFFICIENT-BALANCE (err u107))
(define-constant ERR-INVALID-MATERIAL     (err u108))
(define-constant ERR-COMPLIANCE-PERIOD    (err u109))
(define-constant ERR-BATCH-NOT-FOUND      (err u110))
(define-constant ERR-INVALID-WEIGHT       (err u111))

;; Material type codes
(define-constant MATERIAL-PLASTIC   u1)
(define-constant MATERIAL-PAPER     u2)
(define-constant MATERIAL-GLASS     u3)
(define-constant MATERIAL-METAL     u4)
(define-constant MATERIAL-COMPOSITE u5)
(define-constant MATERIAL-BIOBASED  u6)

;; Package lifecycle status codes
(define-constant STATUS-CREATED    u1)
(define-constant STATUS-IN-USE     u2)
(define-constant STATUS-COLLECTED  u3)
(define-constant STATUS-RECYCLED   u4)
(define-constant STATUS-COMPOSTED  u5)
(define-constant STATUS-LANDFILLED u6)

;; Reward rates (in micro-tokens per gram recycled)
(define-constant REWARD-RATE-PLASTIC   u10)
(define-constant REWARD-RATE-PAPER     u8)
(define-constant REWARD-RATE-GLASS     u6)
(define-constant REWARD-RATE-METAL     u12)
(define-constant REWARD-RATE-COMPOSITE u5)
(define-constant REWARD-RATE-BIOBASED  u15)

;; Compliance window in blocks (approx. 1 year at ~10 min/block)
(define-constant COMPLIANCE-WINDOW u52560)

;; Max weight per batch in grams (1,000,000 g = 1 metric ton)
(define-constant MAX-BATCH-WEIGHT u1000000)

;; Token name constants
(define-constant TOKEN-NAME "PackTrace Recycling Token")
(define-constant TOKEN-SYMBOL "PRT")
(define-constant TOKEN-DECIMALS u6)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var total-token-supply uint u0)
(define-data-var total-packages-registered uint u0)
(define-data-var total-batches-processed uint u0)
(define-data-var total-weight-recycled-grams uint u0)
(define-data-var compliance-period-start uint u0)
(define-data-var next-package-id uint u1)
(define-data-var next-batch-id uint u1)
(define-data-var contract-paused bool false)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Producer registration
(define-map producers
  { producer: principal }
  {
    name: (string-ascii 64),
    registered-at: uint,
    total-packages-created: uint,
    total-weight-produced-grams: uint,
    compliance-score: uint,
    active: bool
  }
)

;; Recycler / collector registration
(define-map recyclers
  { recycler: principal }
  {
    name: (string-ascii 64),
    registered-at: uint,
    total-weight-processed-grams: uint,
    total-batches-submitted: uint,
    certified: bool,
    active: bool
  }
)

;; Individual package records
(define-map packages
  { package-id: uint }
  {
    producer: principal,
    material-type: uint,
    weight-grams: uint,
    description: (string-ascii 128),
    created-at: uint,
    status: uint,
    batch-id: (optional uint)
  }
)

;; Package count index per producer
(define-map producer-package-count
  { producer: principal }
  { count: uint }
)

;; Recycling batch records submitted by recyclers
(define-map recycling-batches
  { batch-id: uint }
  {
    recycler: principal,
    material-type: uint,
    total-weight-grams: uint,
    package-count: uint,
    submitted-at: uint,
    verified: bool,
    verified-by: (optional principal),
    verified-at: (optional uint),
    outcome: uint,
    reward-issued: bool
  }
)

;; Token balances for reward tokens
(define-map token-balances
  { owner: principal }
  { balance: uint }
)

;; Token allowances for delegated transfers
(define-map token-allowances
  { owner: principal, spender: principal }
  { allowance: uint }
)

;; Compliance metrics per producer per period
(define-map compliance-records
  { producer: principal, period-start: uint }
  {
    weight-produced-grams: uint,
    weight-recycled-grams: uint,
    recycling-rate-bps: uint,
    compliant: bool,
    recorded-at: uint
  }
)

;; Verifier authorization (admins who can verify batches)
(define-map authorized-verifiers
  { verifier: principal }
  { authorized: bool }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-verifier (addr principal))
  (default-to false (get authorized (map-get? authorized-verifiers { verifier: addr })))
)

(define-private (is-producer (addr principal))
  (match (map-get? producers { producer: addr })
    prod (get active prod)
    false
  )
)

(define-private (is-recycler (addr principal))
  (match (map-get? recyclers { recycler: addr })
    rec (and (get active rec) (get certified rec))
    false
  )
)

(define-private (valid-material-type (m uint))
  (or
    (is-eq m MATERIAL-PLASTIC)
    (is-eq m MATERIAL-PAPER)
    (is-eq m MATERIAL-GLASS)
    (is-eq m MATERIAL-METAL)
    (is-eq m MATERIAL-COMPOSITE)
    (is-eq m MATERIAL-BIOBASED)
  )
)

(define-private (valid-outcome-status (s uint))
  (or
    (is-eq s STATUS-RECYCLED)
    (is-eq s STATUS-COMPOSTED)
    (is-eq s STATUS-LANDFILLED)
  )
)

(define-private (reward-rate-for-material (m uint))
  (if (is-eq m MATERIAL-PLASTIC)   REWARD-RATE-PLASTIC
  (if (is-eq m MATERIAL-PAPER)     REWARD-RATE-PAPER
  (if (is-eq m MATERIAL-GLASS)     REWARD-RATE-GLASS
  (if (is-eq m MATERIAL-METAL)     REWARD-RATE-METAL
  (if (is-eq m MATERIAL-COMPOSITE) REWARD-RATE-COMPOSITE
  REWARD-RATE-BIOBASED)))))
)

(define-private (compute-reward (weight-grams uint) (material-type uint))
  (* weight-grams (reward-rate-for-material material-type))
)

;; Mint tokens to a recipient (internal)
(define-private (mint-tokens (recipient principal) (amount uint))
  (let (
    (current-balance (default-to u0 (get balance (map-get? token-balances { owner: recipient }))))
  )
    (map-set token-balances { owner: recipient } { balance: (+ current-balance amount) })
    (var-set total-token-supply (+ (var-get total-token-supply) amount))
    amount
  )
)

;; Compute recycling rate in basis points (10000 = 100%)
(define-private (compute-recycling-rate-bps (produced uint) (recycled uint))
  (if (is-eq produced u0)
    u0
    (/ (* recycled u10000) produced)
  )
)

;; Compliance threshold: recycling rate >= 70% (7000 bps)
(define-private (is-compliant (rate-bps uint))
  (>= rate-bps u7000)
)

;; Compute compliance score 0-100 based on recycling rate bps
(define-private (compute-compliance-score (rate-bps uint))
  (if (>= rate-bps u10000)
    u100
    (/ rate-bps u100)
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Add or remove a verifier
(define-public (set-verifier (verifier principal) (authorized bool))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (map-set authorized-verifiers { verifier: verifier } { authorized: authorized })
    (ok true)
  )
)

;; Pause or unpause the contract
(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; Initialize a new compliance period
(define-public (start-compliance-period)
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (var-set compliance-period-start stacks-block-height)
    (ok stacks-block-height)
  )
)

;; ============================================================
;; PRODUCER REGISTRATION
;; ============================================================

(define-public (register-producer (name (string-ascii 64)))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? producers { producer: tx-sender })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len name) u0) ERR-INVALID-AMOUNT)
    (map-set producers
      { producer: tx-sender }
      {
        name: name,
        registered-at: stacks-block-height,
        total-packages-created: u0,
        total-weight-produced-grams: u0,
        compliance-score: u0,
        active: true
      }
    )
    (map-set producer-package-count { producer: tx-sender } { count: u0 })
    (ok true)
  )
)

;; Update producer display name
(define-public (update-producer-name (name (string-ascii 64)))
  (let (
    (prod (unwrap! (map-get? producers { producer: tx-sender }) ERR-NOT-REGISTERED))
  )
    (asserts! (get active prod) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-AMOUNT)
    (map-set producers { producer: tx-sender } (merge prod { name: name }))
    (ok true)
  )
)

;; Deactivate producer account
(define-public (deactivate-producer)
  (let (
    (prod (unwrap! (map-get? producers { producer: tx-sender }) ERR-NOT-REGISTERED))
  )
    (map-set producers { producer: tx-sender } (merge prod { active: false }))
    (ok true)
  )
)

;; ============================================================
;; RECYCLER REGISTRATION
;; ============================================================

(define-public (register-recycler (name (string-ascii 64)))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? recyclers { recycler: tx-sender })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len name) u0) ERR-INVALID-AMOUNT)
    (map-set recyclers
      { recycler: tx-sender }
      {
        name: name,
        registered-at: stacks-block-height,
        total-weight-processed-grams: u0,
        total-batches-submitted: u0,
        certified: false,
        active: true
      }
    )
    (ok true)
  )
)

;; Owner or verifier certifies a recycler (enables batch submission)
(define-public (certify-recycler (recycler principal) (certified bool))
  (let (
    (rec (unwrap! (map-get? recyclers { recycler: recycler }) ERR-NOT-REGISTERED))
  )
    (asserts! (or (is-owner) (is-verifier tx-sender)) ERR-NOT-AUTHORIZED)
    (map-set recyclers { recycler: recycler } (merge rec { certified: certified }))
    (ok true)
  )
)

;; Deactivate recycler account
(define-public (deactivate-recycler)
  (let (
    (rec (unwrap! (map-get? recyclers { recycler: tx-sender }) ERR-NOT-REGISTERED))
  )
    (map-set recyclers { recycler: tx-sender } (merge rec { active: false }))
    (ok true)
  )
)

;; ============================================================
;; PACKAGE MANAGEMENT
;; ============================================================

;; Register a new packaging unit on-chain
(define-public (register-package
    (material-type uint)
    (weight-grams uint)
    (description (string-ascii 128))
  )
  (let (
    (pid (var-get next-package-id))
    (prod (unwrap! (map-get? producers { producer: tx-sender }) ERR-NOT-REGISTERED))
    (pkg-count (default-to u0 (get count (map-get? producer-package-count { producer: tx-sender }))))
  )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (get active prod) ERR-NOT-AUTHORIZED)
    (asserts! (valid-material-type material-type) ERR-INVALID-MATERIAL)
    (asserts! (and (> weight-grams u0) (<= weight-grams MAX-BATCH-WEIGHT)) ERR-INVALID-WEIGHT)

    (map-set packages
      { package-id: pid }
      {
        producer: tx-sender,
        material-type: material-type,
        weight-grams: weight-grams,
        description: description,
        created-at: stacks-block-height,
        status: STATUS-CREATED,
        batch-id: none
      }
    )

    ;; Update producer stats
    (map-set producers
      { producer: tx-sender }
      (merge prod {
        total-packages-created: (+ (get total-packages-created prod) u1),
        total-weight-produced-grams: (+ (get total-weight-produced-grams prod) weight-grams)
      })
    )

    ;; Update package count index
    (map-set producer-package-count
      { producer: tx-sender }
      { count: (+ pkg-count u1) }
    )

    (var-set next-package-id (+ pid u1))
    (var-set total-packages-registered (+ (var-get total-packages-registered) u1))
    (ok pid)
  )
)

;; Mark a package as in active use (called by producer)
(define-public (mark-package-in-use (package-id uint))
  (let (
    (pkg (unwrap! (map-get? packages { package-id: package-id }) ERR-PACKAGE-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get producer pkg)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status pkg) STATUS-CREATED) ERR-INVALID-STATUS)
    (map-set packages { package-id: package-id } (merge pkg { status: STATUS-IN-USE }))
    (ok true)
  )
)

;; Mark package as collected for recycling (called by certified recycler)
(define-public (mark-package-collected (package-id uint))
  (let (
    (pkg (unwrap! (map-get? packages { package-id: package-id }) ERR-PACKAGE-NOT-FOUND))
  )
    (asserts! (is-eq (get status pkg) STATUS-IN-USE) ERR-INVALID-STATUS)
    (asserts! (is-recycler tx-sender) ERR-NOT-AUTHORIZED)
    (map-set packages { package-id: package-id } (merge pkg { status: STATUS-COLLECTED }))
    (ok true)
  )
)

;; Associate a collected package with a recycling batch
(define-public (assign-package-to-batch (package-id uint) (batch-id uint))
  (let (
    (pkg (unwrap! (map-get? packages { package-id: package-id }) ERR-PACKAGE-NOT-FOUND))
    (batch (unwrap! (map-get? recycling-batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get recycler batch)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status pkg) STATUS-COLLECTED) ERR-INVALID-STATUS)
    (asserts! (is-none (get batch-id pkg)) ERR-ALREADY-PROCESSED)
    (map-set packages
      { package-id: package-id }
      (merge pkg { batch-id: (some batch-id) })
    )
    (ok true)
  )
)

;; ============================================================
;; RECYCLING BATCH SUBMISSION
;; ============================================================

;; Certified recycler submits a recycling batch
(define-public (submit-recycling-batch
    (material-type uint)
    (total-weight-grams uint)
    (package-count uint)
    (outcome uint)
  )
  (let (
    (bid (var-get next-batch-id))
    (rec (unwrap! (map-get? recyclers { recycler: tx-sender }) ERR-NOT-REGISTERED))
  )
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (get active rec) ERR-NOT-AUTHORIZED)
    (asserts! (get certified rec) ERR-NOT-AUTHORIZED)
    (asserts! (valid-material-type material-type) ERR-INVALID-MATERIAL)
    (asserts! (and (> total-weight-grams u0) (<= total-weight-grams MAX-BATCH-WEIGHT)) ERR-INVALID-WEIGHT)
    (asserts! (> package-count u0) ERR-INVALID-AMOUNT)
    (asserts! (valid-outcome-status outcome) ERR-INVALID-STATUS)

    (map-set recycling-batches
      { batch-id: bid }
      {
        recycler: tx-sender,
        material-type: material-type,
        total-weight-grams: total-weight-grams,
        package-count: package-count,
        submitted-at: stacks-block-height,
        verified: false,
        verified-by: none,
        verified-at: none,
        outcome: outcome,
        reward-issued: false
      }
    )

    ;; Update recycler aggregate stats
    (map-set recyclers
      { recycler: tx-sender }
      (merge rec {
        total-weight-processed-grams: (+ (get total-weight-processed-grams rec) total-weight-grams),
        total-batches-submitted: (+ (get total-batches-submitted rec) u1)
      })
    )

    (var-set next-batch-id (+ bid u1))
    (var-set total-batches-processed (+ (var-get total-batches-processed) u1))
    (ok bid)
  )
)

;; ============================================================
;; BATCH VERIFICATION AND REWARD ISSUANCE
;; ============================================================

;; Verifier approves a submitted recycling batch
(define-public (verify-batch (batch-id uint))
  (let (
    (batch (unwrap! (map-get? recycling-batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
  )
    (asserts! (or (is-owner) (is-verifier tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (not (get verified batch)) ERR-ALREADY-PROCESSED)
    (map-set recycling-batches
      { batch-id: batch-id }
      (merge batch {
        verified: true,
        verified-by: (some tx-sender),
        verified-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; Issue PRT rewards to the recycler for a verified productive batch.
;; Rewards apply only for RECYCLED or COMPOSTED outcomes, not LANDFILLED.
(define-public (issue-batch-reward (batch-id uint))
  (let (
    (batch (unwrap! (map-get? recycling-batches { batch-id: batch-id }) ERR-BATCH-NOT-FOUND))
    (recycler (get recycler batch))
    (outcome (get outcome batch))
    (weight (get total-weight-grams batch))
    (material (get material-type batch))
  )
    (asserts! (or (is-owner) (is-verifier tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (get verified batch) ERR-INVALID-STATUS)
    (asserts! (not (get reward-issued batch)) ERR-ALREADY-PROCESSED)
    (asserts! (or (is-eq outcome STATUS-RECYCLED) (is-eq outcome STATUS-COMPOSTED)) ERR-INVALID-STATUS)

    (let (
      (reward-amount (compute-reward weight material))
    )
      (mint-tokens recycler reward-amount)
      (var-set total-weight-recycled-grams (+ (var-get total-weight-recycled-grams) weight))
      (map-set recycling-batches
        { batch-id: batch-id }
        (merge batch { reward-issued: true })
      )
      (ok reward-amount)
    )
  )
)

;; ============================================================
;; COMPLIANCE REPORTING
;; ============================================================

;; Record a compliance snapshot for a producer for the current period.
;; The caller (verifier or owner) supplies the verified recycled weight.
(define-public (record-compliance
    (producer principal)
    (weight-recycled-grams uint)
  )
  (let (
    (prod (unwrap! (map-get? producers { producer: producer }) ERR-NOT-REGISTERED))
    (period-start (var-get compliance-period-start))
    (produced (get total-weight-produced-grams prod))
    (rate-bps (compute-recycling-rate-bps produced weight-recycled-grams))
    (compliant (is-compliant rate-bps))
    (score (compute-compliance-score rate-bps))
  )
    (asserts! (or (is-owner) (is-verifier tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (> period-start u0) ERR-COMPLIANCE-PERIOD)

    (map-set compliance-records
      { producer: producer, period-start: period-start }
      {
        weight-produced-grams: produced,
        weight-recycled-grams: weight-recycled-grams,
        recycling-rate-bps: rate-bps,
        compliant: compliant,
        recorded-at: stacks-block-height
      }
    )

    (map-set producers
      { producer: producer }
      (merge prod { compliance-score: score })
    )

    (ok { rate-bps: rate-bps, compliant: compliant, score: score })
  )
)

;; ============================================================
;; TOKEN TRANSFER FUNCTIONS
;; ============================================================

;; Transfer PRT tokens to another principal
(define-public (transfer-tokens (amount uint) (recipient principal))
  (let (
    (sender-balance (default-to u0 (get balance (map-get? token-balances { owner: tx-sender }))))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (not (is-eq tx-sender recipient)) ERR-INVALID-AMOUNT)
    (map-set token-balances { owner: tx-sender } { balance: (- sender-balance amount) })
    (let (
      (recipient-balance (default-to u0 (get balance (map-get? token-balances { owner: recipient }))))
    )
      (map-set token-balances { owner: recipient } { balance: (+ recipient-balance amount) })
      (ok true)
    )
  )
)

;; Approve a spender to use tokens on your behalf
(define-public (approve-tokens (spender principal) (amount uint))
  (begin
    (asserts! (not (is-eq tx-sender spender)) ERR-INVALID-AMOUNT)
    (map-set token-allowances
      { owner: tx-sender, spender: spender }
      { allowance: amount }
    )
    (ok true)
  )
)

;; Delegated transfer using an approved allowance
(define-public (transfer-from-tokens
    (amount uint)
    (owner principal)
    (recipient principal)
  )
  (let (
    (allowance (default-to u0 (get allowance (map-get? token-allowances { owner: owner, spender: tx-sender }))))
    (owner-balance (default-to u0 (get balance (map-get? token-balances { owner: owner }))))
  )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= allowance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= owner-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (not (is-eq owner recipient)) ERR-INVALID-AMOUNT)
    (map-set token-allowances
      { owner: owner, spender: tx-sender }
      { allowance: (- allowance amount) }
    )
    (map-set token-balances { owner: owner } { balance: (- owner-balance amount) })
    (let (
      (recipient-balance (default-to u0 (get balance (map-get? token-balances { owner: recipient }))))
    )
      (map-set token-balances { owner: recipient } { balance: (+ recipient-balance amount) })
      (ok true)
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; -- Token Info --

(define-read-only (get-token-name)
  (ok TOKEN-NAME)
)

(define-read-only (get-token-symbol)
  (ok TOKEN-SYMBOL)
)

(define-read-only (get-token-decimals)
  (ok TOKEN-DECIMALS)
)

(define-read-only (get-total-supply)
  (ok (var-get total-token-supply))
)

(define-read-only (get-balance (owner principal))
  (ok (default-to u0 (get balance (map-get? token-balances { owner: owner }))))
)

(define-read-only (get-allowance (owner principal) (spender principal))
  (ok (default-to u0 (get allowance (map-get? token-allowances { owner: owner, spender: spender }))))
)

;; -- Producer Info --

(define-read-only (get-producer (producer principal))
  (ok (map-get? producers { producer: producer }))
)

(define-read-only (get-producer-package-count (producer principal))
  (ok (default-to u0 (get count (map-get? producer-package-count { producer: producer }))))
)

;; -- Recycler Info --

(define-read-only (get-recycler (recycler principal))
  (ok (map-get? recyclers { recycler: recycler }))
)

;; -- Package Info --

(define-read-only (get-package (package-id uint))
  (ok (map-get? packages { package-id: package-id }))
)

(define-read-only (get-package-status (package-id uint))
  (match (map-get? packages { package-id: package-id })
    pkg (ok (get status pkg))
    ERR-PACKAGE-NOT-FOUND
  )
)

;; -- Batch Info --

(define-read-only (get-batch (batch-id uint))
  (ok (map-get? recycling-batches { batch-id: batch-id }))
)

(define-read-only (get-batch-reward-estimate (batch-id uint))
  (match (map-get? recycling-batches { batch-id: batch-id })
    batch (ok (compute-reward (get total-weight-grams batch) (get material-type batch)))
    ERR-BATCH-NOT-FOUND
  )
)

;; -- Compliance Info --

(define-read-only (get-compliance-record (producer principal) (period-start uint))
  (ok (map-get? compliance-records { producer: producer, period-start: period-start }))
)

(define-read-only (get-current-compliance-period)
  (ok (var-get compliance-period-start))
)

(define-read-only (is-producer-compliant (producer principal))
  (let (
    (period-start (var-get compliance-period-start))
  )
    (match (map-get? compliance-records { producer: producer, period-start: period-start })
      rec (ok (get compliant rec))
      (ok false)
    )
  )
)

;; -- Protocol Stats --

(define-read-only (get-protocol-stats)
  (ok {
    total-packages: (var-get total-packages-registered),
    total-batches: (var-get total-batches-processed),
    total-weight-recycled-grams: (var-get total-weight-recycled-grams),
    total-token-supply: (var-get total-token-supply),
    compliance-period-start: (var-get compliance-period-start),
    current-block: stacks-block-height,
    paused: (var-get contract-paused)
  })
)

(define-read-only (get-reward-rate (material-type uint))
  (if (valid-material-type material-type)
    (ok (reward-rate-for-material material-type))
    ERR-INVALID-MATERIAL
  )
)

(define-read-only (estimate-reward (weight-grams uint) (material-type uint))
  (begin
    (asserts! (valid-material-type material-type) ERR-INVALID-MATERIAL)
    (asserts! (> weight-grams u0) ERR-INVALID-WEIGHT)
    (ok (compute-reward weight-grams material-type))
  )
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (is-authorized-verifier (addr principal))
  (ok (is-verifier addr))
)
