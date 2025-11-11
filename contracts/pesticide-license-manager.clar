;; title: pesticide-license-manager
;; version: 1.0.0
;; summary: Manages pesticide applicator licenses, continuing education, and restricted chemical authorization
;; description: Environmental compliance platform for EPA-compliant pesticide applicator certification management

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_LICENSE_NOT_FOUND (err u101))
(define-constant ERR_LICENSE_EXPIRED (err u102))
(define-constant ERR_INSUFFICIENT_EDUCATION (err u103))
(define-constant ERR_INVALID_STATUS (err u104))
(define-constant ERR_ALREADY_EXISTS (err u105))
(define-constant ERR_NOT_AUTHORIZED (err u106))
(define-constant ERR_INVALID_CHEMICAL (err u107))

;; License status constants
(define-constant STATUS_PENDING u1)
(define-constant STATUS_ACTIVE u2)
(define-constant STATUS_EXPIRED u3)
(define-constant STATUS_SUSPENDED u4)
(define-constant STATUS_REVOKED u5)

;; License types
(define-constant LICENSE_TYPE_COMMERCIAL u1)
(define-constant LICENSE_TYPE_PRIVATE u2)
(define-constant LICENSE_TYPE_CERTIFIED u3)

;; Education requirements (in credit hours)
(define-constant MIN_EDUCATION_CREDITS u20)
(define-constant LICENSE_VALIDITY_PERIOD u52560) ;; blocks (~1 year)

;; Data Variables
(define-data-var license-counter uint u0)
(define-data-var education-record-counter uint u0)
(define-data-var authorization-counter uint u0)
(define-data-var chemical-counter uint u0)

;; Data Maps

;; Applicator licenses
(define-map licenses
  { license-id: uint }
  {
    applicator: principal,
    license-type: uint,
    issue-date: uint,
    expiry-date: uint,
    status: uint,
    certification-number: (string-ascii 50),
    state: (string-ascii 2),
    education-credits: uint
  }
)

;; Applicator profile
(define-map applicators
  { applicator: principal }
  {
    name: (string-utf8 100),
    license-id: uint,
    active: bool,
    total-credits: uint,
    last-renewal: uint
  }
)

;; Continuing education records
(define-map education-records
  { record-id: uint }
  {
    applicator: principal,
    course-name: (string-utf8 200),
    credits: uint,
    completion-date: uint,
    provider: (string-utf8 100),
    verified: bool
  }
)

;; Restricted chemical authorizations
(define-map chemical-authorizations
  { authorization-id: uint }
  {
    applicator: principal,
    chemical-id: uint,
    authorization-date: uint,
    expiry-date: uint,
    active: bool
  }
)

;; Restricted chemicals database
(define-map restricted-chemicals
  { chemical-id: uint }
  {
    chemical-name: (string-utf8 100),
    epa-number: (string-ascii 50),
    restriction-level: uint,
    training-required: bool
  }
)

;; Compliance violations
(define-map violations
  { applicator: principal, violation-id: uint }
  {
    violation-type: (string-utf8 100),
    date: uint,
    severity: uint,
    resolved: bool
  }
)

;; Public Functions

;; Submit license application
(define-public (submit-license-application 
  (name (string-utf8 100))
  (license-type uint)
  (certification-number (string-ascii 50))
  (state (string-ascii 2)))
  (let
    (
      (new-license-id (+ (var-get license-counter) u1))
      (current-block block-height)
      (expiry-block (+ current-block LICENSE_VALIDITY_PERIOD))
    )
    ;; Create license
    (map-set licenses
      { license-id: new-license-id }
      {
        applicator: tx-sender,
        license-type: license-type,
        issue-date: current-block,
        expiry-date: expiry-block,
        status: STATUS_PENDING,
        certification-number: certification-number,
        state: state,
        education-credits: u0
      }
    )
    ;; Create applicator profile
    (map-set applicators
      { applicator: tx-sender }
      {
        name: name,
        license-id: new-license-id,
        active: false,
        total-credits: u0,
        last-renewal: current-block
      }
    )
    (var-set license-counter new-license-id)
    (ok new-license-id)
  )
)

;; Approve license (admin only)
(define-public (approve-license (license-id uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) ERR_LICENSE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status license) STATUS_PENDING) ERR_INVALID_STATUS)
    
    ;; Update license status to active
    (map-set licenses
      { license-id: license-id }
      (merge license { status: STATUS_ACTIVE })
    )
    
    ;; Update applicator profile
    (map-set applicators
      { applicator: (get applicator license) }
      (merge (unwrap! (map-get? applicators { applicator: (get applicator license) }) ERR_LICENSE_NOT_FOUND)
             { active: true })
    )
    (ok true)
  )
)

;; Record continuing education
(define-public (record-education
  (course-name (string-utf8 200))
  (credits uint)
  (provider (string-utf8 100)))
  (let
    (
      (new-record-id (+ (var-get education-record-counter) u1))
      (applicator-data (unwrap! (map-get? applicators { applicator: tx-sender }) ERR_LICENSE_NOT_FOUND))
      (license-data (unwrap! (map-get? licenses { license-id: (get license-id applicator-data) }) ERR_LICENSE_NOT_FOUND))
    )
    ;; Create education record
    (map-set education-records
      { record-id: new-record-id }
      {
        applicator: tx-sender,
        course-name: course-name,
        credits: credits,
        completion-date: block-height,
        provider: provider,
        verified: false
      }
    )
    
    ;; Update applicator total credits
    (map-set applicators
      { applicator: tx-sender }
      (merge applicator-data { total-credits: (+ (get total-credits applicator-data) credits) })
    )
    
    ;; Update license education credits
    (map-set licenses
      { license-id: (get license-id applicator-data) }
      (merge license-data { education-credits: (+ (get education-credits license-data) credits) })
    )
    
    (var-set education-record-counter new-record-id)
    (ok new-record-id)
  )
)

;; Verify education record (admin only)
(define-public (verify-education (record-id uint))
  (let
    (
      (record (unwrap! (map-get? education-records { record-id: record-id }) ERR_LICENSE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set education-records
      { record-id: record-id }
      (merge record { verified: true })
    )
    (ok true)
  )
)

;; Request restricted chemical authorization
(define-public (request-chemical-authorization (chemical-id uint))
  (let
    (
      (new-auth-id (+ (var-get authorization-counter) u1))
      (applicator-data (unwrap! (map-get? applicators { applicator: tx-sender }) ERR_LICENSE_NOT_FOUND))
      (license-data (unwrap! (map-get? licenses { license-id: (get license-id applicator-data) }) ERR_LICENSE_NOT_FOUND))
      (chemical (unwrap! (map-get? restricted-chemicals { chemical-id: chemical-id }) ERR_INVALID_CHEMICAL))
    )
    ;; Verify license is active
    (asserts! (is-eq (get status license-data) STATUS_ACTIVE) ERR_INVALID_STATUS)
    (asserts! (< block-height (get expiry-date license-data)) ERR_LICENSE_EXPIRED)
    
    ;; Create authorization
    (map-set chemical-authorizations
      { authorization-id: new-auth-id }
      {
        applicator: tx-sender,
        chemical-id: chemical-id,
        authorization-date: block-height,
        expiry-date: (+ block-height LICENSE_VALIDITY_PERIOD),
        active: false
      }
    )
    
    (var-set authorization-counter new-auth-id)
    (ok new-auth-id)
  )
)

;; Approve chemical authorization (admin only)
(define-public (approve-chemical-authorization (authorization-id uint))
  (let
    (
      (authorization (unwrap! (map-get? chemical-authorizations { authorization-id: authorization-id }) ERR_LICENSE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set chemical-authorizations
      { authorization-id: authorization-id }
      (merge authorization { active: true })
    )
    (ok true)
  )
)

;; Register restricted chemical (admin only)
(define-public (register-restricted-chemical
  (chemical-name (string-utf8 100))
  (epa-number (string-ascii 50))
  (restriction-level uint)
  (training-required bool))
  (let
    (
      (new-chemical-id (+ (var-get chemical-counter) u1))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set restricted-chemicals
      { chemical-id: new-chemical-id }
      {
        chemical-name: chemical-name,
        epa-number: epa-number,
        restriction-level: restriction-level,
        training-required: training-required
      }
    )
    (var-set chemical-counter new-chemical-id)
    (ok new-chemical-id)
  )
)

;; Renew license
(define-public (renew-license (license-id uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) ERR_LICENSE_NOT_FOUND))
      (applicator-data (unwrap! (map-get? applicators { applicator: tx-sender }) ERR_LICENSE_NOT_FOUND))
    )
    ;; Verify ownership
    (asserts! (is-eq (get applicator license) tx-sender) ERR_UNAUTHORIZED)
    
    ;; Verify sufficient education credits
    (asserts! (>= (get education-credits license) MIN_EDUCATION_CREDITS) ERR_INSUFFICIENT_EDUCATION)
    
    ;; Renew license
    (map-set licenses
      { license-id: license-id }
      (merge license {
        issue-date: block-height,
        expiry-date: (+ block-height LICENSE_VALIDITY_PERIOD),
        status: STATUS_ACTIVE,
        education-credits: u0
      })
    )
    
    ;; Update applicator
    (map-set applicators
      { applicator: tx-sender }
      (merge applicator-data { last-renewal: block-height })
    )
    (ok true)
  )
)

;; Suspend license (admin only)
(define-public (suspend-license (license-id uint))
  (let
    (
      (license (unwrap! (map-get? licenses { license-id: license-id }) ERR_LICENSE_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set licenses
      { license-id: license-id }
      (merge license { status: STATUS_SUSPENDED })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get license details
(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

;; Get applicator profile
(define-read-only (get-applicator (applicator principal))
  (map-get? applicators { applicator: applicator })
)

;; Verify license is valid
(define-read-only (is-license-valid (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    license
      (and
        (is-eq (get status license) STATUS_ACTIVE)
        (< block-height (get expiry-date license))
      )
    false
  )
)

;; Check chemical authorization
(define-read-only (check-chemical-authorization (applicator principal) (chemical-id uint))
  (let
    (
      (applicator-data (map-get? applicators { applicator: applicator }))
    )
    (match applicator-data
      data
        (let
          (
            (license-data (map-get? licenses { license-id: (get license-id data) }))
          )
          (match license-data
            license
              (and
                (is-eq (get status license) STATUS_ACTIVE)
                (< block-height (get expiry-date license))
              )
            false
          )
        )
      false
    )
  )
)

;; Get education record
(define-read-only (get-education-record (record-id uint))
  (map-get? education-records { record-id: record-id })
)

;; Get chemical authorization
(define-read-only (get-authorization (authorization-id uint))
  (map-get? chemical-authorizations { authorization-id: authorization-id })
)

;; Get restricted chemical info
(define-read-only (get-chemical-info (chemical-id uint))
  (map-get? restricted-chemicals { chemical-id: chemical-id })
)

;; Get total licenses issued
(define-read-only (get-total-licenses)
  (ok (var-get license-counter))
)

;; Get total education records
(define-read-only (get-total-education-records)
  (ok (var-get education-record-counter))
)

;; Check compliance status
(define-read-only (check-compliance (applicator principal))
  (match (map-get? applicators { applicator: applicator })
    data
      (let
        (
          (license (map-get? licenses { license-id: (get license-id data) }))
        )
        (match license
          lic
            (ok {
              active: (get active data),
              license-valid: (< block-height (get expiry-date lic)),
              credits-sufficient: (>= (get education-credits lic) MIN_EDUCATION_CREDITS),
              status: (get status lic)
            })
          ERR_LICENSE_NOT_FOUND
        )
      )
    ERR_LICENSE_NOT_FOUND
  )
)

