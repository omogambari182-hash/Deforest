;; Deforest Alert Registry - Deforestation Alert Management Contract
;; Manages deforestation alerts, classifications, verification status, and impact tracking

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALERT-NOT-FOUND (err u101))
(define-constant ERR-INVALID-SEVERITY (err u102))
(define-constant ERR-INVALID-COORDINATES (err u103))
(define-constant ERR-ALERT-ALREADY-VERIFIED (err u104))
(define-constant ERR-INVALID-STATUS (err u105))
(define-constant ERR-INSUFFICIENT-PRIVILEGES (err u106))
(define-constant ERR-INVALID-AREA-SIZE (err u107))
(define-constant ERR-MONITOR-NOT-REGISTERED (err u108))
(define-constant ERR-DUPLICATE-ALERT (err u109))

;; Contract owner and system administrators
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-AREA-THRESHOLD u100) ;; Minimum 100 hectares for alert
(define-constant MAX-COORDINATE-PRECISION u1000000) ;; 6 decimal places

;; Alert severity levels
(define-constant SEVERITY-LOW u1)
(define-constant SEVERITY-MEDIUM u2)
(define-constant SEVERITY-HIGH u3)
(define-constant SEVERITY-CRITICAL u4)

;; Verification status constants
(define-constant STATUS-UNVERIFIED u1)
(define-constant STATUS-PENDING u2)
(define-constant STATUS-VERIFIED u3)
(define-constant STATUS-DISPUTED u4)
(define-constant STATUS-RESOLVED u5)

;; System configuration and statistics
(define-data-var next-alert-id uint u1)
(define-data-var total-alerts uint u0)
(define-data-var verified-alerts uint u0)
(define-data-var total-forest-loss uint u0)
(define-data-var system-active bool true)
(define-data-var verification-required bool true)

;; Deforestation alert structure
(define-map deforestation-alerts uint {
  reporter: principal,
  latitude: int,
  longitude: int,
  area-affected: uint, ;; in hectares
  severity: uint,
  status: uint,
  timestamp: uint,
  verification-deadline: uint,
  forest-type: (string-utf8 50),
  description: (string-utf8 500),
  satellite-image-hash: (string-utf8 64),
  carbon-impact: uint, ;; estimated CO2 tons
  biodiversity-score: uint ;; 1-100 impact score
})

;; Alert verification records
(define-map alert-verifications { alert-id: uint, verifier: principal } {
  verified: bool,
  verification-timestamp: uint,
  confidence-level: uint, ;; 1-100
  verification-notes: (string-utf8 500),
  field-visit-required: bool
})

;; Environmental monitor registry
(define-map authorized-monitors principal {
  registered: bool,
  specialization: (string-utf8 100),
  verification-count: uint,
  accuracy-rating: uint, ;; 1-100
  registration-date: uint
})

;; Geographic region tracking
(define-map region-statistics { latitude: int, longitude: int } {
  total-alerts: uint,
  verified-deforestation: uint,
  forest-loss-hectares: uint,
  last-alert-timestamp: uint,
  risk-level: uint ;; 1-5 scale
})

;; Alert categories for classification
(define-map alert-categories (string-utf8 50) uint)

;; Impact assessment data
(define-map environmental-impact uint {
  carbon-emissions: uint,
  species-affected: uint,
  water-impact: uint,
  soil-degradation: uint,
  economic-loss: uint
})

;; Events for transparency and monitoring
(define-private (emit-alert-created (alert-id uint) (reporter principal) (severity uint))
  (print { event: "alert-created", alert-id: alert-id, reporter: reporter, severity: severity, timestamp: stacks-block-height })
)

(define-private (emit-alert-verified (alert-id uint) (verifier principal) (status uint))
  (print { event: "alert-verified", alert-id: alert-id, verifier: verifier, status: status, timestamp: stacks-block-height })
)

(define-private (emit-forest-loss-recorded (alert-id uint) (area uint) (carbon-impact uint))
  (print { event: "forest-loss-recorded", alert-id: alert-id, area: area, carbon-impact: carbon-impact, timestamp: stacks-block-height })
)

;; Read-only functions for data access
(define-read-only (get-alert-details (alert-id uint))
  (map-get? deforestation-alerts alert-id)
)

(define-read-only (get-alert-verification (alert-id uint) (verifier principal))
  (map-get? alert-verifications { alert-id: alert-id, verifier: verifier })
)

(define-read-only (get-monitor-info (monitor principal))
  (map-get? authorized-monitors monitor)
)

(define-read-only (get-region-stats (latitude int) (longitude int))
  (map-get? region-statistics { latitude: latitude, longitude: longitude })
)

(define-read-only (get-system-statistics)
  {
    total-alerts: (var-get total-alerts),
    verified-alerts: (var-get verified-alerts),
    total-forest-loss: (var-get total-forest-loss),
    next-alert-id: (var-get next-alert-id),
    system-active: (var-get system-active),
    verification-required: (var-get verification-required)
  }
)

(define-read-only (calculate-alert-severity (area uint) (forest-type (string-utf8 50)))
  (let ((base-severity (if (>= area u1000) u4
                          (if (>= area u500) u3
                             (if (>= area u200) u2 u1)))))
    (if (is-eq forest-type u"primary")
        (+ base-severity u1)
        base-severity)
  )
)

(define-read-only (is-monitor-authorized (monitor principal))
  (match (get-monitor-info monitor)
    info (get registered info)
    false
  )
)

;; Register environmental monitor
(define-public (register-monitor (specialization (string-utf8 100)))
  (let ((existing-monitor (get-monitor-info tx-sender)))
    (asserts! (is-none existing-monitor) ERR-MONITOR-NOT-REGISTERED)
    (asserts! (> (len specialization) u0) ERR-INVALID-STATUS)
    
    (map-set authorized-monitors tx-sender {
      registered: true,
      specialization: specialization,
      verification-count: u0,
      accuracy-rating: u75, ;; Default rating
      registration-date: stacks-block-height
    })
    
    (print { event: "monitor-registered", monitor: tx-sender, specialization: specialization, timestamp: stacks-block-height })
    
    (ok true)
  )
)

;; Create new deforestation alert
(define-public (create-alert 
                (latitude int)
                (longitude int)
                (area-affected uint)
                (forest-type (string-utf8 50))
                (description (string-utf8 500))
                (satellite-image-hash (string-utf8 64)))
  
  (let ((alert-id (var-get next-alert-id))
        (severity (calculate-alert-severity area-affected forest-type))
        (carbon-impact (/ (* area-affected u200) u100)) ;; Estimate: 2 tons CO2 per hectare
        (verification-deadline (+ stacks-block-height u4320))) ;; 30 days in blocks
    
    ;; Validation checks
    (asserts! (var-get system-active) ERR-NOT-AUTHORIZED)
    (asserts! (>= area-affected MIN-AREA-THRESHOLD) ERR-INVALID-AREA-SIZE)
    (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
    (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
    
    ;; Create alert record
    (map-set deforestation-alerts alert-id {
      reporter: tx-sender,
      latitude: latitude,
      longitude: longitude,
      area-affected: area-affected,
      severity: severity,
      status: STATUS-UNVERIFIED,
      timestamp: stacks-block-height,
      verification-deadline: verification-deadline,
      forest-type: forest-type,
      description: description,
      satellite-image-hash: satellite-image-hash,
      carbon-impact: carbon-impact,
      biodiversity-score: (if (>= severity SEVERITY-HIGH) u75 u50)
    })
    
    ;; Update system counters
    (var-set next-alert-id (+ alert-id u1))
    (var-set total-alerts (+ (var-get total-alerts) u1))
    
    ;; Update regional statistics
    (update-region-stats latitude longitude area-affected)
    
    ;; Emit event
    (emit-alert-created alert-id tx-sender severity)
    
    (ok alert-id)
  )
)

;; Verify deforestation alert
(define-public (verify-alert 
                (alert-id uint)
                (verified bool)
                (confidence-level uint)
                (verification-notes (string-utf8 500))
                (field-visit-required bool))
  
  (let ((alert (unwrap! (get-alert-details alert-id) ERR-ALERT-NOT-FOUND))
        (monitor-info (unwrap! (get-monitor-info tx-sender) ERR-MONITOR-NOT-REGISTERED)))
    
    ;; Authorization checks
    (asserts! (get registered monitor-info) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq (get status alert) STATUS-VERIFIED)) ERR-ALERT-ALREADY-VERIFIED)
    (asserts! (<= confidence-level u100) ERR-INVALID-STATUS)
    
    ;; Record verification
    (map-set alert-verifications { alert-id: alert-id, verifier: tx-sender } {
      verified: verified,
      verification-timestamp: stacks-block-height,
      confidence-level: confidence-level,
      verification-notes: verification-notes,
      field-visit-required: field-visit-required
    })
    
    ;; Update alert status
    (map-set deforestation-alerts alert-id (merge alert {
      status: (if verified STATUS-VERIFIED STATUS-DISPUTED)
    }))
    
    ;; Update statistics if verified
    (if verified
        (begin
          (var-set verified-alerts (+ (var-get verified-alerts) u1))
          (var-set total-forest-loss (+ (var-get total-forest-loss) (get area-affected alert)))
          (emit-forest-loss-recorded alert-id (get area-affected alert) (get carbon-impact alert))
          true)
        true)
    
    ;; Update monitor statistics
    (map-set authorized-monitors tx-sender (merge monitor-info {
      verification-count: (+ (get verification-count monitor-info) u1)
    }))
    
    ;; Emit verification event
    (emit-alert-verified alert-id tx-sender (if verified STATUS-VERIFIED STATUS-DISPUTED))
    
    (ok true)
  )
)

;; Update regional statistics
(define-private (update-region-stats (latitude int) (longitude int) (area uint))
  (let ((current-stats (default-to 
                         { total-alerts: u0, verified-deforestation: u0, 
                           forest-loss-hectares: u0, last-alert-timestamp: u0, risk-level: u1 }
                         (get-region-stats latitude longitude))))
    (map-set region-statistics { latitude: latitude, longitude: longitude }
             (merge current-stats {
               total-alerts: (+ (get total-alerts current-stats) u1),
               last-alert-timestamp: stacks-block-height,
               risk-level: (if (> (+ (get risk-level current-stats) u1) u5) u5 (+ (get risk-level current-stats) u1))
             }))
  )
)

;; Administrative functions
(define-public (set-system-status (active bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set system-active active)
    (ok true)
  )
)

(define-public (set-verification-requirement (required bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set verification-required required)
    (ok true)
  )
)

;; Update alert status (for corrections)
(define-public (update-alert-status (alert-id uint) (new-status uint))
  (let ((alert (unwrap! (get-alert-details alert-id) ERR-ALERT-NOT-FOUND)))
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (is-eq tx-sender (get reporter alert))
                  (is-monitor-authorized tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-status STATUS-RESOLVED) ERR-INVALID-STATUS)
    
    (map-set deforestation-alerts alert-id (merge alert {
      status: new-status
    }))
    
    (print { event: "alert-status-updated", alert-id: alert-id, new-status: new-status, timestamp: stacks-block-height })
    
    (ok true)
  )
)

;; Get alerts by severity level
(define-read-only (get-alerts-by-severity (severity uint))
  (if (<= severity SEVERITY-CRITICAL)
      (ok severity)
      (err ERR-INVALID-SEVERITY)
  )
)

;; Calculate environmental impact
(define-read-only (calculate-environmental-impact (alert-id uint))
  (match (get-alert-details alert-id)
    alert (let ((area (get area-affected alert))
                (carbon (get carbon-impact alert)))
            (ok {
              carbon-emissions: carbon,
              estimated-species-loss: (/ (* area u5) u100), ;; Estimate: 0.05 species per hectare
              water-impact: (/ (* area u300) u100), ;; Estimate: 3 liters per hectare
              economic-loss: (* area u5000) ;; Estimate: $5000 per hectare
            }))
    (err ERR-ALERT-NOT-FOUND)
  )
)

;; Emergency alert function for critical deforestation
(define-public (create-emergency-alert 
                (latitude int)
                (longitude int)
                (area-affected uint)
                (description (string-utf8 500)))
  
  (let ((alert-id (var-get next-alert-id)))
    (asserts! (is-monitor-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= area-affected u1000) ERR-INVALID-AREA-SIZE) ;; Emergency threshold
    
    ;; Create high-priority alert
    (try! (create-alert latitude longitude area-affected u"primary" description u"emergency-satellite-data"))
    
    ;; Auto-verify if from authorized monitor
    (try! (verify-alert alert-id true u95 u"Emergency alert - immediate response required" true))
    
    (print { event: "emergency-alert-created", alert-id: alert-id, area: area-affected, timestamp: stacks-block-height })
    
    (ok alert-id)
  )
)

