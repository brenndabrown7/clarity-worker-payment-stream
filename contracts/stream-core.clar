;; title: stream-core
;; version: 1.0.0
;; summary: Real-time payroll streaming for contractors and remote teams
;; description: Creates payment streams, tracks elapsed time, releases micro-payments, and handles pause/termination logic

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-stream-not-active (err u104))
(define-constant err-stream-already-exists (err u105))
(define-constant err-invalid-rate (err u106))
(define-constant err-already-paused (err u107))
(define-constant err-not-paused (err u108))
(define-constant err-transfer-failed (err u109))

;; Stream status constants
(define-constant status-active u1)
(define-constant status-paused u2)
(define-constant status-terminated u3)

;; Data Variables
(define-data-var stream-nonce uint u0)

;; Data Maps

;; Stream structure: tracks all payment stream data
(define-map streams
  { stream-id: uint }
  {
    employer: principal,
    worker: principal,
    hourly-rate: uint,
    start-time: uint,
    last-update: uint,
    pause-time: uint,
    total-deposited: uint,
    total-withdrawn: uint,
    accumulated-payment: uint,
    status: uint
  }
)

;; Employer balances: tracks funds deposited by employers
(define-map employer-balances
  { employer: principal, stream-id: uint }
  { balance: uint }
)

;; Worker earnings: tracks accumulated earnings per worker
(define-map worker-earnings
  { worker: principal, stream-id: uint }
  { earned: uint }
)

;; Private Functions

;; Calculate payment based on elapsed time and hourly rate
(define-private (calculate-payment (hourly-rate uint) (elapsed-seconds uint))
  ;; Convert hourly rate to per-second rate: hourly-rate / 3600
  ;; Then multiply by elapsed seconds
  (/ (* hourly-rate elapsed-seconds) u3600)
)

;; Update stream accumulated payment based on time elapsed
(define-private (update-stream-payment (stream-id uint))
  (let (
    (stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
    (current-time stacks-block-height)
    (elapsed (- current-time (get last-update stream)))
    (payment (calculate-payment (get hourly-rate stream) elapsed))
  )
    (ok (map-set streams
      { stream-id: stream-id }
      (merge stream {
        accumulated-payment: (+ (get accumulated-payment stream) payment),
        last-update: current-time
      })
    ))
  )
)

;; Public Functions

;; Create a new payment stream
(define-public (create-stream (worker principal) (hourly-rate uint) (initial-deposit uint))
  (let (
    (stream-id (var-get stream-nonce))
    (current-time stacks-block-height)
  )
    (asserts! (> hourly-rate u0) err-invalid-rate)
    (asserts! (> initial-deposit u0) err-insufficient-balance)
    
    ;; Transfer initial deposit from employer to contract
    (unwrap! (stx-transfer? initial-deposit tx-sender (as-contract tx-sender)) err-transfer-failed)
    
    ;; Create stream record
    (map-set streams
      { stream-id: stream-id }
      {
        employer: tx-sender,
        worker: worker,
        hourly-rate: hourly-rate,
        start-time: current-time,
        last-update: current-time,
        pause-time: u0,
        total-deposited: initial-deposit,
        total-withdrawn: u0,
        accumulated-payment: u0,
        status: status-active
      }
    )
    
    ;; Set employer balance
    (map-set employer-balances
      { employer: tx-sender, stream-id: stream-id }
      { balance: initial-deposit }
    )
    
    ;; Initialize worker earnings
    (map-set worker-earnings
      { worker: worker, stream-id: stream-id }
      { earned: u0 }
    )
    
    ;; Increment nonce
    (var-set stream-nonce (+ stream-id u1))
    
    (ok stream-id)
  )
)

;; Deposit additional funds to a stream
(define-public (deposit-to-stream (stream-id uint) (amount uint))
  (let (
    (stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
    (employer-bal (unwrap! (map-get? employer-balances { employer: tx-sender, stream-id: stream-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get employer stream)) err-unauthorized)
    (asserts! (> amount u0) err-insufficient-balance)
    
    ;; Transfer funds from employer to contract
    (unwrap! (stx-transfer? amount tx-sender (as-contract tx-sender)) err-transfer-failed)
    
    ;; Update balances
    (map-set employer-balances
      { employer: tx-sender, stream-id: stream-id }
      { balance: (+ (get balance employer-bal) amount) }
    )
    
    (map-set streams
      { stream-id: stream-id }
      (merge stream { total-deposited: (+ (get total-deposited stream) amount) })
    )
    
    (ok true)
  )
)

;; Worker withdraws accumulated earnings
(define-public (withdraw-earnings (stream-id uint))
  (let (
    (stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
    (worker-earn (unwrap! (map-get? worker-earnings { worker: tx-sender, stream-id: stream-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get worker stream)) err-unauthorized)
    
    ;; Update accumulated payment if stream is active
    (if (is-eq (get status stream) status-active)
      (unwrap! (update-stream-payment stream-id) err-not-found)
      true
    )
    
    (let (
      (updated-stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
      (available (get accumulated-payment updated-stream))
    )
      (asserts! (> available u0) err-insufficient-balance)
      
      ;; Transfer earnings to worker
      (unwrap! (as-contract (stx-transfer? available tx-sender (get worker updated-stream))) err-transfer-failed)
      
      ;; Update records
      (map-set streams
        { stream-id: stream-id }
        (merge updated-stream {
          accumulated-payment: u0,
          total-withdrawn: (+ (get total-withdrawn updated-stream) available)
        })
      )
      
      (map-set worker-earnings
        { worker: tx-sender, stream-id: stream-id }
        { earned: (+ (get earned worker-earn) available) }
      )
      
      (ok available)
    )
  )
)

;; Pause a stream
(define-public (pause-stream (stream-id uint))
  (let (
    (stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get employer stream)) err-unauthorized)
    (asserts! (is-eq (get status stream) status-active) err-stream-not-active)
    
    ;; Update accumulated payment before pausing
    (unwrap! (update-stream-payment stream-id) err-not-found)
    
    (let (
      (updated-stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
    )
      (map-set streams
        { stream-id: stream-id }
        (merge updated-stream {
          status: status-paused,
          pause-time: stacks-block-height
        })
      )
      (ok true)
    )
  )
)

;; Resume a paused stream
(define-public (resume-stream (stream-id uint))
  (let (
    (stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get employer stream)) err-unauthorized)
    (asserts! (is-eq (get status stream) status-paused) err-not-paused)
    
    (map-set streams
      { stream-id: stream-id }
      (merge stream {
        status: status-active,
        last-update: stacks-block-height,
        pause-time: u0
      })
    )
    
    (ok true)
  )
)

;; Terminate a stream
(define-public (terminate-stream (stream-id uint))
  (let (
    (stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
    (is-employer (is-eq tx-sender (get employer stream)))
    (is-worker (is-eq tx-sender (get worker stream)))
  )
    (asserts! (or is-employer is-worker) err-unauthorized)
    
    ;; Update accumulated payment if active
    (if (is-eq (get status stream) status-active)
      (unwrap! (update-stream-payment stream-id) err-not-found)
      true
    )
    
    (let (
      (updated-stream (unwrap! (map-get? streams { stream-id: stream-id }) err-not-found))
    )
      (map-set streams
        { stream-id: stream-id }
        (merge updated-stream { status: status-terminated })
      )
      
      (ok true)
    )
  )
)

;; Read-Only Functions

;; Get stream details
(define-read-only (get-stream (stream-id uint))
  (map-get? streams { stream-id: stream-id })
)

;; Get current accumulated payment for a stream
(define-read-only (get-accumulated-payment (stream-id uint))
  (match (map-get? streams { stream-id: stream-id })
    stream
    (if (is-eq (get status stream) status-active)
      (let (
        (current-time stacks-block-height)
        (elapsed (- current-time (get last-update stream)))
        (new-payment (calculate-payment (get hourly-rate stream) elapsed))
      )
        (ok (+ (get accumulated-payment stream) new-payment))
      )
      (ok (get accumulated-payment stream))
    )
    err-not-found
  )
)

;; Get worker total earnings from a stream
(define-read-only (get-worker-earnings (worker principal) (stream-id uint))
  (map-get? worker-earnings { worker: worker, stream-id: stream-id })
)

;; Get employer balance for a stream
(define-read-only (get-employer-balance (employer principal) (stream-id uint))
  (map-get? employer-balances { employer: employer, stream-id: stream-id })
)

;; Get current stream nonce
(define-read-only (get-stream-nonce)
  (ok (var-get stream-nonce))
)
