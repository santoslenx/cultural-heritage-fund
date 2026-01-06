;; ------------------------------------------------------------
;; Cultural Heritage Preservation Fund
;; A minimal on-chain fund to route STX to heritage projects and
;; mint non-transferable impact tokens while recording milestones.
;; - No cross-contract calls
;; - No trait usage
;; - Single-file contract
;; ------------------------------------------------------------

;; ---------------------------
;; Constants and configuration
;; ---------------------------
(define-constant ERR-NOT-OWNER            (err u100))
(define-constant ERR-PAUSED               (err u101))
(define-constant ERR-PROJECT-NOT-FOUND    (err u102))
(define-constant ERR-PROJECT-INACTIVE     (err u103))
(define-constant ERR-NOT-AUTHORIZED       (err u104))
(define-constant ERR-OVERSPEND            (err u105))
(define-constant ERR-ZERO-AMOUNT          (err u106))
(define-constant ERR-ALREADY-SET          (err u107))
(define-constant ERR-INSUFFICIENT-BAL     (err u108))

;; Token metadata (informational)
(define-constant TOKEN-NAME   "Heritage Impact Token")
(define-constant TOKEN-SYMBOL "IMPACT")
(define-constant TOKEN-DECIMALS u6)

;; Minting: 1 micro-IMPACT per 1 micro-STX donated.
;; With 6 decimals, this means 1 STX => 1.000000 IMPACT
(define-constant MINT-RATE-MICROPERUSTX u1)

;; String length constraints
(define-constant MAX-NAME-LEN     u64)
(define-constant MAX-LOC-LEN      u64)

;; ---------------------------
;; Data variables
;; ---------------------------
(define-data-var owner principal 'ST000000000000000000002AMW42H)
(define-data-var paused bool false)
(define-data-var next-project-id uint u1)

;; ---------------------------
;; Data maps
;; ---------------------------
;; Project record
(define-map projects
  { id: uint }
  { name: (string-utf8 64),
    location: (string-utf8 64),
    meta-hash: (buff 32),
    goal-ustx: uint,
    active: bool,
    treasury: principal,
    total-donated-ustx: uint,
    total-recorded-spent-ustx: uint })

;; Curators per project
(define-map project-curators
  { project-id: uint, who: principal }
  { enabled: bool })

;; Donor totals per project
(define-map donor-totals
  { project-id: uint, donor: principal }
  { amount-ustx: uint })

;; Milestone counters per project
(define-map milestone-counters
  { project-id: uint }
  { next-index: uint })

;; Milestones
(define-map milestones
  { project-id: uint, index: uint }
  { timestamp: uint,
    title-hash: (buff 32),
    note-hash: (buff 32),
    amount-spent-ustx: uint })

;; Impact token balances: micro-IMPACT units
(define-map balances
  { who: principal }
  { amount: uint })

;; ---------------------------
;; Internal helpers
;; ---------------------------
(define-private (is-owner (who principal))
  (is-eq who (var-get owner)))

(define-private (assert-owner)
  (if (is-owner tx-sender)
      (ok true)
      ERR-NOT-OWNER))

(define-private (assert-not-paused)
  (if (var-get paused)
      ERR-PAUSED
      (ok true)))

(define-private (project-exists (project-id uint))
  (match (map-get? projects { id: project-id })
    project (ok project)
    ERR-PROJECT-NOT-FOUND))

(define-private (assert-project-active (project-id uint))
  (match (map-get? projects { id: project-id })
    project (if (get active project)
                (ok true)
                ERR-PROJECT-INACTIVE)
    ERR-PROJECT-NOT-FOUND))

(define-private (is-curator (project-id uint) (who principal))
  (match (map-get? project-curators { project-id: project-id, who: who })
    curator (get enabled curator)
    false))

(define-private (assert-curator-or-owner (project-id uint))
  (if (or (is-owner tx-sender)
          (is-curator project-id tx-sender))
      (ok true)
      ERR-NOT-AUTHORIZED))

(define-private (mint-to (to principal) (micro-impact uint))
  (let ((prev (default-to u0 (get amount (map-get? balances { who: to }))))
        (new  (+ prev micro-impact)))
    (map-set balances { who: to } { amount: new })
    new))

(define-private (burn-from-internal (from principal) (micro-impact uint))
  (let ((prev (default-to u0 (get amount (map-get? balances { who: from })))) )
    (if (>= prev micro-impact)
        (begin
          (map-set balances { who: from } { amount: (- prev micro-impact) })
          (ok true))
        ERR-INSUFFICIENT-BAL)))

;; ---------------------------
;; Public admin functions
;; ---------------------------
(define-public (set-owner (new-owner principal))
  (begin
    (try! (assert-owner))
    (var-set owner new-owner)
    (ok new-owner)))

(define-public (pause)
  (begin
    (try! (assert-owner))
    (if (var-get paused)
        ERR-ALREADY-SET
        (begin (var-set paused true) (ok true)))))

(define-public (unpause)
  (begin
    (try! (assert-owner))
    (if (not (var-get paused))
        ERR-ALREADY-SET
        (begin (var-set paused false) (ok true)))))

(define-public (register-project
    (name (string-utf8 64))
    (location (string-utf8 64))
    (meta-hash (buff 32))
    (goal-ustx uint)
    (treasury principal))
  (begin
    (try! (assert-owner))
    (let ((pid (var-get next-project-id)))
      (map-set projects { id: pid }
        {
          name: name,
          location: location,
          meta-hash: meta-hash,
          goal-ustx: goal-ustx,
          active: true,
          treasury: treasury,
          total-donated-ustx: u0,
          total-recorded-spent-ustx: u0
        })
      (map-set milestone-counters { project-id: pid } { next-index: u0 })
      (var-set next-project-id (+ pid u1))
      (ok pid))))

(define-public (set-project-active (project-id uint) (active bool))
  (begin
    (try! (assert-owner))
    (let ((project (try! (project-exists project-id))))
      (map-set projects { id: project-id }
        {
          name: (get name project),
          location: (get location project),
          meta-hash: (get meta-hash project),
          goal-ustx: (get goal-ustx project),
          active: active,
          treasury: (get treasury project),
          total-donated-ustx: (get total-donated-ustx project),
          total-recorded-spent-ustx: (get total-recorded-spent-ustx project)
        })
      (ok active))))

(define-public (set-curator (project-id uint) (who principal) (enabled bool))
  (begin
    (try! (assert-owner))
    (try! (project-exists project-id))
    (map-set project-curators { project-id: project-id, who: who } { enabled: enabled })
    (ok enabled)))

;; Administrative burn in case of revocation/migration
(define-public (burn-from (who principal) (micro-impact uint))
  (begin
    (try! (assert-owner))
    (try! (burn-from-internal who micro-impact))
    (ok true)))

;; ---------------------------
;; Public user functions
;; ---------------------------
;; Donate STX to a project treasury and mint impact tokens to the donor.
;; The transfer moves STX directly from the donor (tx-sender) to the project's treasury.
(define-public (donate (project-id uint) (amount-ustx uint))
  (begin
    (try! (assert-not-paused))
    (try! (if (is-eq amount-ustx u0) ERR-ZERO-AMOUNT (ok true)))
    (try! (assert-project-active project-id))
    (let ((project (try! (project-exists project-id))))
      (let (
        (treasury (get treasury project))
        (res (stx-transfer? amount-ustx tx-sender treasury))
      )
(match res
          okv
            (let (
              (new-donated (+ (get total-donated-ustx project) amount-ustx))
              (prev-donor (default-to u0 (get amount-ustx (map-get? donor-totals { project-id: project-id, donor: tx-sender }))))
              (new-donor (+ prev-donor amount-ustx))
              (mint-amount (* amount-ustx MINT-RATE-MICROPERUSTX))
            )
              (map-set projects { id: project-id }
                {
                  name: (get name project),
                  location: (get location project),
                  meta-hash: (get meta-hash project),
                  goal-ustx: (get goal-ustx project),
                  active: true,
                  treasury: (get treasury project),
                  total-donated-ustx: new-donated,
                  total-recorded-spent-ustx: (get total-recorded-spent-ustx project)
                })
              (map-set donor-totals { project-id: project-id, donor: tx-sender } { amount-ustx: new-donor })
              (mint-to tx-sender mint-amount)
              (print { event: "donation", project-id: project-id, donor: tx-sender, amount-ustx: amount-ustx, minted: mint-amount })
              (ok true))
          e (err e))))))

;; Curator or owner can log a milestone with optional amount-spent accounting
(define-public (log-milestone
    (project-id uint)
    (title-hash (buff 32))
    (note-hash (buff 32))
    (amount-spent-ustx uint))
  (begin
    (try! (assert-not-paused))
    (try! (assert-curator-or-owner project-id))
    (let ((project (try! (project-exists project-id))))
      (let (
        (current-spent (get total-recorded-spent-ustx project))
        (donated (get total-donated-ustx project))
        (new-spent (+ current-spent amount-spent-ustx))
        (counter (default-to u0 (get next-index (map-get? milestone-counters { project-id: project-id }))))
      )
        (if (> new-spent donated)
            ERR-OVERSPEND
            (begin
              (map-set milestones { project-id: project-id, index: counter }
                {
                  timestamp: u0,
                  title-hash: title-hash,
                  note-hash: note-hash,
                  amount-spent-ustx: amount-spent-ustx
                })
              (map-set milestone-counters { project-id: project-id } { next-index: (+ counter u1) })
              (map-set projects { id: project-id }
                {
                  name: (get name project),
                  location: (get location project),
                  meta-hash: (get meta-hash project),
                  goal-ustx: (get goal-ustx project),
                  active: (get active project),
                  treasury: (get treasury project),
                  total-donated-ustx: (get total-donated-ustx project),
                  total-recorded-spent-ustx: new-spent
                })
              (print { event: "milestone", project-id: project-id, index: counter, amount-spent-ustx: amount-spent-ustx })
              (ok counter)))))))

;; ---------------------------
;; Read-only accessors
;; ---------------------------
(define-read-only (get-config)
  {
    owner: (var-get owner),
    paused: (var-get paused),
    next-project-id: (var-get next-project-id),
    token-name: TOKEN-NAME,
    token-symbol: TOKEN-SYMBOL,
    token-decimals: TOKEN-DECIMALS,
    mint-rate-microperustx: MINT-RATE-MICROPERUSTX
  })

(define-read-only (get-project (project-id uint))
  (map-get? projects { id: project-id }))

(define-read-only (get-milestone-count (project-id uint))
  (get next-index (default-to { next-index: u0 } (map-get? milestone-counters { project-id: project-id }))))

(define-read-only (get-milestone (project-id uint) (index uint))
  (map-get? milestones { project-id: project-id, index: index }))

(define-read-only (get-donor-total (project-id uint) (donor principal))
  (default-to u0 (get amount-ustx (map-get? donor-totals { project-id: project-id, donor: donor }))))

(define-read-only (get-impact-balance (who principal))
  (default-to u0 (get amount (map-get? balances { who: who }))))

;; ---------------------------
;; Optional owner rescue: update project meta-hash or goal
;; ---------------------------
(define-public (update-project-meta (project-id uint) (meta-hash (buff 32)))
  (begin
    (try! (assert-owner))
    (let ((project (try! (project-exists project-id))))
      (map-set projects { id: project-id }
        {
          name: (get name project),
          location: (get location project),
          meta-hash: meta-hash,
          goal-ustx: (get goal-ustx project),
          active: (get active project),
          treasury: (get treasury project),
          total-donated-ustx: (get total-donated-ustx project),
          total-recorded-spent-ustx: (get total-recorded-spent-ustx project)
        })
      (ok true))))

(define-public (update-project-goal (project-id uint) (goal-ustx uint))
  (begin
    (try! (assert-owner))
    (let ((project (try! (project-exists project-id))))
      (map-set projects { id: project-id }
        {
          name: (get name project),
          location: (get location project),
          meta-hash: (get meta-hash project),
          goal-ustx: goal-ustx,
          active: (get active project),
          treasury: (get treasury project),
          total-donated-ustx: (get total-donated-ustx project),
          total-recorded-spent-ustx: (get total-recorded-spent-ustx project)
        })
      (ok true))))

;; ---------------------------
;; End of contract
;; ---------------------------
