;; Aviation Maintenance Scheduler Smart Contract
;; Track aircraft maintenance history, schedule inspections, and ensure regulatory compliance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1))
(define-constant ERR_AIRCRAFT_NOT_FOUND (err u2))
(define-constant ERR_INVALID_MAINTENANCE_TYPE (err u3))
(define-constant ERR_ALREADY_EXISTS (err u4))
(define-constant ERR_INVALID_DATE (err u5))
(define-constant ERR_MAINTENANCE_NOT_FOUND (err u6))
(define-constant ERR_INVALID_INSPECTOR (err u7))
(define-constant ERR_OVERDUE_MAINTENANCE (err u8))

;; Data Variables
(define-data-var next-aircraft-id uint u1)
(define-data-var next-maintenance-id uint u1)
(define-data-var next-inspector-id uint u1)

;; Data Maps
(define-map Aircraft 
  { aircraft-id: uint }
  { 
    tail-number: (string-ascii 16),
    aircraft-type: (string-ascii 32),
    manufacturer: (string-ascii 32),
    year-manufactured: uint,
    owner: principal,
    flight-hours: uint,
    last-inspection-date: uint,
    next-inspection-due: uint,
    airworthiness-certificate: (string-ascii 64),
    registration-date: uint,
    status: (string-ascii 16)
  }
)

(define-map MaintenanceRecords 
  { maintenance-id: uint }
  {
    aircraft-id: uint,
    maintenance-type: (string-ascii 32),
    description: (string-ascii 256),
    mechanic: principal,
    inspector-id: uint,
    maintenance-date: uint,
    flight-hours-at-maintenance: uint,
    parts-replaced: (list 10 (string-ascii 64)),
    cost: uint,
    next-maintenance-due: uint,
    compliance-notes: (string-ascii 256),
    status: (string-ascii 16)
  }
)

(define-map CertifiedInspectors
  { inspector-id: uint }
  {
    inspector-address: principal,
    name: (string-ascii 64),
    certification-number: (string-ascii 32),
    certification-expiry: uint,
    specializations: (list 5 (string-ascii 32)),
    active: bool
  }
)

(define-map MaintenanceSchedule
  { aircraft-id: uint, schedule-type: (string-ascii 16) }
  {
    interval-hours: uint,
    interval-days: uint,
    last-completed: uint,
    next-due-date: uint,
    priority: uint,
    regulatory-requirement: bool
  }
)

(define-map ComplianceStatus
  { aircraft-id: uint }
  {
    airworthiness-valid: bool,
    inspection-current: bool,
    maintenance-current: bool,
    last-compliance-check: uint,
    violations: (list 5 (string-ascii 128)),
    compliance-score: uint
  }
)

;; Private Functions
(define-private (is-authorized (user principal))
  (or (is-eq user CONTRACT_OWNER)
      (is-some (map-get? CertifiedInspectors { inspector-id: (default-to u0 (get-inspector-id-by-address user)) })))
)

(define-private (get-inspector-id-by-address (inspector principal))
  (fold check-inspector-address (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) none)
)

(define-private (check-inspector-address (id uint) (current (optional uint)))
  (if (is-some current)
    current
    (match (map-get? CertifiedInspectors { inspector-id: id })
      inspector-data (if (is-eq (get inspector-address inspector-data) tx-sender)
                        (some id)
                        none)
      none
    )
  )
)

(define-private (calculate-next-maintenance (maintenance-type (string-ascii 32)) (current-hours uint))
  (if (is-eq maintenance-type "annual-inspection")
    (+ current-hours u8760) ;; 1 year in hours (approximate)
    (if (is-eq maintenance-type "100-hour")
      (+ current-hours u100)
      (if (is-eq maintenance-type "50-hour")
        (+ current-hours u50)
        (+ current-hours u25) ;; default 25-hour check
      )
    )
  )
)

(define-private (update-compliance-status (aircraft-id uint))
  (let (
    (aircraft-data (unwrap-panic (map-get? Aircraft { aircraft-id: aircraft-id })))
    (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    (inspection-current (> (get next-inspection-due aircraft-data) current-time))
  )
    (map-set ComplianceStatus
      { aircraft-id: aircraft-id }
      {
        airworthiness-valid: true,
        inspection-current: inspection-current,
        maintenance-current: inspection-current,
        last-compliance-check: current-time,
        violations: (list),
        compliance-score: (if inspection-current u100 u60)
      }
    )
  )
)

;; Public Functions

;; Register Aircraft
(define-public (register-aircraft 
  (tail-number (string-ascii 16))
  (aircraft-type (string-ascii 32))
  (manufacturer (string-ascii 32))
  (year-manufactured uint)
  (airworthiness-certificate (string-ascii 64))
)
  (let (
    (aircraft-id (var-get next-aircraft-id))
    (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (map-set Aircraft
      { aircraft-id: aircraft-id }
      {
        tail-number: tail-number,
        aircraft-type: aircraft-type,
        manufacturer: manufacturer,
        year-manufactured: year-manufactured,
        owner: tx-sender,
        flight-hours: u0,
        last-inspection-date: current-time,
        next-inspection-due: (+ current-time u31536000), ;; 1 year from now
        airworthiness-certificate: airworthiness-certificate,
        registration-date: current-time,
        status: "active"
      }
    )
    (var-set next-aircraft-id (+ aircraft-id u1))
    (update-compliance-status aircraft-id)
    (ok aircraft-id)
  )
)

;; Register Certified Inspector
(define-public (register-inspector
  (name (string-ascii 64))
  (certification-number (string-ascii 32))
  (certification-expiry uint)
  (specializations (list 5 (string-ascii 32)))
)
  (let (
    (inspector-id (var-get next-inspector-id))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set CertifiedInspectors
      { inspector-id: inspector-id }
      {
        inspector-address: tx-sender,
        name: name,
        certification-number: certification-number,
        certification-expiry: certification-expiry,
        specializations: specializations,
        active: true
      }
    )
    (var-set next-inspector-id (+ inspector-id u1))
    (ok inspector-id)
  )
)

;; Record Maintenance Activity
(define-public (record-maintenance
  (aircraft-id uint)
  (maintenance-type (string-ascii 32))
  (description (string-ascii 256))
  (parts-replaced (list 10 (string-ascii 64)))
  (cost uint)
  (compliance-notes (string-ascii 256))
)
  (let (
    (maintenance-id (var-get next-maintenance-id))
    (aircraft-data (unwrap! (map-get? Aircraft { aircraft-id: aircraft-id }) ERR_AIRCRAFT_NOT_FOUND))
    (inspector-id (unwrap! (get-inspector-id-by-address tx-sender) ERR_INVALID_INSPECTOR))
    (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    (current-hours (get flight-hours aircraft-data))
    (next-due (calculate-next-maintenance maintenance-type current-hours))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (map-set MaintenanceRecords
      { maintenance-id: maintenance-id }
      {
        aircraft-id: aircraft-id,
        maintenance-type: maintenance-type,
        description: description,
        mechanic: tx-sender,
        inspector-id: inspector-id,
        maintenance-date: current-time,
        flight-hours-at-maintenance: current-hours,
        parts-replaced: parts-replaced,
        cost: cost,
        next-maintenance-due: next-due,
        compliance-notes: compliance-notes,
        status: "completed"
      }
    )
    ;; Update aircraft data
    (map-set Aircraft
      { aircraft-id: aircraft-id }
      (merge aircraft-data {
        last-inspection-date: current-time,
        next-inspection-due: (+ current-time u31536000)
      })
    )
    (var-set next-maintenance-id (+ maintenance-id u1))
    (update-compliance-status aircraft-id)
    (ok maintenance-id)
  )
)

;; Update Flight Hours
(define-public (update-flight-hours (aircraft-id uint) (new-hours uint))
  (let (
    (aircraft-data (unwrap! (map-get? Aircraft { aircraft-id: aircraft-id }) ERR_AIRCRAFT_NOT_FOUND))
  )
    (asserts! (or (is-eq tx-sender (get owner aircraft-data)) (is-authorized tx-sender)) ERR_UNAUTHORIZED)
    (map-set Aircraft
      { aircraft-id: aircraft-id }
      (merge aircraft-data { flight-hours: new-hours })
    )
    (update-compliance-status aircraft-id)
    (ok true)
  )
)

;; Schedule Maintenance
(define-public (schedule-maintenance
  (aircraft-id uint)
  (schedule-type (string-ascii 16))
  (interval-hours uint)
  (interval-days uint)
  (priority uint)
  (regulatory-requirement bool)
)
  (let (
    (aircraft-data (unwrap! (map-get? Aircraft { aircraft-id: aircraft-id }) ERR_AIRCRAFT_NOT_FOUND))
    (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (map-set MaintenanceSchedule
      { aircraft-id: aircraft-id, schedule-type: schedule-type }
      {
        interval-hours: interval-hours,
        interval-days: interval-days,
        last-completed: current-time,
        next-due-date: (+ current-time (* interval-days u86400)), ;; days to seconds
        priority: priority,
        regulatory-requirement: regulatory-requirement
      }
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get Aircraft Information
(define-read-only (get-aircraft (aircraft-id uint))
  (map-get? Aircraft { aircraft-id: aircraft-id })
)

;; Get Maintenance Record
(define-read-only (get-maintenance-record (maintenance-id uint))
  (map-get? MaintenanceRecords { maintenance-id: maintenance-id })
)

;; Get Inspector Information
(define-read-only (get-inspector (inspector-id uint))
  (map-get? CertifiedInspectors { inspector-id: inspector-id })
)

;; Get Compliance Status
(define-read-only (get-compliance-status (aircraft-id uint))
  (map-get? ComplianceStatus { aircraft-id: aircraft-id })
)

;; Get Maintenance Schedule
(define-read-only (get-maintenance-schedule (aircraft-id uint) (schedule-type (string-ascii 16)))
  (map-get? MaintenanceSchedule { aircraft-id: aircraft-id, schedule-type: schedule-type })
)

;; Check if Maintenance is Due
(define-read-only (is-maintenance-due (aircraft-id uint))
  (match (map-get? Aircraft { aircraft-id: aircraft-id })
    aircraft-data 
    (let (
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
      (>= current-time (get next-inspection-due aircraft-data))
    )
    false
  )
)

;; Get Aircraft Count
(define-read-only (get-aircraft-count)
  (- (var-get next-aircraft-id) u1)
)

;; Get Maintenance Count
(define-read-only (get-maintenance-count)
  (- (var-get next-maintenance-id) u1)
)

;; Get Inspector Count
(define-read-only (get-inspector-count)
  (- (var-get next-inspector-id) u1)
)


;; title: maintenance-scheduler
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

