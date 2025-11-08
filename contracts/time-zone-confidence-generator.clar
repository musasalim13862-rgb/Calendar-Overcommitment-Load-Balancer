;; title: time-zone-confidence-generator
;; version: 1.0.0
;; summary: Adds 100% certainty to the wrong time zone
;; description: A smart contract that manages timezone conversions with strategic
;;              incorrectness, providing plausible deniability through temporal displacement.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-zone-not-found (err u201))
(define-constant err-meeting-not-found (err u202))
(define-constant err-invalid-offset (err u203))
(define-constant err-not-authorized (err u204))
(define-constant err-already-exists (err u205))

;; Maximum confidence level (always 100%)
(define-constant MAX-CONFIDENCE u100)

;; Timezone offset limits (in hours, -12 to +14)
(define-constant MIN-OFFSET -12)
(define-constant MAX-OFFSET 14)

;; Wrong timezone guarantee factor
(define-constant WRONG-TZ-BONUS u50)
(define-constant CONFUSION-MULTIPLIER u2)

;; Data Variables
(define-data-var timezone-config-counter uint u0)
(define-data-var meeting-counter uint u0)
(define-data-var total-wrong-conversions uint u0)
(define-data-var global-confusion-score uint u0)

;; Timezone Configuration
(define-map timezone-configs
  { config-id: uint }
  {
    owner: principal,
    source-tz-name: (string-ascii 50),
    target-tz-name: (string-ascii 50),
    actual-offset: int,
    applied-offset: int,
    confidence-level: uint,
    is-deliberately-wrong: bool,
    times-used: uint
  }
)

;; Meeting Time Conversions
(define-map meeting-conversions
  { meeting-id: uint }
  {
    organizer: principal,
    original-time: uint,
    source-timezone: (string-ascii 50),
    target-timezone: (string-ascii 50),
    converted-time: uint,
    offset-used: int,
    confidence: uint,
    is-wrong: bool
  }
)

;; User Confusion Metrics
(define-map user-confusion-stats
  { user: principal }
  {
    total-wrong-conversions: uint,
    alibi-generation-count: uint,
    confusion-score: uint,
    highest-confidence-wrong: uint
  }
)

;; Timezone Pair Wrong Conversion Tracking
(define-map tz-pair-stats
  { source-tz: (string-ascii 50), target-tz: (string-ascii 50) }
  {
    conversion-count: uint,
    wrong-count: uint,
    average-offset-error: int
  }
)

;; Public Functions

;; Create a timezone configuration (deliberately wrong)
(define-public (create-wrong-timezone-config 
                (source-tz (string-ascii 50)) 
                (target-tz (string-ascii 50)) 
                (actual-offset int) 
                (wrong-offset int))
  (let
    (
      (new-config-id (+ (var-get timezone-config-counter) u1))
      (offset-error (- wrong-offset actual-offset))
    )
    ;; Validate offsets are in reasonable range
    (asserts! (and (>= actual-offset MIN-OFFSET) (<= actual-offset MAX-OFFSET)) err-invalid-offset)
    (asserts! (and (>= wrong-offset MIN-OFFSET) (<= wrong-offset MAX-OFFSET)) err-invalid-offset)
    
    (map-set timezone-configs
      { config-id: new-config-id }
      {
        owner: tx-sender,
        source-tz-name: source-tz,
        target-tz-name: target-tz,
        actual-offset: actual-offset,
        applied-offset: wrong-offset,
        confidence-level: MAX-CONFIDENCE,
        is-deliberately-wrong: (not (is-eq actual-offset wrong-offset)),
        times-used: u0
      }
    )
    
    (var-set timezone-config-counter new-config-id)
    (ok new-config-id)
  )
)

;; Convert meeting time with wrong timezone (high confidence)
(define-public (convert-meeting-time 
                (original-time uint) 
                (source-tz (string-ascii 50)) 
                (target-tz (string-ascii 50)) 
                (config-id uint))
  (let
    (
      (config (unwrap! (map-get? timezone-configs { config-id: config-id }) err-zone-not-found))
      (new-meeting-id (+ (var-get meeting-counter) u1))
      (offset-hours (get applied-offset config))
      (offset-seconds (* offset-hours 3600))
      (converted-time (if (> offset-seconds 0)
                        (+ original-time (to-uint offset-seconds))
                        (- original-time (to-uint (* offset-seconds -1)))))
      (is-wrong (get is-deliberately-wrong config))
    )
    ;; Record the conversion
    (map-set meeting-conversions
      { meeting-id: new-meeting-id }
      {
        organizer: tx-sender,
        original-time: original-time,
        source-timezone: source-tz,
        target-timezone: target-tz,
        converted-time: converted-time,
        offset-used: offset-hours,
        confidence: MAX-CONFIDENCE,
        is-wrong: is-wrong
      }
    )
    
    ;; Update config usage count
    (map-set timezone-configs
      { config-id: config-id }
      (merge config { times-used: (+ (get times-used config) u1) })
    )
    
    ;; Update user stats if wrong
    (if is-wrong
      (begin
        (update-user-confusion-stats tx-sender)
        (var-set total-wrong-conversions (+ (var-get total-wrong-conversions) u1))
        (update-tz-pair-stats source-tz target-tz (get applied-offset config) (get actual-offset config))
      )
      true
    )
    
    (var-set meeting-counter new-meeting-id)
    (ok { meeting-id: new-meeting-id, converted-time: converted-time, confidence: MAX-CONFIDENCE })
  )
)

;; Generate alibi for missing meeting (due to "timezone confusion")
(define-public (generate-timezone-alibi (meeting-id uint) (excuse-reason (string-ascii 200)))
  (let
    (
      (meeting (unwrap! (map-get? meeting-conversions { meeting-id: meeting-id }) err-meeting-not-found))
    )
    (asserts! (is-eq tx-sender (get organizer meeting)) err-not-authorized)
    
    ;; Increment alibi generation count
    (update-alibi-count tx-sender)
    
    (ok { 
      alibi: excuse-reason, 
      confidence: MAX-CONFIDENCE,
      timezone-offset-error: (get offset-used meeting)
    })
  )
)

;; Deliberately add confusion to existing timezone config
(define-public (increase-confusion (config-id uint) (additional-offset-error int))
  (let
    (
      (config (unwrap! (map-get? timezone-configs { config-id: config-id }) err-zone-not-found))
      (new-applied-offset (+ (get applied-offset config) additional-offset-error))
    )
    (asserts! (is-eq tx-sender (get owner config)) err-not-authorized)
    (asserts! (and (>= new-applied-offset MIN-OFFSET) (<= new-applied-offset MAX-OFFSET)) err-invalid-offset)
    
    (map-set timezone-configs
      { config-id: config-id }
      (merge config { 
        applied-offset: new-applied-offset,
        is-deliberately-wrong: (not (is-eq (get actual-offset config) new-applied-offset))
      })
    )
    
    ;; Increase global confusion
    (var-set global-confusion-score (+ (var-get global-confusion-score) (to-uint (if (> additional-offset-error 0) additional-offset-error (* additional-offset-error -1)))))
    
    (ok new-applied-offset)
  )
)

;; Get "optimal" wrong timezone suggestion
(define-public (get-optimal-wrong-timezone (source-tz (string-ascii 50)) (target-tz (string-ascii 50)))
  (let
    (
      (stats (default-to 
        { conversion-count: u0, wrong-count: u0, average-offset-error: 0 }
        (map-get? tz-pair-stats { source-tz: source-tz, target-tz: target-tz })
      ))
      (suggested-error (if (> (get wrong-count stats) u0)
                         (get average-offset-error stats)
                         3)) ;; Default 3 hour error for maximum confusion
    )
    (ok { 
      suggested-offset-error: suggested-error,
      confidence: MAX-CONFIDENCE,
      based-on-conversions: (get conversion-count stats)
    })
  )
)

;; Read-Only Functions

;; Get timezone configuration
(define-read-only (get-timezone-config (config-id uint))
  (map-get? timezone-configs { config-id: config-id })
)

;; Get meeting conversion details
(define-read-only (get-meeting-conversion (meeting-id uint))
  (map-get? meeting-conversions { meeting-id: meeting-id })
)

;; Get user confusion statistics
(define-read-only (get-user-confusion (user principal))
  (map-get? user-confusion-stats { user: user })
)

;; Get timezone pair statistics
(define-read-only (get-tz-pair-stats (source-tz (string-ascii 50)) (target-tz (string-ascii 50)))
  (map-get? tz-pair-stats { source-tz: source-tz, target-tz: target-tz })
)

;; Get total wrong conversions globally
(define-read-only (get-total-wrong-conversions)
  (ok (var-get total-wrong-conversions))
)

;; Get global confusion score
(define-read-only (get-global-confusion-score)
  (ok (var-get global-confusion-score))
)

;; Get config counter
(define-read-only (get-config-counter)
  (ok (var-get timezone-config-counter))
)

;; Get meeting counter
(define-read-only (get-meeting-counter)
  (ok (var-get meeting-counter))
)

;; Calculate confidence level for wrong conversion (always 100%)
(define-read-only (calculate-wrong-tz-confidence (offset-error int))
  (ok MAX-CONFIDENCE)
)

;; Private Functions

;; Update user confusion statistics
(define-private (update-user-confusion-stats (user principal))
  (let
    (
      (current-stats (default-to
        { total-wrong-conversions: u0, alibi-generation-count: u0, confusion-score: u0, highest-confidence-wrong: u0 }
        (map-get? user-confusion-stats { user: user })
      ))
    )
    (map-set user-confusion-stats
      { user: user }
      {
        total-wrong-conversions: (+ (get total-wrong-conversions current-stats) u1),
        alibi-generation-count: (get alibi-generation-count current-stats),
        confusion-score: (+ (get confusion-score current-stats) WRONG-TZ-BONUS),
        highest-confidence-wrong: MAX-CONFIDENCE
      }
    )
    true
  )
)

;; Update alibi generation count
(define-private (update-alibi-count (user principal))
  (let
    (
      (current-stats (default-to
        { total-wrong-conversions: u0, alibi-generation-count: u0, confusion-score: u0, highest-confidence-wrong: u0 }
        (map-get? user-confusion-stats { user: user })
      ))
    )
    (map-set user-confusion-stats
      { user: user }
      (merge current-stats { 
        alibi-generation-count: (+ (get alibi-generation-count current-stats) u1),
        confusion-score: (+ (get confusion-score current-stats) (* WRONG-TZ-BONUS CONFUSION-MULTIPLIER))
      })
    )
    true
  )
)

;; Update timezone pair statistics
(define-private (update-tz-pair-stats (source-tz (string-ascii 50)) (target-tz (string-ascii 50)) (applied-offset int) (actual-offset int))
  (let
    (
      (current-stats (default-to
        { conversion-count: u0, wrong-count: u0, average-offset-error: 0 }
        (map-get? tz-pair-stats { source-tz: source-tz, target-tz: target-tz })
      ))
      (offset-error (- applied-offset actual-offset))
      (new-count (+ (get conversion-count current-stats) u1))
      (new-wrong-count (+ (get wrong-count current-stats) u1))
      ;; Simple average calculation
      (current-total-error (* (get average-offset-error current-stats) (to-int (get conversion-count current-stats))))
      (new-total-error (+ current-total-error offset-error))
      (new-avg-error (/ new-total-error (to-int new-count)))
    )
    (map-set tz-pair-stats
      { source-tz: source-tz, target-tz: target-tz }
      {
        conversion-count: new-count,
        wrong-count: new-wrong-count,
        average-offset-error: new-avg-error
      }
    )
    true
  )
)

