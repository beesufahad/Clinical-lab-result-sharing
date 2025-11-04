;; Lab Result Coordinator Contract
;; Share lab results securely, verify provider credentials, maintain patient privacy,
;; track result delivery, and ensure data accuracy

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-result-not-found (err u102))
(define-constant err-provider-not-verified (err u103))
(define-constant err-no-patient-consent (err u104))
(define-constant err-already-delivered (err u105))
(define-constant err-invalid-data (err u106))
(define-constant err-access-denied (err u107))
(define-constant err-expired-credentials (err u108))
(define-constant err-result-already-exists (err u109))

;; Data Variables
(define-data-var result-counter uint u0)
(define-data-var delivery-counter uint u0)
(define-data-var access-log-counter uint u0)

;; Data Maps

;; Provider Registry - stores verified healthcare providers
(define-map providers
  principal
  {
    name: (string-ascii 100),
    provider-type: (string-ascii 30),
    license-number: (string-ascii 50),
    verified: bool,
    registration-date: uint,
    credential-expiry: uint,
    active: bool
  }
)

;; Lab Results - stores lab test results
(define-map lab-results
  uint
  {
    patient-id: (string-ascii 64),
    test-type: (string-ascii 50),
    result-hash: (string-ascii 64),
    lab-facility: principal,
    test-date: uint,
    created-at: uint,
    critical: bool,
    verified: bool
  }
)

;; Patient Consents - manages patient consent for data sharing
(define-map patient-consents
  { patient-id: (string-ascii 64), provider: principal }
  {
    consent-given: bool,
    consent-date: uint,
    expiry-date: uint,
    purpose: (string-ascii 100)
  }
)

;; Result Deliveries - tracks result delivery to providers
(define-map deliveries
  uint
  {
    result-id: uint,
    recipient: principal,
    delivered-at: uint,
    acknowledged: bool,
    acknowledgment-date: uint,
    delivery-method: (string-ascii 20)
  }
)

;; Access Logs - audit trail of all data access
(define-map access-logs
  uint
  {
    result-id: uint,
    accessor: principal,
    access-time: uint,
    access-type: (string-ascii 20),
    purpose: (string-ascii 100),
    ip-hash: (string-ascii 64)
  }
)

;; Result Amendments - tracks corrections and updates
(define-map amendments
  { result-id: uint, amendment-number: uint }
  {
    amendment-reason: (string-ascii 200),
    amended-by: principal,
    amendment-date: uint,
    new-result-hash: (string-ascii 64)
  }
)

;; Quality Control - validation and verification records
(define-map quality-checks
  uint
  {
    result-id: uint,
    checked-by: principal,
    check-date: uint,
    passed: bool,
    notes: (string-ascii 200)
  }
)

;; Read-only functions

(define-read-only (get-provider (provider principal))
  (map-get? providers provider)
)

(define-read-only (get-result (result-id uint))
  (map-get? lab-results result-id)
)

(define-read-only (get-patient-consent (patient (string-ascii 64)) (provider principal))
  (map-get? patient-consents { patient-id: patient, provider: provider })
)

(define-read-only (get-delivery (delivery-id uint))
  (map-get? deliveries delivery-id)
)

(define-read-only (get-access-log (log-id uint))
  (map-get? access-logs log-id)
)

(define-read-only (get-amendment (result-id uint) (amendment-num uint))
  (map-get? amendments { result-id: result-id, amendment-number: amendment-num })
)

(define-read-only (get-quality-check (check-id uint))
  (map-get? quality-checks check-id)
)

(define-read-only (is-provider-verified (provider principal))
  (match (map-get? providers provider)
    provider-data 
      (and 
        (get verified provider-data) 
        (get active provider-data)
        (> (get credential-expiry provider-data) block-height)
      )
    false
  )
)

(define-read-only (has-patient-consent (patient (string-ascii 64)) (provider principal))
  (match (map-get? patient-consents { patient-id: patient, provider: provider })
    consent-data
      (and
        (get consent-given consent-data)
        (> (get expiry-date consent-data) block-height)
      )
    false
  )
)

(define-read-only (get-result-counter)
  (var-get result-counter)
)

(define-read-only (get-delivery-counter)
  (var-get delivery-counter)
)

(define-read-only (get-access-log-counter)
  (var-get access-log-counter)
)

;; Public functions

;; Register a healthcare provider
(define-public (register-provider
    (provider principal)
    (name (string-ascii 100))
    (provider-type (string-ascii 30))
    (license (string-ascii 50))
    (expiry uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> expiry block-height) err-invalid-data)
    (ok (map-set providers provider {
      name: name,
      provider-type: provider-type,
      license-number: license,
      verified: true,
      registration-date: block-height,
      credential-expiry: expiry,
      active: true
    }))
  )
)

;; Update provider status
(define-public (update-provider-status (provider principal) (active bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? providers provider)
      provider-data
        (ok (map-set providers provider
          (merge provider-data { active: active })
        ))
      err-provider-not-verified
    )
  )
)

;; Create a lab result
(define-public (create-lab-result
    (patient-id (string-ascii 64))
    (test-type (string-ascii 50))
    (result-hash (string-ascii 64))
    (test-date uint)
    (is-critical bool)
  )
  (let
    (
      (new-result-id (+ (var-get result-counter) u1))
    )
    (asserts! (is-provider-verified tx-sender) err-provider-not-verified)
    
    (map-set lab-results new-result-id {
      patient-id: patient-id,
      test-type: test-type,
      result-hash: result-hash,
      lab-facility: tx-sender,
      test-date: test-date,
      created-at: block-height,
      critical: is-critical,
      verified: false
    })
    
    (var-set result-counter new-result-id)
    (ok new-result-id)
  )
)

;; Grant patient consent for data sharing
(define-public (grant-consent
    (patient-id (string-ascii 64))
    (provider principal)
    (expiry uint)
    (purpose (string-ascii 100))
  )
  (begin
    (asserts! (> expiry block-height) err-invalid-data)
    
    (ok (map-set patient-consents
      { patient-id: patient-id, provider: provider }
      {
        consent-given: true,
        consent-date: block-height,
        expiry-date: expiry,
        purpose: purpose
      }
    ))
  )
)

;; Revoke patient consent
(define-public (revoke-consent (patient-id (string-ascii 64)) (provider principal))
  (begin
    (match (map-get? patient-consents { patient-id: patient-id, provider: provider })
      consent-data
        (ok (map-set patient-consents
          { patient-id: patient-id, provider: provider }
          (merge consent-data { consent-given: false })
        ))
      err-no-patient-consent
    )
  )
)

;; Deliver result to provider
(define-public (deliver-result
    (result-id uint)
    (recipient principal)
    (method (string-ascii 20))
  )
  (let
    (
      (result-data (unwrap! (map-get? lab-results result-id) err-result-not-found))
      (patient-id (get patient-id result-data))
      (new-delivery-id (+ (var-get delivery-counter) u1))
    )
    (asserts! (is-provider-verified tx-sender) err-provider-not-verified)
    (asserts! (is-provider-verified recipient) err-provider-not-verified)
    (asserts! (has-patient-consent patient-id recipient) err-no-patient-consent)
    
    ;; Create delivery record
    (map-set deliveries new-delivery-id {
      result-id: result-id,
      recipient: recipient,
      delivered-at: block-height,
      acknowledged: false,
      acknowledgment-date: u0,
      delivery-method: method
    })
    
    (var-set delivery-counter new-delivery-id)
    (ok new-delivery-id)
  )
)

;; Acknowledge result receipt
(define-public (acknowledge-delivery (delivery-id uint))
  (let
    (
      (delivery-data (unwrap! (map-get? deliveries delivery-id) err-result-not-found))
    )
    (asserts! (is-eq tx-sender (get recipient delivery-data)) err-not-authorized)
    (asserts! (not (get acknowledged delivery-data)) err-already-delivered)
    
    (ok (map-set deliveries delivery-id
      (merge delivery-data {
        acknowledged: true,
        acknowledgment-date: block-height
      })
    ))
  )
)

;; Access a result (with consent verification)
(define-public (access-result
    (result-id uint)
    (purpose (string-ascii 100))
  )
  (let
    (
      (result-data (unwrap! (map-get? lab-results result-id) err-result-not-found))
      (patient-id (get patient-id result-data))
    )
    (asserts! (is-provider-verified tx-sender) err-provider-not-verified)
    (asserts! (has-patient-consent patient-id tx-sender) err-no-patient-consent)
    
    (ok result-data)
  )
)

;; Log access to result
(define-public (log-access
    (result-id uint)
    (accessor principal)
    (access-type (string-ascii 20))
    (purpose (string-ascii 100))
  )
  (let
    (
      (new-log-id (+ (var-get access-log-counter) u1))
    )
    (map-set access-logs new-log-id {
      result-id: result-id,
      accessor: accessor,
      access-time: block-height,
      access-type: access-type,
      purpose: purpose,
      ip-hash: "0000000000000000000000000000000000000000000000000000000000000000"
    })
    
    (var-set access-log-counter new-log-id)
    (ok new-log-id)
  )
)

;; Verify result quality
(define-public (verify-result-quality
    (result-id uint)
    (passed bool)
    (notes (string-ascii 200))
  )
  (let
    (
      (result-data (unwrap! (map-get? lab-results result-id) err-result-not-found))
    )
    (asserts! (is-provider-verified tx-sender) err-provider-not-verified)
    (asserts! (is-eq tx-sender (get lab-facility result-data)) err-not-authorized)
    
    ;; Update result verification status
    (map-set lab-results result-id
      (merge result-data { verified: passed })
    )
    
    ;; Create quality check record
    (ok (map-set quality-checks result-id {
      result-id: result-id,
      checked-by: tx-sender,
      check-date: block-height,
      passed: passed,
      notes: notes
    }))
  )
)

;; Amend a result
(define-public (amend-result
    (result-id uint)
    (amendment-num uint)
    (reason (string-ascii 200))
    (new-hash (string-ascii 64))
  )
  (let
    (
      (result-data (unwrap! (map-get? lab-results result-id) err-result-not-found))
    )
    (asserts! (is-provider-verified tx-sender) err-provider-not-verified)
    (asserts! (is-eq tx-sender (get lab-facility result-data)) err-not-authorized)
    
    ;; Record the amendment
    (map-set amendments
      { result-id: result-id, amendment-number: amendment-num }
      {
        amendment-reason: reason,
        amended-by: tx-sender,
        amendment-date: block-height,
        new-result-hash: new-hash
      }
    )
    
    ;; Update the result
    (ok (map-set lab-results result-id
      (merge result-data { result-hash: new-hash, verified: false })
    ))
  )
)

;; Emergency access (break-glass)
(define-public (emergency-access
    (result-id uint)
    (reason (string-ascii 100))
  )
  (let
    (
      (result-data (unwrap! (map-get? lab-results result-id) err-result-not-found))
    )
    (asserts! (is-provider-verified tx-sender) err-provider-not-verified)
    (asserts! (get critical result-data) err-access-denied)
    
    (ok result-data)
  )
)

;; Update credential expiry
(define-public (update-credential-expiry (provider principal) (new-expiry uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-expiry block-height) err-invalid-data)
    (match (map-get? providers provider)
      provider-data
        (ok (map-set providers provider
          (merge provider-data { credential-expiry: new-expiry })
        ))
      err-provider-not-verified
    )
  )
)


;; title: lab-result-coordinator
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

