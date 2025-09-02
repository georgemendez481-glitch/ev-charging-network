
;; title: ev-charging-station
;; version: 1.0.0
;; summary: Electric Vehicle Charging Network Management Platform
;; description: A comprehensive charging station management system with availability tracking, payment processing, and grid load balancing

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-STATION-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-FUNDS (err u102))
(define-constant ERR-STATION-OCCUPIED (err u103))
(define-constant ERR-INVALID-PARAMETERS (err u104))
(define-constant ERR-SESSION-NOT-FOUND (err u105))
(define-constant ERR-GRID-OVERLOAD (err u106))

(define-constant STATION-STATUS-AVAILABLE u1)
(define-constant STATION-STATUS-OCCUPIED u2)
(define-constant STATION-STATUS-MAINTENANCE u3)

;; Data Variables
(define-data-var contract-owner principal tx-sender)
(define-data-var next-station-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var total-grid-load uint u0)
(define-data-var max-grid-capacity uint u1000) ;; in kW

;; Data Maps
(define-map charging-stations
  { station-id: uint }
  {
    owner: principal,
    location: (string-ascii 100),
    power-rating: uint, ;; in kW
    status: uint,
    hourly-rate: uint, ;; in microSTX per hour
    current-session: (optional uint)
  }
)

(define-map charging-sessions
  { session-id: uint }
  {
    station-id: uint,
    user: principal,
    start-time: uint,
    end-time: (optional uint),
    energy-consumed: uint, ;; in kWh
    total-cost: uint
  }
)

(define-map user-balances
  { user: principal }
  { balance: uint }
)

(define-map station-operators
  { operator: principal }
  { authorized: bool }
)

;; Authorization Functions
(define-private (is-contract-owner (caller principal))
  (is-eq caller (var-get contract-owner))
)

(define-private (is-authorized-operator (caller principal))
  (default-to false (get authorized (map-get? station-operators { operator: caller })))
)

;; Public Functions

;; Register a new charging station
(define-public (register-station (location (string-ascii 100)) (power-rating uint) (hourly-rate uint))
  (let
    (
      (station-id (var-get next-station-id))
      (caller tx-sender)
    )
    (asserts! (> power-rating u0) ERR-INVALID-PARAMETERS)
    (asserts! (> hourly-rate u0) ERR-INVALID-PARAMETERS)
    
    (map-set charging-stations
      { station-id: station-id }
      {
        owner: caller,
        location: location,
        power-rating: power-rating,
        status: STATION-STATUS-AVAILABLE,
        hourly-rate: hourly-rate,
        current-session: none
      }
    )
    
    (var-set next-station-id (+ station-id u1))
    (ok station-id)
  )
)

;; Update station status (maintenance, available, etc.)
(define-public (update-station-status (station-id uint) (new-status uint))
  (let
    (
      (station (unwrap! (map-get? charging-stations { station-id: station-id }) ERR-STATION-NOT-FOUND))
      (caller tx-sender)
    )
    (asserts! (or (is-eq caller (get owner station)) (is-contract-owner caller)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq new-status STATION-STATUS-AVAILABLE) 
                  (is-eq new-status STATION-STATUS-MAINTENANCE)) ERR-INVALID-PARAMETERS)
    
    (map-set charging-stations
      { station-id: station-id }
      (merge station { status: new-status })
    )
    
    (ok true)
  )
)

;; Add funds to user balance
(define-public (add-funds (amount uint))
  (let
    (
      (caller tx-sender)
      (current-balance (default-to u0 (get balance (map-get? user-balances { user: caller }))))
    )
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    (map-set user-balances
      { user: caller }
      { balance: (+ current-balance amount) }
    )
    
    (ok (+ current-balance amount))
  )
)

;; Start a charging session
(define-public (start-charging (station-id uint))
  (let
    (
      (station (unwrap! (map-get? charging-stations { station-id: station-id }) ERR-STATION-NOT-FOUND))
      (session-id (var-get next-session-id))
      (caller tx-sender)
      (current-grid-load (var-get total-grid-load))
      (max-capacity (var-get max-grid-capacity))
      (power-rating (get power-rating station))
    )
    
    (asserts! (is-eq (get status station) STATION-STATUS-AVAILABLE) ERR-STATION-OCCUPIED)
    (asserts! (is-none (get current-session station)) ERR-STATION-OCCUPIED)
    (asserts! (<= (+ current-grid-load power-rating) max-capacity) ERR-GRID-OVERLOAD)
    
    ;; Create charging session
    (map-set charging-sessions
      { session-id: session-id }
      {
        station-id: station-id,
        user: caller,
        start-time: stacks-block-height,
        end-time: none,
        energy-consumed: u0,
        total-cost: u0
      }
    )
    
    ;; Update station status
    (map-set charging-stations
      { station-id: station-id }
      (merge station {
        status: STATION-STATUS-OCCUPIED,
        current-session: (some session-id)
      })
    )
    
    ;; Update grid load
    (var-set total-grid-load (+ current-grid-load power-rating))
    (var-set next-session-id (+ session-id u1))
    
    (ok session-id)
  )
)

;; End a charging session
(define-public (end-charging (session-id uint) (energy-consumed uint))
  (let
    (
      (session (unwrap! (map-get? charging-sessions { session-id: session-id }) ERR-SESSION-NOT-FOUND))
      (station-id (get station-id session))
      (station (unwrap! (map-get? charging-stations { station-id: station-id }) ERR-STATION-NOT-FOUND))
      (caller tx-sender)
      (session-user (get user session))
      (hourly-rate (get hourly-rate station))
      (duration (- stacks-block-height (get start-time session)))
      (total-cost (* hourly-rate duration))
      (current-balance (default-to u0 (get balance (map-get? user-balances { user: session-user }))))
      (power-rating (get power-rating station))
    )
    
    (asserts! (or (is-eq caller session-user) (is-eq caller (get owner station))) ERR-NOT-AUTHORIZED)
    (asserts! (>= current-balance total-cost) ERR-INSUFFICIENT-FUNDS)
    
    ;; Update session
    (map-set charging-sessions
      { session-id: session-id }
      (merge session {
        end-time: (some stacks-block-height),
        energy-consumed: energy-consumed,
        total-cost: total-cost
      })
    )
    
    ;; Update station status
    (map-set charging-stations
      { station-id: station-id }
      (merge station {
        status: STATION-STATUS-AVAILABLE,
        current-session: none
      })
    )
    
    ;; Process payment
    (map-set user-balances
      { user: session-user }
      { balance: (- current-balance total-cost) }
    )
    
    ;; Update grid load
    (var-set total-grid-load (- (var-get total-grid-load) power-rating))
    
    ;; Transfer payment to station owner
    (try! (as-contract (stx-transfer? total-cost tx-sender (get owner station))))
    
    (ok total-cost)
  )
)

;; Authorize a station operator
(define-public (authorize-operator (operator principal))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    
    (map-set station-operators
      { operator: operator }
      { authorized: true }
    )
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get station information
(define-read-only (get-station (station-id uint))
  (map-get? charging-stations { station-id: station-id })
)

;; Get session information
(define-read-only (get-session (session-id uint))
  (map-get? charging-sessions { session-id: session-id })
)

;; Get user balance
(define-read-only (get-user-balance (user principal))
  (default-to u0 (get balance (map-get? user-balances { user: user })))
)

;; Get available stations (simplified - returns total count)
(define-read-only (get-available-stations-count)
  (var-get next-station-id)
)

;; Get current grid load
(define-read-only (get-grid-load)
  {
    current-load: (var-get total-grid-load),
    max-capacity: (var-get max-grid-capacity),
    available-capacity: (- (var-get max-grid-capacity) (var-get total-grid-load))
  }
)

;; Check if station is available
(define-read-only (is-station-available (station-id uint))
  (match (map-get? charging-stations { station-id: station-id })
    station (is-eq (get status station) STATION-STATUS-AVAILABLE)
    false
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)
