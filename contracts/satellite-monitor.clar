;; Deforest Satellite Monitor - Satellite Data Processing and Monitoring Station Management
;; Manages satellite data feeds, image processing, monitoring stations, and automated alert generation

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-STATION-NOT-FOUND (err u201))
(define-constant ERR-INVALID-COORDINATES (err u202))
(define-constant ERR-STATION-ALREADY-EXISTS (err u203))
(define-constant ERR-INVALID-IMAGE-DATA (err u204))
(define-constant ERR-PROCESSING-FAILED (err u205))
(define-constant ERR-INSUFFICIENT-COVERAGE (err u206))
(define-constant ERR-INVALID-THRESHOLD (err u207))
(define-constant ERR-STATION-OFFLINE (err u208))
(define-constant ERR-DATA-OUTDATED (err u209))

;; System constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-STATIONS u1000)
(define-constant MIN-COVERAGE-AREA u10000) ;; 100km^2 minimum
(define-constant DATA-FRESHNESS-THRESHOLD u144) ;; 24 hours in blocks
(define-constant DEFORESTATION-THRESHOLD u25) ;; 25% forest loss threshold

;; Satellite data source types
(define-constant SATELLITE-LANDSAT u1)
(define-constant SATELLITE-SENTINEL u2)
(define-constant SATELLITE-MODIS u3)
(define-constant SATELLITE-SPOT u4)

;; Station status codes
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-MAINTENANCE u2)
(define-constant STATUS-OFFLINE u3)
(define-constant STATUS-ERROR u4)

;; Processing status for satellite data
(define-constant PROCESSING-QUEUED u1)
(define-constant PROCESSING-IN_PROGRESS u2)
(define-constant PROCESSING-COMPLETED u3)
(define-constant PROCESSING-FAILED u4)

;; System configuration
(define-data-var next-station-id uint u1)
(define-data-var total-stations uint u0)
(define-data-var active-stations uint u0)
(define-data-var system-enabled bool true)
(define-data-var auto-alert-generation bool true)
(define-data-var processing-queue-size uint u0)

;; Monitoring station registry
(define-map monitoring-stations uint {
  operator: principal,
  station-name: (string-utf8 100),
  latitude: int,
  longitude: int,
  coverage-radius: uint, ;; in meters
  satellite-sources: (list 5 uint), ;; supported satellite types
  status: uint,
  last-data-update: uint,
  processing-capacity: uint,
  uptime-percentage: uint,
  total-images-processed: uint,
  alerts-generated: uint
})

;; Satellite image data registry
(define-map satellite-images (string-utf8 64) {
  station-id: uint,
  satellite-type: uint,
  capture-timestamp: uint,
  processing-status: uint,
  latitude: int,
  longitude: int,
  image-hash: (string-utf8 64),
  resolution: uint, ;; meters per pixel
  cloud-coverage: uint, ;; percentage
  forest-coverage: uint, ;; percentage
  deforestation-detected: bool,
  confidence-score: uint ;; 1-100
})

;; Automated analysis results
(define-map analysis-results { image-id: (string-utf8 64), analysis-type: uint } {
  processing-timestamp: uint,
  forest-loss-area: uint,
  vegetation-index: uint, ;; NDVI * 100
  change-detected: bool,
  severity-score: uint,
  recommended-action: uint,
  human-verification-required: bool
})

;; Station performance metrics
(define-map station-metrics { station-id: uint, date: uint } {
  images-processed: uint,
  processing-time-avg: uint, ;; seconds
  accuracy-rate: uint, ;; percentage
  alerts-generated: uint,
  uptime-minutes: uint
})

;; Coverage area mapping
(define-map coverage-areas { lat-zone: int, lon-zone: int } {
  primary-station: uint,
  backup-stations: (list 3 uint),
  coverage-quality: uint, ;; 1-100 scale
  last-monitored: uint
})

;; Data processing queue
(define-map processing-queue uint {
  image-id: (string-utf8 64),
  station-id: uint,
  priority: uint,
  queued-timestamp: uint,
  estimated-completion: uint
})

;; Events for system monitoring
(define-private (emit-station-registered (station-id uint) (operator principal) (station-name (string-utf8 100)))
  (print { event: "station-registered", station-id: station-id, operator: operator, name: station-name, timestamp: stacks-block-height })
)

(define-private (emit-image-processed (image-id (string-utf8 64)) (station-id uint) (deforestation-detected bool))
  (print { event: "image-processed", image-id: image-id, station-id: station-id, deforestation: deforestation-detected, timestamp: stacks-block-height })
)

(define-private (emit-alert-generated (image-id (string-utf8 64)) (station-id uint) (severity uint))
  (print { event: "alert-generated", image-id: image-id, station-id: station-id, severity: severity, timestamp: stacks-block-height })
)

(define-private (emit-station-status-changed (station-id uint) (old-status uint) (new-status uint))
  (print { event: "station-status-changed", station-id: station-id, old-status: old-status, new-status: new-status, timestamp: stacks-block-height })
)

;; Read-only functions
(define-read-only (get-station-info (station-id uint))
  (map-get? monitoring-stations station-id)
)

(define-read-only (get-image-data (image-id (string-utf8 64)))
  (map-get? satellite-images image-id)
)

(define-read-only (get-analysis-result (image-id (string-utf8 64)) (analysis-type uint))
  (map-get? analysis-results { image-id: image-id, analysis-type: analysis-type })
)

(define-read-only (get-station-metrics (station-id uint) (date uint))
  (map-get? station-metrics { station-id: station-id, date: date })
)

(define-read-only (get-coverage-info (lat-zone int) (lon-zone int))
  (map-get? coverage-areas { lat-zone: lat-zone, lon-zone: lon-zone })
)

(define-read-only (get-system-status)
  {
    total-stations: (var-get total-stations),
    active-stations: (var-get active-stations),
    processing-queue-size: (var-get processing-queue-size),
    system-enabled: (var-get system-enabled),
    auto-alert-generation: (var-get auto-alert-generation)
  }
)

(define-read-only (is-station-authorized (station-id uint) (operator principal))
  (match (get-station-info station-id)
    station (is-eq (get operator station) operator)
    false
  )
)

(define-read-only (calculate-coverage-overlap (lat1 int) (lon1 int) (radius1 uint) (lat2 int) (lon2 int) (radius2 uint))
  ;; Simplified distance calculation for coverage overlap
  (let ((lat-diff (to-uint (if (> lat1 lat2) (- lat1 lat2) (- lat2 lat1))))
        (lon-diff (to-uint (if (> lon1 lon2) (- lon1 lon2) (- lon2 lon1)))))
    (let ((distance-approx (+ lat-diff lon-diff))) ;; Simplified Manhattan distance
      (> (+ radius1 radius2) distance-approx)
    )
  )
)

;; Register new monitoring station
(define-public (register-monitoring-station 
                (station-name (string-utf8 100))
                (latitude int)
                (longitude int)
                (coverage-radius uint)
                (satellite-sources (list 5 uint))
                (processing-capacity uint))
  
  (let ((station-id (var-get next-station-id)))
    
    ;; Validation checks
    (asserts! (var-get system-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (< (var-get total-stations) MAX-STATIONS) ERR-STATION-ALREADY-EXISTS)
    (asserts! (>= coverage-radius MIN-COVERAGE-AREA) ERR-INSUFFICIENT-COVERAGE)
    (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
    (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
    (asserts! (> processing-capacity u0) ERR-INVALID-THRESHOLD)
    
    ;; Create station record
    (map-set monitoring-stations station-id {
      operator: tx-sender,
      station-name: station-name,
      latitude: latitude,
      longitude: longitude,
      coverage-radius: coverage-radius,
      satellite-sources: satellite-sources,
      status: STATUS-ACTIVE,
      last-data-update: stacks-block-height,
      processing-capacity: processing-capacity,
      uptime-percentage: u100,
      total-images-processed: u0,
      alerts-generated: u0
    })
    
    ;; Update system counters
    (var-set next-station-id (+ station-id u1))
    (var-set total-stations (+ (var-get total-stations) u1))
    (var-set active-stations (+ (var-get active-stations) u1))
    
    ;; Setup coverage area mapping
    (setup-coverage-mapping station-id latitude longitude coverage-radius)
    
    ;; Emit registration event
    (emit-station-registered station-id tx-sender station-name)
    
    (ok station-id)
  )
)

;; Process satellite image data
(define-public (process-satellite-image 
                (image-id (string-utf8 64))
                (station-id uint)
                (satellite-type uint)
                (latitude int)
                (longitude int)
                (image-hash (string-utf8 64))
                (resolution uint)
                (cloud-coverage uint))
  
  (let ((station (unwrap! (get-station-info station-id) ERR-STATION-NOT-FOUND)))
    
    ;; Authorization and validation checks
    (asserts! (is-station-authorized station-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status station) STATUS-ACTIVE) ERR-STATION-OFFLINE)
    (asserts! (<= cloud-coverage u30) ERR-INVALID-IMAGE-DATA) ;; Max 30% cloud coverage
    (asserts! (>= resolution u1) ERR-INVALID-IMAGE-DATA)
    (asserts! (> (len image-hash) u0) ERR-INVALID-IMAGE-DATA)
    
    ;; Store image data
    (map-set satellite-images image-id {
      station-id: station-id,
      satellite-type: satellite-type,
      capture-timestamp: stacks-block-height,
      processing-status: PROCESSING-IN_PROGRESS,
      latitude: latitude,
      longitude: longitude,
      image-hash: image-hash,
      resolution: resolution,
      cloud-coverage: cloud-coverage,
      forest-coverage: u0, ;; To be calculated
      deforestation-detected: false, ;; To be determined
      confidence-score: u0 ;; To be calculated
    })
    
    ;; Add to processing queue
    (queue-image-processing image-id station-id)
    
    ;; Update station metrics
    (update-station-processing-count station-id)
    
    (ok true)
  )
)

;; Complete image analysis and generate alerts if needed
(define-public (complete-image-analysis 
                (image-id (string-utf8 64))
                (forest-coverage uint)
                (deforestation-detected bool)
                (confidence-score uint)
                (vegetation-index uint))
  
  (let ((image-data (unwrap! (get-image-data image-id) ERR-INVALID-IMAGE-DATA))
        (station-id (get station-id image-data)))
    
    ;; Authorization check
    (asserts! (is-station-authorized station-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get processing-status image-data) PROCESSING-IN_PROGRESS) ERR-PROCESSING-FAILED)
    (asserts! (<= confidence-score u100) ERR-INVALID-THRESHOLD)
    (asserts! (<= forest-coverage u100) ERR-INVALID-THRESHOLD)
    
    ;; Update image data with analysis results
    (map-set satellite-images image-id (merge image-data {
      processing-status: PROCESSING-COMPLETED,
      forest-coverage: forest-coverage,
      deforestation-detected: deforestation-detected,
      confidence-score: confidence-score
    }))
    
    ;; Store detailed analysis results
    (map-set analysis-results { image-id: image-id, analysis-type: u1 } {
      processing-timestamp: stacks-block-height,
      forest-loss-area: (if deforestation-detected (/ (* forest-coverage u100) confidence-score) u0),
      vegetation-index: vegetation-index,
      change-detected: deforestation-detected,
      severity-score: (calculate-severity-score forest-coverage confidence-score),
      recommended-action: (if deforestation-detected u3 u1), ;; 3=immediate, 1=monitor
      human-verification-required: (< confidence-score u80)
    })
    
    ;; Generate alert if deforestation detected and auto-generation enabled
    (if (and deforestation-detected (var-get auto-alert-generation))
        (begin
          (unwrap-panic (generate-deforestation-alert image-id station-id))
          (emit-alert-generated image-id station-id (calculate-severity-score forest-coverage confidence-score))
          true)
        true)
    
    ;; Remove from processing queue
    (remove-from-processing-queue image-id)
    
    ;; Emit processing completion event
    (emit-image-processed image-id station-id deforestation-detected)
    
    (ok true)
  )
)

;; Update station status
(define-public (update-station-status (station-id uint) (new-status uint))
  (let ((station (unwrap! (get-station-info station-id) ERR-STATION-NOT-FOUND))
        (old-status (get status station)))
    
    ;; Authorization check
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (is-station-authorized station-id tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-status STATUS-ERROR) ERR-INVALID-THRESHOLD)
    
    ;; Update station status
    (map-set monitoring-stations station-id (merge station {
      status: new-status,
      last-data-update: stacks-block-height
    }))
    
    ;; Update active station count
    (if (and (is-eq old-status STATUS-ACTIVE) (not (is-eq new-status STATUS-ACTIVE)))
        (var-set active-stations (- (var-get active-stations) u1))
        (if (and (not (is-eq old-status STATUS-ACTIVE)) (is-eq new-status STATUS-ACTIVE))
            (var-set active-stations (+ (var-get active-stations) u1))
            true))
    
    ;; Emit status change event
    (emit-station-status-changed station-id old-status new-status)
    
    (ok true)
  )
)

;; Private helper functions
(define-private (setup-coverage-mapping (station-id uint) (latitude int) (longitude int) (radius uint))
  ;; Simplified coverage zone calculation
  (let ((lat-zone (/ latitude 1000000))
        (lon-zone (/ longitude 1000000)))
    (map-set coverage-areas { lat-zone: lat-zone, lon-zone: lon-zone } {
      primary-station: station-id,
      backup-stations: (list),
      coverage-quality: u100,
      last-monitored: stacks-block-height
    })
  )
)

(define-private (queue-image-processing (image-id (string-utf8 64)) (station-id uint))
  (let ((queue-id (var-get processing-queue-size)))
    (map-set processing-queue queue-id {
      image-id: image-id,
      station-id: station-id,
      priority: u50, ;; Default priority
      queued-timestamp: stacks-block-height,
      estimated-completion: (+ stacks-block-height u144) ;; 24 hours estimate
    })
    (var-set processing-queue-size (+ queue-id u1))
  )
)

(define-private (remove-from-processing-queue (image-id (string-utf8 64)))
  ;; Simplified queue removal (in practice would need more sophisticated queue management)
  (var-set processing-queue-size (- (var-get processing-queue-size) u1))
)

(define-private (update-station-processing-count (station-id uint))
  (match (get-station-info station-id)
    station (map-set monitoring-stations station-id (merge station {
              total-images-processed: (+ (get total-images-processed station) u1),
              last-data-update: stacks-block-height
            }))
    false
  )
)

(define-private (calculate-severity-score (forest-coverage uint) (confidence-score uint))
  ;; Calculate severity based on forest loss and confidence
  (let ((loss-percentage (- u100 forest-coverage)))
    (if (>= loss-percentage u50)
        u4 ;; Critical
        (if (>= loss-percentage u25)
            u3 ;; High
            (if (>= loss-percentage u10)
                u2 ;; Medium
                u1))) ;; Low
  )
)

(define-private (generate-deforestation-alert (image-id (string-utf8 64)) (station-id uint))
  ;; This would integrate with the alert-registry contract in a real implementation
  ;; For now, just update station alert count
  (match (get-station-info station-id)
    station (begin
              (map-set monitoring-stations station-id (merge station {
                alerts-generated: (+ (get alerts-generated station) u1)
              }))
              (ok true))
    (err ERR-STATION-NOT-FOUND)
  )
)

;; Administrative functions
(define-public (set-system-enabled (enabled bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set system-enabled enabled)
    (ok true)
  )
)

(define-public (set-auto-alert-generation (enabled bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set auto-alert-generation enabled)
    (ok true)
  )
)

;; Get processing queue status
(define-read-only (get-processing-queue-status)
  {
    queue-size: (var-get processing-queue-size),
    estimated-processing-time: (* (var-get processing-queue-size) u144) ;; Rough estimate
  }
)

;; Get station performance summary
(define-read-only (get-station-performance (station-id uint))
  (match (get-station-info station-id)
    station (ok {
              uptime-percentage: (get uptime-percentage station),
              total-processed: (get total-images-processed station),
              alerts-generated: (get alerts-generated station),
              last-update: (get last-data-update station),
              status: (get status station)
            })
    (err ERR-STATION-NOT-FOUND)
  )
)

