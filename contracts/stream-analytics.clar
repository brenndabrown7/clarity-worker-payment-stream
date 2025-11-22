;; title: stream-analytics
;; version: 1.0.0
;; summary: Analytics and reporting for payment streams
;; description: Tracks performance metrics, payment history, and statistical data for worker payment streams

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-already-exists (err u204))

;; Data Variables
(define-data-var total-streams-created uint u0)
(define-data-var total-payments-processed uint u0)
(define-data-var total-volume-processed uint u0)

;; Data Maps

;; Stream analytics: detailed metrics per stream
(define-map stream-metrics
  { stream-id: uint }
  {
    total-time-elapsed: uint,
    total-paid: uint,
    payment-count: uint,
    average-payment: uint,
    peak-payment: uint,
    last-activity: uint,
    efficiency-score: uint
  }
)

;; Worker statistics: aggregate data per worker
(define-map worker-stats
  { worker: principal }
  {
    active-streams: uint,
    total-streams: uint,
    lifetime-earnings: uint,
    total-hours-worked: uint,
    average-hourly-rate: uint,
    last-payment-time: uint
  }
)

;; Employer statistics: aggregate data per employer
(define-map employer-stats
  { employer: principal }
  {
    active-streams: uint,
    total-streams-created: uint,
    total-deposited: uint,
    total-paid-out: uint,
    active-workers: uint,
    average-stream-duration: uint
  }
)

;; Payment history: tracks individual payment events
(define-map payment-history
  { stream-id: uint, payment-index: uint }
  {
    amount: uint,
    timestamp: uint,
    worker: principal,
    cumulative-total: uint
  }
)

;; Payment index tracker per stream
(define-map payment-indices
  { stream-id: uint }
  { index: uint }
)

;; Time period analytics (daily/weekly aggregates)
(define-map period-analytics
  { period-start: uint, period-type: (string-ascii 10) }
  {
    streams-created: uint,
    payments-made: uint,
    total-volume: uint,
    unique-workers: uint,
    unique-employers: uint
  }
)

;; Private Functions

;; Calculate efficiency score based on payment regularity and stream health
(define-private (calculate-efficiency (payment-count uint) (time-elapsed uint))
  (if (> time-elapsed u0)
    (let (
      (payments-per-hour (/ (* payment-count u3600) time-elapsed))
    )
      ;; Simple efficiency calculation: more frequent payments = higher score
      (if (>= payments-per-hour u10)
        u100
        (* payments-per-hour u10)
      )
    )
    u0
  )
)

;; Get current period key for daily analytics
(define-private (get-daily-period)
  ;; Approximate daily period using block height (144 blocks/day)
  (/ stacks-block-height u144)
)

;; Public Functions

;; Record a new stream creation
(define-public (record-stream-created (stream-id uint) (employer principal) (worker principal))
  (begin
    ;; Initialize stream metrics
    (map-set stream-metrics
      { stream-id: stream-id }
      {
        total-time-elapsed: u0,
        total-paid: u0,
        payment-count: u0,
        average-payment: u0,
        peak-payment: u0,
        last-activity: stacks-block-height,
        efficiency-score: u0
      }
    )
    
    ;; Initialize payment index
    (map-set payment-indices
      { stream-id: stream-id }
      { index: u0 }
    )
    
    ;; Update employer stats
    (match (map-get? employer-stats { employer: employer })
      stats
      (map-set employer-stats
        { employer: employer }
        (merge stats {
          active-streams: (+ (get active-streams stats) u1),
          total-streams-created: (+ (get total-streams-created stats) u1)
        })
      )
      ;; Create new employer stats
      (map-set employer-stats
        { employer: employer }
        {
          active-streams: u1,
          total-streams-created: u1,
          total-deposited: u0,
          total-paid-out: u0,
          active-workers: u1,
          average-stream-duration: u0
        }
      )
    )
    
    ;; Update worker stats
    (match (map-get? worker-stats { worker: worker })
      stats
      (map-set worker-stats
        { worker: worker }
        (merge stats {
          active-streams: (+ (get active-streams stats) u1),
          total-streams: (+ (get total-streams stats) u1)
        })
      )
      ;; Create new worker stats
      (map-set worker-stats
        { worker: worker }
        {
          active-streams: u1,
          total-streams: u1,
          lifetime-earnings: u0,
          total-hours-worked: u0,
          average-hourly-rate: u0,
          last-payment-time: u0
        }
      )
    )
    
    ;; Update global counters
    (var-set total-streams-created (+ (var-get total-streams-created) u1))
    
    ;; Update period analytics
    (let (
      (period (get-daily-period))
    )
      (match (map-get? period-analytics { period-start: period, period-type: "daily" })
        analytics
        (map-set period-analytics
          { period-start: period, period-type: "daily" }
          (merge analytics {
            streams-created: (+ (get streams-created analytics) u1)
          })
        )
        ;; Create new period entry
        (map-set period-analytics
          { period-start: period, period-type: "daily" }
          {
            streams-created: u1,
            payments-made: u0,
            total-volume: u0,
            unique-workers: u0,
            unique-employers: u0
          }
        )
      )
    )
    
    (ok true)
  )
)

;; Record a payment event
(define-public (record-payment (stream-id uint) (worker principal) (amount uint) (time-elapsed uint))
  (let (
    (metrics (unwrap! (map-get? stream-metrics { stream-id: stream-id }) err-not-found))
    (payment-idx (unwrap! (map-get? payment-indices { stream-id: stream-id }) err-not-found))
    (new-total (+ (get total-paid metrics) amount))
    (new-count (+ (get payment-count metrics) u1))
    (new-average (/ new-total new-count))
    (new-peak (if (> amount (get peak-payment metrics)) amount (get peak-payment metrics)))
    (new-time-elapsed (+ (get total-time-elapsed metrics) time-elapsed))
    (new-efficiency (calculate-efficiency new-count new-time-elapsed))
  )
    ;; Update stream metrics
    (map-set stream-metrics
      { stream-id: stream-id }
      {
        total-time-elapsed: new-time-elapsed,
        total-paid: new-total,
        payment-count: new-count,
        average-payment: new-average,
        peak-payment: new-peak,
        last-activity: stacks-block-height,
        efficiency-score: new-efficiency
      }
    )
    
    ;; Record payment in history
    (map-set payment-history
      { stream-id: stream-id, payment-index: (get index payment-idx) }
      {
        amount: amount,
        timestamp: stacks-block-height,
        worker: worker,
        cumulative-total: new-total
      }
    )
    
    ;; Increment payment index
    (map-set payment-indices
      { stream-id: stream-id }
      { index: (+ (get index payment-idx) u1) }
    )
    
    ;; Update worker stats
    (match (map-get? worker-stats { worker: worker })
      stats
      (let (
        (new-earnings (+ (get lifetime-earnings stats) amount))
        (new-hours (+ (get total-hours-worked stats) (/ time-elapsed u3600)))
      )
        (map-set worker-stats
          { worker: worker }
          (merge stats {
            lifetime-earnings: new-earnings,
            total-hours-worked: new-hours,
            last-payment-time: stacks-block-height,
            average-hourly-rate: (if (> new-hours u0) (/ new-earnings new-hours) u0)
          })
        )
      )
      true
    )
    
    ;; Update global counters
    (var-set total-payments-processed (+ (var-get total-payments-processed) u1))
    (var-set total-volume-processed (+ (var-get total-volume-processed) amount))
    
    ;; Update period analytics
    (let (
      (period (get-daily-period))
    )
      (match (map-get? period-analytics { period-start: period, period-type: "daily" })
        analytics
        (map-set period-analytics
          { period-start: period, period-type: "daily" }
          (merge analytics {
            payments-made: (+ (get payments-made analytics) u1),
            total-volume: (+ (get total-volume analytics) amount)
          })
        )
        true
      )
    )
    
    (ok true)
  )
)

;; Mark stream as terminated
(define-public (record-stream-terminated (stream-id uint) (employer principal) (worker principal))
  (begin
    ;; Update employer stats
    (match (map-get? employer-stats { employer: employer })
      stats
      (if (> (get active-streams stats) u0)
        (map-set employer-stats
          { employer: employer }
          (merge stats {
            active-streams: (- (get active-streams stats) u1)
          })
        )
        true
      )
      true
    )
    
    ;; Update worker stats
    (match (map-get? worker-stats { worker: worker })
      stats
      (if (> (get active-streams stats) u0)
        (map-set worker-stats
          { worker: worker }
          (merge stats {
            active-streams: (- (get active-streams stats) u1)
          })
        )
        true
      )
      true
    )
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get stream metrics
(define-read-only (get-stream-metrics (stream-id uint))
  (map-get? stream-metrics { stream-id: stream-id })
)

;; Get worker statistics
(define-read-only (get-worker-stats (worker principal))
  (map-get? worker-stats { worker: worker })
)

;; Get employer statistics
(define-read-only (get-employer-stats (employer principal))
  (map-get? employer-stats { employer: employer })
)

;; Get payment from history
(define-read-only (get-payment-history (stream-id uint) (payment-index uint))
  (map-get? payment-history { stream-id: stream-id, payment-index: payment-index })
)

;; Get period analytics
(define-read-only (get-period-analytics (period-start uint) (period-type (string-ascii 10)))
  (map-get? period-analytics { period-start: period-start, period-type: period-type })
)

;; Get global statistics
(define-read-only (get-global-stats)
  (ok {
    total-streams: (var-get total-streams-created),
    total-payments: (var-get total-payments-processed),
    total-volume: (var-get total-volume-processed)
  })
)

;; Get payment count for stream
(define-read-only (get-payment-count (stream-id uint))
  (map-get? payment-indices { stream-id: stream-id })
)
