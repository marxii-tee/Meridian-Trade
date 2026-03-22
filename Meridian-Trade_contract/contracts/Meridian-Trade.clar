;; Meridian-Trade
;; International trade escrow with letter-of-credit logic,
;; customs clearance gates, and multi-currency settlement
;; for cross-border deals.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED          (err u100))
(define-constant ERR-DEAL-NOT-FOUND          (err u101))
(define-constant ERR-DEAL-ALREADY-EXISTS     (err u102))
(define-constant ERR-INVALID-STATE           (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS      (err u104))
(define-constant ERR-DEADLINE-PASSED         (err u105))
(define-constant ERR-DEADLINE-NOT-PASSED     (err u106))
(define-constant ERR-DOCUMENT-NOT-FOUND      (err u107))
(define-constant ERR-DOCUMENT-ALREADY-EXISTS (err u108))
(define-constant ERR-GATE-NOT-FOUND          (err u109))
(define-constant ERR-GATE-NOT-CLEARED        (err u110))
(define-constant ERR-ALREADY-CLEARED         (err u111))
(define-constant ERR-INVALID-AMOUNT          (err u112))
(define-constant ERR-INVALID-CURRENCY        (err u113))
(define-constant ERR-ORACLE-NOT-FOUND        (err u114))
(define-constant ERR-PARTY-ALREADY-ADDED     (err u115))
(define-constant ERR-MAX-PARTIES-REACHED     (err u116))
(define-constant ERR-AMENDMENT-NOT-FOUND     (err u117))
(define-constant ERR-AMENDMENT-PENDING       (err u118))
(define-constant ERR-DISPUTE-ACTIVE          (err u119))
(define-constant ERR-NO-DISPUTE              (err u120))
(define-constant ERR-ARBITRATOR-NOT-SET      (err u121))
(define-constant ERR-SELF-DEAL               (err u122))

;; Deal states
(define-constant STATE-DRAFT           u0)
(define-constant STATE-ACTIVE          u1)
(define-constant STATE-DOCS-SUBMITTED  u2)
(define-constant STATE-CUSTOMS-PENDING u3)
(define-constant STATE-CUSTOMS-CLEARED u4)
(define-constant STATE-SETTLEMENT      u5)
(define-constant STATE-COMPLETED       u6)
(define-constant STATE-DISPUTED        u7)
(define-constant STATE-CANCELLED       u8)
(define-constant STATE-EXPIRED         u9)

;; Clearance gate type IDs
(define-constant GATE-EXPORT-CUSTOMS  u1)
(define-constant GATE-IMPORT-CUSTOMS  u2)
(define-constant GATE-PHYTOSANITARY   u3)
(define-constant GATE-QUALITY-INSPECT u4)
(define-constant GATE-PAYMENT-DOCS    u5)

;; Currency codes (ISO 4217 as uint identifiers)
(define-constant CURRENCY-STX u0)
(define-constant CURRENCY-BTC u1)
(define-constant CURRENCY-USD u2)
(define-constant CURRENCY-EUR u3)
(define-constant CURRENCY-GBP u4)
(define-constant CURRENCY-JPY u5)
(define-constant CURRENCY-CNY u6)

;; Document types for letter-of-credit presentment
(define-constant DOC-BILL-OF-LADING      u1)
(define-constant DOC-COMMERCIAL-INVOICE  u2)
(define-constant DOC-PACKING-LIST        u3)
(define-constant DOC-CERTIFICATE-ORIGIN  u4)
(define-constant DOC-INSPECTION-CERT     u5)
(define-constant DOC-INSURANCE-CERT      u6)
(define-constant DOC-CUSTOMS-DECLARATION u7)

;; Platform fee: 50 basis points = 0.5%
(define-constant PLATFORM-FEE-BPS u50)
(define-constant BPS-DENOMINATOR  u10000)

;; Maximum additional parties (beyond exporter + importer) per deal
(define-constant MAX-PARTIES u5)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var deal-nonce            uint      u0)
(define-data-var platform-treasury     principal CONTRACT-OWNER)
(define-data-var total-volume-stx      uint      u0)
(define-data-var total-deals-completed uint      u0)
(define-data-var total-deals-disputed  uint      u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Core deal / LC record
(define-map deals
  { deal-id: uint }
  {
    exporter:          principal,          ;; seller / LC beneficiary
    importer:          principal,          ;; buyer  / LC applicant
    arbitrator:        (optional principal),
    state:             uint,
    currency:          uint,               ;; settlement currency code
    amount-gross:      uint,               ;; total deal value (micro-units)
    amount-escrowed:   uint,               ;; locked in contract
    amount-released:   uint,               ;; paid to exporter
    amount-refunded:   uint,               ;; returned to importer
    platform-fee:      uint,               ;; fee reserved for treasury
    description:       (string-ascii 256),
    incoterm:          (string-ascii 11),  ;; e.g. "FOB", "CIF", "DAP"
    origin-country:    (string-ascii 3),   ;; ISO 3166-1 alpha-3
    dest-country:      (string-ascii 3),
    created-at:        uint,
    activated-at:      uint,
    expiry-block:      uint,               ;; LC expiry
    shipment-deadline: uint,
    gates-required:    uint,               ;; bitmask of required gate types
    gates-cleared:     uint,               ;; bitmask of cleared gates
    docs-required:     uint,               ;; bitmask of required doc types
    docs-submitted:    uint,               ;; bitmask of verified docs
    amendment-count:   uint,
    partial-shipment:  bool,               ;; allow partial releases
    transhipment:      bool,               ;; allow transhipment
    dispute-raised-by: (optional principal),
    dispute-raised-at: uint
  }
)

;; Per-deal trade document registry
(define-map trade-documents
  { deal-id: uint, doc-type: uint }
  {
    submitted-by:   principal,
    doc-hash:       (buff 32),          ;; SHA-256 of document content
    doc-uri:        (string-ascii 128),
    submitted-at:   uint,
    verified:       bool,
    verified-by:    (optional principal),
    verified-at:    uint,
    rejected:       bool,
    rejection-note: (string-ascii 128)
  }
)

;; Per-deal clearance gate records
(define-map clearance-gates
  { deal-id: uint, gate-type: uint }
  {
    authority:      principal,          ;; assigned inspector / customs officer
    cleared:        bool,
    cleared-at:     uint,
    reference-code: (string-ascii 64),
    notes:          (string-ascii 256)
  }
)

;; Trusted gate authority registry (managed by CONTRACT-OWNER)
(define-map gate-authorities
  { authority: principal }
  {
    name:       (string-ascii 64),
    gate-types: uint,                  ;; bitmask of gate types they may clear
    active:     bool,
    added-at:   uint
  }
)

;; Currency exchange-rate oracle registry
(define-map currency-oracles
  { currency: uint }
  {
    oracle:       principal,
    rate-to-stx:  uint,    ;; micro-STX per 1 currency unit, scaled x1e6
    last-updated: uint,
    active:       bool
  }
)

;; Amendment proposals (bilateral consent required)
(define-map amendments
  { deal-id: uint, amendment-id: uint }
  {
    proposed-by:           principal,
    new-amount:            (optional uint),
    new-expiry-block:      (optional uint),
    new-shipment-deadline: (optional uint),
    reason:                (string-ascii 256),
    proposed-at:           uint,
    exporter-agreed:       bool,
    importer-agreed:       bool,
    applied:               bool,
    rejected:              bool
  }
)

;; Partial release schedule (used when partial-shipment = true)
(define-map release-schedule
  { deal-id: uint, release-id: uint }
  {
    amount:      uint,
    condition:   (string-ascii 128),
    released:    bool,
    released-at: uint
  }
)

;; Third-party roles (freight forwarder, issuing bank, etc.)
(define-map deal-parties
  { deal-id: uint, party: principal }
  {
    role:     (string-ascii 32),
    added-at: uint,
    active:   bool
  }
)

(define-map deal-party-count
  { deal-id: uint }
  { count: uint }
)

;; STX deposit tracking per deal
(define-map importer-deposits
  { deal-id: uint }
  {
    stx-deposited: uint,
    stx-remaining: uint
  }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (get-deal-or-err (deal-id uint))
  (match (map-get? deals { deal-id: deal-id })
    deal (ok deal)
    ERR-DEAL-NOT-FOUND
  )
)

(define-private (is-exporter (deal-id uint) (caller principal))
  (match (map-get? deals { deal-id: deal-id })
    deal (is-eq (get exporter deal) caller)
    false
  )
)

(define-private (is-importer (deal-id uint) (caller principal))
  (match (map-get? deals { deal-id: deal-id })
    deal (is-eq (get importer deal) caller)
    false
  )
)

(define-private (is-party (deal-id uint) (caller principal))
  (or (is-exporter deal-id caller) (is-importer deal-id caller))
)

(define-private (is-arbitrator (deal-id uint) (caller principal))
  (match (map-get? deals { deal-id: deal-id })
    deal (match (get arbitrator deal)
           arb (is-eq arb caller)
           false)
    false
  )
)

(define-private (bit-set (mask uint) (bit uint))
  (bit-or mask bit)
)

(define-private (bit-has (mask uint) (bit uint))
  (> (bit-and mask bit) u0)
)

(define-private (all-bits-set (mask uint) (required uint))
  (is-eq (bit-and mask required) required)
)

(define-private (calc-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-BPS) BPS-DENOMINATOR)
)

(define-private (next-deal-id)
  (let ((nonce (var-get deal-nonce)))
    (var-set deal-nonce (+ nonce u1))
    nonce
  )
)

;; Map a gate-type constant to its bitmask position
(define-private (gate-type-to-bit (gate-type uint))
  (if (is-eq gate-type GATE-EXPORT-CUSTOMS)  u1
  (if (is-eq gate-type GATE-IMPORT-CUSTOMS)  u2
  (if (is-eq gate-type GATE-PHYTOSANITARY)   u4
  (if (is-eq gate-type GATE-QUALITY-INSPECT) u8
  (if (is-eq gate-type GATE-PAYMENT-DOCS)    u16
  u0)))))
)

;; Map a doc-type constant to its bitmask position
(define-private (doc-type-to-bit (doc-type uint))
  (if (is-eq doc-type DOC-BILL-OF-LADING)      u1
  (if (is-eq doc-type DOC-COMMERCIAL-INVOICE)  u2
  (if (is-eq doc-type DOC-PACKING-LIST)        u4
  (if (is-eq doc-type DOC-CERTIFICATE-ORIGIN)  u8
  (if (is-eq doc-type DOC-INSPECTION-CERT)     u16
  (if (is-eq doc-type DOC-INSURANCE-CERT)      u32
  (if (is-eq doc-type DOC-CUSTOMS-DECLARATION) u64
  u0)))))))
)

;; Convert a deal's gross amount (in deal currency) to micro-STX
(define-private (gross-to-stx (deal-id uint) (gross uint))
  (let ((deal (unwrap! (map-get? deals { deal-id: deal-id }) ERR-DEAL-NOT-FOUND)))
    (if (is-eq (get currency deal) CURRENCY-STX)
      (ok gross)
      (let ((oracle (unwrap! (map-get? currency-oracles { currency: (get currency deal) })
                             ERR-ORACLE-NOT-FOUND)))
        (asserts! (get active oracle) ERR-INVALID-CURRENCY)
        ;; rate-to-stx = micro-STX per 1 currency unit, scaled x1e6
        ;; gross = smallest units of foreign currency (e.g. cents for USD)
        ;; formula: (gross * rate) / 1_000_000
        (ok (/ (* gross (get rate-to-stx oracle)) u1000000))
      )
    )
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Update the treasury address that receives platform fees
(define-public (set-platform-treasury (new-treasury principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set platform-treasury new-treasury)
    (ok true)
  )
)

;; Register a trusted customs / inspection authority
(define-public (register-gate-authority
    (authority principal)
    (name       (string-ascii 64))
    (gate-types uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set gate-authorities
      { authority: authority }
      { name: name, gate-types: gate-types, active: true, added-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Deactivate a gate authority (does not delete historical records)
(define-public (deactivate-gate-authority (authority principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (match (map-get? gate-authorities { authority: authority })
      auth (begin
        (map-set gate-authorities { authority: authority } (merge auth { active: false }))
        (ok true)
      )
      ERR-NOT-AUTHORIZED
    )
  )
)

;; Register an exchange-rate oracle for a foreign currency
(define-public (set-currency-oracle
    (currency     uint)
    (oracle       principal)
    (initial-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> initial-rate u0) ERR-INVALID-AMOUNT)
    (map-set currency-oracles
      { currency: currency }
      {
        oracle:       oracle,
        rate-to-stx:  initial-rate,
        last-updated: stacks-block-height,
        active:       true
      }
    )
    (ok true)
  )
)

;; Oracle updates the STX/currency rate
(define-public (update-exchange-rate (currency uint) (new-rate uint))
  (begin
    (asserts! (> new-rate u0) ERR-INVALID-AMOUNT)
    (match (map-get? currency-oracles { currency: currency })
      oracle-entry (begin
        (asserts! (is-eq tx-sender (get oracle oracle-entry)) ERR-NOT-AUTHORIZED)
        (map-set currency-oracles
          { currency: currency }
          (merge oracle-entry { rate-to-stx: new-rate, last-updated: stacks-block-height })
        )
        (ok true)
      )
      ERR-ORACLE-NOT-FOUND
    )
  )
)

;; ============================================================
;; DEAL LIFECYCLE
;; ============================================================

;; Create a new trade deal / letter-of-credit.
;; Called by the importer (LC applicant). Exporter must later call accept-deal.
;; amount-gross: full deal value in micro-STX (STX deals) or
;;               smallest foreign-currency units (e.g. cents for USD).
(define-public (create-deal
    (exporter          principal)
    (arbitrator        (optional principal))
    (currency          uint)
    (amount-gross      uint)
    (description       (string-ascii 256))
    (incoterm          (string-ascii 11))
    (origin-country    (string-ascii 3))
    (dest-country      (string-ascii 3))
    (expiry-block      uint)
    (shipment-deadline uint)
    (gates-required    uint)
    (docs-required     uint)
    (partial-shipment  bool)
    (transhipment      bool))
  (let
    (
      (deal-id (next-deal-id))
      (fee     (calc-platform-fee amount-gross))
    )
    (asserts! (not (is-eq tx-sender exporter)) ERR-SELF-DEAL)
    (asserts! (> amount-gross u0) ERR-INVALID-AMOUNT)
    (asserts! (> expiry-block stacks-block-height) ERR-DEADLINE-PASSED)
    (asserts! (> shipment-deadline stacks-block-height) ERR-DEADLINE-PASSED)
    (asserts!
      (or (is-eq currency CURRENCY-STX)
          (is-some (map-get? currency-oracles { currency: currency })))
      ERR-INVALID-CURRENCY
    )
    (map-set deals
      { deal-id: deal-id }
      {
        exporter:          exporter,
        importer:          tx-sender,
        arbitrator:        arbitrator,
        state:             STATE-DRAFT,
        currency:          currency,
        amount-gross:      amount-gross,
        amount-escrowed:   u0,
        amount-released:   u0,
        amount-refunded:   u0,
        platform-fee:      fee,
        description:       description,
        incoterm:          incoterm,
        origin-country:    origin-country,
        dest-country:      dest-country,
        created-at:        stacks-block-height,
        activated-at:      u0,
        expiry-block:      expiry-block,
        shipment-deadline: shipment-deadline,
        gates-required:    gates-required,
        gates-cleared:     u0,
        docs-required:     docs-required,
        docs-submitted:    u0,
        amendment-count:   u0,
        partial-shipment:  partial-shipment,
        transhipment:      transhipment,
        dispute-raised-by: none,
        dispute-raised-at: u0
      }
    )
    (map-set deal-party-count { deal-id: deal-id } { count: u0 })
    (print {
      event:    "deal-created",
      deal-id:  deal-id,
      importer: tx-sender,
      exporter: exporter,
      amount:   amount-gross,
      currency: currency
    })
    (ok deal-id)
  )
)

;; Exporter accepts the LC terms, moving deal from DRAFT -> ACTIVE
(define-public (accept-deal (deal-id uint))
  (let ((deal (try! (get-deal-or-err deal-id))))
    (asserts! (is-eq tx-sender (get exporter deal)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-DRAFT) ERR-INVALID-STATE)
    (asserts! (< stacks-block-height (get expiry-block deal)) ERR-DEADLINE-PASSED)
    (map-set deals { deal-id: deal-id } (merge deal { state: STATE-ACTIVE }))
    (print { event: "deal-accepted", deal-id: deal-id, exporter: tx-sender })
    (ok true)
  )
)

;; Importer deposits STX into escrow (must call after accept-deal).
;; For foreign-currency deals the gross amount is converted via the oracle.
(define-public (fund-escrow (deal-id uint))
  (let
    (
      (deal       (try! (get-deal-or-err deal-id)))
      (stx-amount (try! (gross-to-stx deal-id (get amount-gross deal))))
      (fee-stx    (calc-platform-fee stx-amount))
    )
    (asserts! (is-eq tx-sender (get importer deal)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-ACTIVE) ERR-INVALID-STATE)
    (asserts! (< stacks-block-height (get expiry-block deal)) ERR-DEADLINE-PASSED)

    (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

    (map-set deals { deal-id: deal-id }
      (merge deal {
        amount-escrowed: stx-amount,
        platform-fee:    fee-stx,
        activated-at:    stacks-block-height
      })
    )
    (map-set importer-deposits { deal-id: deal-id }
      { stx-deposited: stx-amount, stx-remaining: stx-amount }
    )
    (print {
      event:      "escrow-funded",
      deal-id:    deal-id,
      importer:   tx-sender,
      stx-amount: stx-amount,
      fee-stx:    fee-stx
    })
    (ok stx-amount)
  )
)

;; ============================================================
;; DOCUMENT MANAGEMENT  (LC document-presentment gate)
;; ============================================================

;; Exporter submits a trade document for importer review
(define-public (submit-document
    (deal-id  uint)
    (doc-type uint)
    (doc-hash (buff 32))
    (doc-uri  (string-ascii 128)))
  (let
    (
      (deal    (try! (get-deal-or-err deal-id)))
      (doc-bit (doc-type-to-bit doc-type))
    )
    (asserts! (is-eq tx-sender (get exporter deal)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-ACTIVE)
                  (is-eq (get state deal) STATE-DOCS-SUBMITTED))
              ERR-INVALID-STATE)
    (asserts! (< stacks-block-height (get shipment-deadline deal)) ERR-DEADLINE-PASSED)
    (asserts! (> doc-bit u0) ERR-DOCUMENT-NOT-FOUND)
    (asserts! (bit-has (get docs-required deal) doc-bit) ERR-DOCUMENT-NOT-FOUND)
    (asserts!
      (is-none (map-get? trade-documents { deal-id: deal-id, doc-type: doc-type }))
      ERR-DOCUMENT-ALREADY-EXISTS
    )
    (map-set trade-documents
      { deal-id: deal-id, doc-type: doc-type }
      {
        submitted-by:   tx-sender,
        doc-hash:       doc-hash,
        doc-uri:        doc-uri,
        submitted-at:   stacks-block-height,
        verified:       false,
        verified-by:    none,
        verified-at:    u0,
        rejected:       false,
        rejection-note: ""
      }
    )
    (map-set deals { deal-id: deal-id } (merge deal { state: STATE-DOCS-SUBMITTED }))
    (print { event: "document-submitted", deal-id: deal-id, doc-type: doc-type, doc-hash: doc-hash })
    (ok true)
  )
)

;; Importer (or arbitrator) verifies a submitted document
(define-public (verify-document (deal-id uint) (doc-type uint))
  (let
    (
      (deal    (try! (get-deal-or-err deal-id)))
      (doc-bit (doc-type-to-bit doc-type))
      (doc     (unwrap! (map-get? trade-documents { deal-id: deal-id, doc-type: doc-type })
                        ERR-DOCUMENT-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get importer deal))
                  (is-arbitrator deal-id tx-sender))
              ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-DOCS-SUBMITTED) ERR-INVALID-STATE)
    (asserts! (not (get verified doc)) ERR-ALREADY-CLEARED)
    (asserts! (not (get rejected doc)) ERR-INVALID-STATE)

    (map-set trade-documents
      { deal-id: deal-id, doc-type: doc-type }
      (merge doc { verified: true, verified-by: (some tx-sender), verified-at: stacks-block-height })
    )

    (let ((new-docs-submitted (bit-set (get docs-submitted deal) doc-bit)))
      (map-set deals { deal-id: deal-id }
        (merge deal {
          docs-submitted: new-docs-submitted,
          state: (if (all-bits-set new-docs-submitted (get docs-required deal))
                   STATE-CUSTOMS-PENDING
                   STATE-DOCS-SUBMITTED)
        })
      )
    )
    (print { event: "document-verified", deal-id: deal-id, doc-type: doc-type, verifier: tx-sender })
    (ok true)
  )
)

;; Importer rejects a document that does not comply with LC terms
(define-public (reject-document
    (deal-id        uint)
    (doc-type       uint)
    (rejection-note (string-ascii 128)))
  (let
    (
      (deal (try! (get-deal-or-err deal-id)))
      (doc  (unwrap! (map-get? trade-documents { deal-id: deal-id, doc-type: doc-type })
                     ERR-DOCUMENT-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get importer deal)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-DOCS-SUBMITTED)
                  (is-eq (get state deal) STATE-ACTIVE))
              ERR-INVALID-STATE)
    (asserts! (not (get verified doc)) ERR-ALREADY-CLEARED)
    (asserts! (not (get rejected doc)) ERR-INVALID-STATE)

    (map-set trade-documents
      { deal-id: deal-id, doc-type: doc-type }
      (merge doc { rejected: true, rejection-note: rejection-note })
    )
    (print { event: "document-rejected", deal-id: deal-id, doc-type: doc-type })
    (ok true)
  )
)

;; Exporter replaces a previously rejected document
(define-public (resubmit-document
    (deal-id  uint)
    (doc-type uint)
    (doc-hash (buff 32))
    (doc-uri  (string-ascii 128)))
  (let
    (
      (deal (try! (get-deal-or-err deal-id)))
      (doc  (unwrap! (map-get? trade-documents { deal-id: deal-id, doc-type: doc-type })
                     ERR-DOCUMENT-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get exporter deal)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-DOCS-SUBMITTED)
                  (is-eq (get state deal) STATE-ACTIVE))
              ERR-INVALID-STATE)
    (asserts! (get rejected doc) ERR-INVALID-STATE)
    (asserts! (< stacks-block-height (get shipment-deadline deal)) ERR-DEADLINE-PASSED)

    (map-set trade-documents
      { deal-id: deal-id, doc-type: doc-type }
      (merge doc {
        doc-hash:       doc-hash,
        doc-uri:        doc-uri,
        submitted-at:   stacks-block-height,
        verified:       false,
        verified-by:    none,
        verified-at:    u0,
        rejected:       false,
        rejection-note: ""
      })
    )
    (print { event: "document-resubmitted", deal-id: deal-id, doc-type: doc-type })
    (ok true)
  )
)

;; ============================================================
;; CUSTOMS CLEARANCE GATES
;; ============================================================

;; Importer assigns a registered authority to oversee a gate
(define-public (register-clearance-gate
    (deal-id   uint)
    (gate-type uint)
    (authority principal))
  (let
    (
      (deal      (try! (get-deal-or-err deal-id)))
      (gate-bit  (gate-type-to-bit gate-type))
      (auth-info (unwrap! (map-get? gate-authorities { authority: authority })
                          ERR-GATE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get importer deal)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-ACTIVE)
                  (is-eq (get state deal) STATE-DOCS-SUBMITTED)
                  (is-eq (get state deal) STATE-CUSTOMS-PENDING))
              ERR-INVALID-STATE)
    (asserts! (> gate-bit u0) ERR-GATE-NOT-FOUND)
    (asserts! (bit-has (get gates-required deal) gate-bit) ERR-GATE-NOT-FOUND)
    (asserts! (get active auth-info) ERR-NOT-AUTHORIZED)
    (asserts! (bit-has (get gate-types auth-info) gate-bit) ERR-NOT-AUTHORIZED)
    (asserts!
      (is-none (map-get? clearance-gates { deal-id: deal-id, gate-type: gate-type }))
      ERR-ALREADY-CLEARED
    )
    (map-set clearance-gates
      { deal-id: deal-id, gate-type: gate-type }
      { authority: authority, cleared: false, cleared-at: u0, reference-code: "", notes: "" }
    )
    (print { event: "gate-registered", deal-id: deal-id, gate-type: gate-type, authority: authority })
    (ok true)
  )
)

;; Assigned authority marks a gate as cleared (e.g. customs stamp issued)
(define-public (clear-gate
    (deal-id        uint)
    (gate-type      uint)
    (reference-code (string-ascii 64))
    (notes          (string-ascii 256)))
  (let
    (
      (deal     (try! (get-deal-or-err deal-id)))
      (gate-bit (gate-type-to-bit gate-type))
      (gate     (unwrap! (map-get? clearance-gates { deal-id: deal-id, gate-type: gate-type })
                         ERR-GATE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get authority gate)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-CUSTOMS-PENDING)
                  (is-eq (get state deal) STATE-DOCS-SUBMITTED))
              ERR-INVALID-STATE)
    (asserts! (not (get cleared gate)) ERR-ALREADY-CLEARED)
    (asserts! (< stacks-block-height (get expiry-block deal)) ERR-DEADLINE-PASSED)

    (map-set clearance-gates
      { deal-id: deal-id, gate-type: gate-type }
      (merge gate {
        cleared:        true,
        cleared-at:     stacks-block-height,
        reference-code: reference-code,
        notes:          notes
      })
    )

    (let ((new-gates-cleared (bit-set (get gates-cleared deal) gate-bit)))
      (map-set deals { deal-id: deal-id }
        (merge deal {
          gates-cleared: new-gates-cleared,
          state: (if (all-bits-set new-gates-cleared (get gates-required deal))
                   STATE-CUSTOMS-CLEARED
                   STATE-CUSTOMS-PENDING)
        })
      )
    )
    (print {
      event:          "gate-cleared",
      deal-id:        deal-id,
      gate-type:      gate-type,
      authority:      tx-sender,
      reference-code: reference-code
    })
    (ok true)
  )
)

;; ============================================================
;; SETTLEMENT
;; ============================================================

;; Move deal to SETTLEMENT state once all docs and gates are satisfied
(define-public (trigger-settlement (deal-id uint))
  (let ((deal (try! (get-deal-or-err deal-id))))
    (asserts! (is-party deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-CUSTOMS-CLEARED) ERR-INVALID-STATE)
    (asserts! (all-bits-set (get docs-submitted deal) (get docs-required deal))
              ERR-GATE-NOT-CLEARED)
    (asserts! (all-bits-set (get gates-cleared deal) (get gates-required deal))
              ERR-GATE-NOT-CLEARED)
    (asserts! (< stacks-block-height (get expiry-block deal)) ERR-DEADLINE-PASSED)
    (map-set deals { deal-id: deal-id } (merge deal { state: STATE-SETTLEMENT }))
    (print { event: "settlement-triggered", deal-id: deal-id })
    (ok true)
  )
)

;; Importer releases the full escrowed amount to exporter (minus platform fee)
(define-public (release-payment (deal-id uint))
  (let
    (
      (deal     (try! (get-deal-or-err deal-id)))
      (escrowed (get amount-escrowed deal))
      (fee      (get platform-fee deal))
      (payout   (- escrowed fee))
      (exporter (get exporter deal))
      (treasury (var-get platform-treasury))
    )
    (asserts! (is-eq tx-sender (get importer deal)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-SETTLEMENT) ERR-INVALID-STATE)
    (asserts! (> escrowed u0) ERR-INSUFFICIENT-FUNDS)
    (asserts! (>= escrowed fee) ERR-INSUFFICIENT-FUNDS)

    (try! (as-contract (stx-transfer? payout tx-sender exporter)))
    (try! (as-contract (stx-transfer? fee tx-sender treasury)))

    (map-set deals { deal-id: deal-id }
      (merge deal {
        state:           STATE-COMPLETED,
        amount-escrowed: u0,
        amount-released: (+ (get amount-released deal) payout)
      })
    )
    (var-set total-volume-stx      (+ (var-get total-volume-stx)      payout))
    (var-set total-deals-completed (+ (var-get total-deals-completed) u1))
    (print { event: "payment-released", deal-id: deal-id, exporter: exporter, payout: payout, fee: fee })
    (ok payout)
  )
)

;; Importer releases a scheduled partial payment to exporter
(define-public (release-partial
    (deal-id    uint)
    (amount     uint)
    (release-id uint))
  (let
    (
      (deal     (try! (get-deal-or-err deal-id)))
      (escrowed (get amount-escrowed deal))
      (fee      (calc-platform-fee amount))
      (payout   (- amount fee))
      (exporter (get exporter deal))
      (treasury (var-get platform-treasury))
    )
    (asserts! (is-eq tx-sender (get importer deal)) ERR-NOT-AUTHORIZED)
    (asserts! (get partial-shipment deal) ERR-INVALID-STATE)
    (asserts! (or (is-eq (get state deal) STATE-SETTLEMENT)
                  (is-eq (get state deal) STATE-CUSTOMS-CLEARED))
              ERR-INVALID-STATE)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= escrowed amount) ERR-INSUFFICIENT-FUNDS)

    (let ((sched (unwrap! (map-get? release-schedule { deal-id: deal-id, release-id: release-id })
                          ERR-DOCUMENT-NOT-FOUND)))
      (asserts! (not (get released sched)) ERR-ALREADY-CLEARED)
      (asserts! (is-eq (get amount sched) amount) ERR-INVALID-AMOUNT)

      (try! (as-contract (stx-transfer? payout tx-sender exporter)))
      (try! (as-contract (stx-transfer? fee tx-sender treasury)))

      (map-set release-schedule
        { deal-id: deal-id, release-id: release-id }
        (merge sched { released: true, released-at: stacks-block-height })
      )

      (let ((new-escrowed (- escrowed amount)))
        (map-set deals { deal-id: deal-id }
          (merge deal {
            amount-escrowed: new-escrowed,
            amount-released: (+ (get amount-released deal) payout),
            state: (if (is-eq new-escrowed u0) STATE-COMPLETED (get state deal))
          })
        )
      )
      (print { event: "partial-release", deal-id: deal-id, release-id: release-id, payout: payout, fee: fee })
      (ok payout)
    )
  )
)

;; Importer cancels a deal that has not yet been accepted by the exporter
(define-public (cancel-deal (deal-id uint))
  (let ((deal (try! (get-deal-or-err deal-id))))
    (asserts! (is-eq tx-sender (get importer deal)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-DRAFT) ERR-INVALID-STATE)
    (map-set deals { deal-id: deal-id } (merge deal { state: STATE-CANCELLED }))
    (print { event: "deal-cancelled", deal-id: deal-id, cancelled-by: tx-sender })
    (ok true)
  )
)

;; Importer reclaims escrowed STX after the LC expiry block has passed
(define-public (reclaim-expired (deal-id uint))
  (let
    (
      (deal     (try! (get-deal-or-err deal-id)))
      (escrowed (get amount-escrowed deal))
      (importer (get importer deal))
    )
    (asserts! (is-eq tx-sender importer) ERR-NOT-AUTHORIZED)
    (asserts! (>= stacks-block-height (get expiry-block deal)) ERR-DEADLINE-NOT-PASSED)
    (asserts! (not (is-eq (get state deal) STATE-COMPLETED))  ERR-INVALID-STATE)
    (asserts! (not (is-eq (get state deal) STATE-CANCELLED))  ERR-INVALID-STATE)
    (asserts! (not (is-eq (get state deal) STATE-DISPUTED))   ERR-DISPUTE-ACTIVE)
    (asserts! (> escrowed u0) ERR-INSUFFICIENT-FUNDS)

    (try! (as-contract (stx-transfer? escrowed tx-sender importer)))

    (map-set deals { deal-id: deal-id }
      (merge deal {
        state:           STATE-EXPIRED,
        amount-escrowed: u0,
        amount-refunded: (+ (get amount-refunded deal) escrowed)
      })
    )
    (print { event: "escrow-reclaimed", deal-id: deal-id, importer: importer, amount: escrowed })
    (ok escrowed)
  )
)

;; ============================================================
;; DISPUTE RESOLUTION
;; ============================================================

;; Either party can raise a dispute, freezing the escrow for arbitration
(define-public (raise-dispute (deal-id uint))
  (let ((deal (try! (get-deal-or-err deal-id))))
    (asserts! (is-party deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-ACTIVE)
                  (is-eq (get state deal) STATE-DOCS-SUBMITTED)
                  (is-eq (get state deal) STATE-CUSTOMS-PENDING)
                  (is-eq (get state deal) STATE-CUSTOMS-CLEARED)
                  (is-eq (get state deal) STATE-SETTLEMENT))
              ERR-INVALID-STATE)
    (asserts! (is-some (get arbitrator deal)) ERR-ARBITRATOR-NOT-SET)
    (asserts! (is-none (get dispute-raised-by deal)) ERR-DISPUTE-ACTIVE)

    (map-set deals { deal-id: deal-id }
      (merge deal {
        state:             STATE-DISPUTED,
        dispute-raised-by: (some tx-sender),
        dispute-raised-at: stacks-block-height
      })
    )
    (var-set total-deals-disputed (+ (var-get total-deals-disputed) u1))
    (print { event: "dispute-raised", deal-id: deal-id, raised-by: tx-sender })
    (ok true)
  )
)

;; Arbitrator awards full payout to exporter
(define-public (resolve-dispute-for-exporter (deal-id uint))
  (let
    (
      (deal     (try! (get-deal-or-err deal-id)))
      (escrowed (get amount-escrowed deal))
      (fee      (get platform-fee deal))
      (payout   (- escrowed fee))
      (exporter (get exporter deal))
      (treasury (var-get platform-treasury))
    )
    (asserts! (is-arbitrator deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-DISPUTED) ERR-NO-DISPUTE)
    (asserts! (> escrowed u0) ERR-INSUFFICIENT-FUNDS)

    (try! (as-contract (stx-transfer? payout tx-sender exporter)))
    (try! (as-contract (stx-transfer? fee tx-sender treasury)))

    (map-set deals { deal-id: deal-id }
      (merge deal {
        state:           STATE-COMPLETED,
        amount-escrowed: u0,
        amount-released: (+ (get amount-released deal) payout)
      })
    )
    (var-set total-deals-completed (+ (var-get total-deals-completed) u1))
    (print { event: "dispute-resolved-exporter", deal-id: deal-id, arbitrator: tx-sender, payout: payout })
    (ok payout)
  )
)

;; Arbitrator awards full refund to importer
(define-public (resolve-dispute-for-importer (deal-id uint))
  (let
    (
      (deal     (try! (get-deal-or-err deal-id)))
      (escrowed (get amount-escrowed deal))
      (importer (get importer deal))
    )
    (asserts! (is-arbitrator deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-DISPUTED) ERR-NO-DISPUTE)
    (asserts! (> escrowed u0) ERR-INSUFFICIENT-FUNDS)

    (try! (as-contract (stx-transfer? escrowed tx-sender importer)))

    (map-set deals { deal-id: deal-id }
      (merge deal {
        state:           STATE-CANCELLED,
        amount-escrowed: u0,
        amount-refunded: (+ (get amount-refunded deal) escrowed)
      })
    )
    (print { event: "dispute-resolved-importer", deal-id: deal-id, arbitrator: tx-sender, refund: escrowed })
    (ok escrowed)
  )
)

;; Arbitrator splits the escrow proportionally between both parties
(define-public (resolve-dispute-split (deal-id uint) (exporter-bps uint))
  (let
    (
      (deal         (try! (get-deal-or-err deal-id)))
      (escrowed     (get amount-escrowed deal))
      (fee          (get platform-fee deal))
      (net          (- escrowed fee))
      (exporter-cut (/ (* net exporter-bps) BPS-DENOMINATOR))
      (importer-cut (- net exporter-cut))
      (exporter     (get exporter deal))
      (importer     (get importer deal))
      (treasury     (var-get platform-treasury))
    )
    (asserts! (is-arbitrator deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get state deal) STATE-DISPUTED) ERR-NO-DISPUTE)
    (asserts! (<= exporter-bps BPS-DENOMINATOR) ERR-INVALID-AMOUNT)
    (asserts! (> escrowed fee) ERR-INSUFFICIENT-FUNDS)

    (try! (as-contract (stx-transfer? exporter-cut tx-sender exporter)))
    (try! (as-contract (stx-transfer? importer-cut tx-sender importer)))
    (try! (as-contract (stx-transfer? fee tx-sender treasury)))

    (map-set deals { deal-id: deal-id }
      (merge deal {
        state:           STATE-COMPLETED,
        amount-escrowed: u0,
        amount-released: (+ (get amount-released deal) exporter-cut),
        amount-refunded: (+ (get amount-refunded deal) importer-cut)
      })
    )
    (var-set total-deals-completed (+ (var-get total-deals-completed) u1))
    (print {
      event:        "dispute-split",
      deal-id:      deal-id,
      arbitrator:   tx-sender,
      exporter-cut: exporter-cut,
      importer-cut: importer-cut,
      fee:          fee
    })
    (ok { exporter-cut: exporter-cut, importer-cut: importer-cut })
  )
)

;; ============================================================
;; AMENDMENTS
;; ============================================================

;; Either party proposes a change to deal terms; counterparty must agree
(define-public (propose-amendment
    (deal-id               uint)
    (new-amount            (optional uint))
    (new-expiry-block      (optional uint))
    (new-shipment-deadline (optional uint))
    (reason                (string-ascii 256)))
  (let
    (
      (deal         (try! (get-deal-or-err deal-id)))
      (amendment-id (get amendment-count deal))
    )
    (asserts! (is-party deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-ACTIVE)
                  (is-eq (get state deal) STATE-DOCS-SUBMITTED))
              ERR-INVALID-STATE)
    (map-set amendments
      { deal-id: deal-id, amendment-id: amendment-id }
      {
        proposed-by:           tx-sender,
        new-amount:            new-amount,
        new-expiry-block:      new-expiry-block,
        new-shipment-deadline: new-shipment-deadline,
        reason:                reason,
        proposed-at:           stacks-block-height,
        exporter-agreed:       (is-eq tx-sender (get exporter deal)),
        importer-agreed:       (is-eq tx-sender (get importer deal)),
        applied:               false,
        rejected:              false
      }
    )
    (map-set deals { deal-id: deal-id }
      (merge deal { amendment-count: (+ amendment-id u1) })
    )
    (print { event: "amendment-proposed", deal-id: deal-id, amendment-id: amendment-id, proposed-by: tx-sender })
    (ok amendment-id)
  )
)

;; Counterparty agrees to an amendment; applied automatically when both agree
(define-public (agree-amendment (deal-id uint) (amendment-id uint))
  (let
    (
      (deal      (try! (get-deal-or-err deal-id)))
      (amendment (unwrap! (map-get? amendments { deal-id: deal-id, amendment-id: amendment-id })
                          ERR-AMENDMENT-NOT-FOUND))
    )
    (asserts! (is-party deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get applied amendment))  ERR-INVALID-STATE)
    (asserts! (not (get rejected amendment)) ERR-INVALID-STATE)

    (let
      (
        (new-exp-agreed (or (get exporter-agreed amendment) (is-eq tx-sender (get exporter deal))))
        (new-imp-agreed (or (get importer-agreed amendment) (is-eq tx-sender (get importer deal))))
        (both-agreed    (and new-exp-agreed new-imp-agreed))
      )
      (map-set amendments { deal-id: deal-id, amendment-id: amendment-id }
        (merge amendment {
          exporter-agreed: new-exp-agreed,
          importer-agreed: new-imp-agreed,
          applied:         both-agreed
        })
      )
      (if both-agreed
        (let
          (
            (new-amount (default-to (get amount-gross deal)      (get new-amount amendment)))
            (new-expiry (default-to (get expiry-block deal)      (get new-expiry-block amendment)))
            (new-ship   (default-to (get shipment-deadline deal) (get new-shipment-deadline amendment)))
          )
          (map-set deals { deal-id: deal-id }
            (merge deal { amount-gross: new-amount, expiry-block: new-expiry, shipment-deadline: new-ship })
          )
          (print { event: "amendment-applied", deal-id: deal-id, amendment-id: amendment-id })
          true
        )
        true
      )
    )
    (ok true)
  )
)

;; Either party rejects a pending amendment
(define-public (reject-amendment (deal-id uint) (amendment-id uint))
  (let
    (
      (deal      (try! (get-deal-or-err deal-id)))
      (amendment (unwrap! (map-get? amendments { deal-id: deal-id, amendment-id: amendment-id })
                          ERR-AMENDMENT-NOT-FOUND))
    )
    (asserts! (is-party deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get applied amendment))  ERR-INVALID-STATE)
    (asserts! (not (get rejected amendment)) ERR-INVALID-STATE)
    (map-set amendments { deal-id: deal-id, amendment-id: amendment-id }
      (merge amendment { rejected: true })
    )
    (print { event: "amendment-rejected", deal-id: deal-id, amendment-id: amendment-id, rejected-by: tx-sender })
    (ok true)
  )
)

;; ============================================================
;; RELEASE SCHEDULE MANAGEMENT
;; ============================================================

;; Importer pre-defines a partial-payment tranche (requires partial-shipment = true)
(define-public (add-release-schedule-entry
    (deal-id    uint)
    (release-id uint)
    (amount     uint)
    (condition  (string-ascii 128)))
  (let ((deal (try! (get-deal-or-err deal-id))))
    (asserts! (is-eq tx-sender (get importer deal)) ERR-NOT-AUTHORIZED)
    (asserts! (get partial-shipment deal) ERR-INVALID-STATE)
    (asserts! (is-eq (get state deal) STATE-ACTIVE) ERR-INVALID-STATE)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts!
      (is-none (map-get? release-schedule { deal-id: deal-id, release-id: release-id }))
      ERR-DOCUMENT-ALREADY-EXISTS
    )
    (map-set release-schedule
      { deal-id: deal-id, release-id: release-id }
      { amount: amount, condition: condition, released: false, released-at: u0 }
    )
    (print { event: "schedule-entry-added", deal-id: deal-id, release-id: release-id, amount: amount })
    (ok true)
  )
)

;; ============================================================
;; PARTY MANAGEMENT
;; ============================================================

;; Either principal party may add a third-party observer/actor
(define-public (add-deal-party
    (deal-id uint)
    (party   principal)
    (role    (string-ascii 32)))
  (let
    (
      (deal  (try! (get-deal-or-err deal-id)))
      (count (default-to { count: u0 } (map-get? deal-party-count { deal-id: deal-id })))
    )
    (asserts! (is-party deal-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq (get state deal) STATE-DRAFT)
                  (is-eq (get state deal) STATE-ACTIVE))
              ERR-INVALID-STATE)
    (asserts! (< (get count count) MAX-PARTIES) ERR-MAX-PARTIES-REACHED)
    (asserts!
      (is-none (map-get? deal-parties { deal-id: deal-id, party: party }))
      ERR-PARTY-ALREADY-ADDED
    )
    (map-set deal-parties
      { deal-id: deal-id, party: party }
      { role: role, added-at: stacks-block-height, active: true }
    )
    (map-set deal-party-count { deal-id: deal-id } { count: (+ (get count count) u1) })
    (print { event: "party-added", deal-id: deal-id, party: party, role: role })
    (ok true)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-deal (deal-id uint))
  (map-get? deals { deal-id: deal-id })
)

(define-read-only (get-deal-state (deal-id uint))
  (match (map-get? deals { deal-id: deal-id })
    deal (ok (get state deal))
    ERR-DEAL-NOT-FOUND
  )
)

(define-read-only (get-document (deal-id uint) (doc-type uint))
  (map-get? trade-documents { deal-id: deal-id, doc-type: doc-type })
)

(define-read-only (get-clearance-gate (deal-id uint) (gate-type uint))
  (map-get? clearance-gates { deal-id: deal-id, gate-type: gate-type })
)

(define-read-only (get-gate-authority (authority principal))
  (map-get? gate-authorities { authority: authority })
)

(define-read-only (get-exchange-rate (currency uint))
  (map-get? currency-oracles { currency: currency })
)

(define-read-only (get-amendment (deal-id uint) (amendment-id uint))
  (map-get? amendments { deal-id: deal-id, amendment-id: amendment-id })
)

(define-read-only (get-release-entry (deal-id uint) (release-id uint))
  (map-get? release-schedule { deal-id: deal-id, release-id: release-id })
)

(define-read-only (get-deal-party (deal-id uint) (party principal))
  (map-get? deal-parties { deal-id: deal-id, party: party })
)

(define-read-only (get-escrow-balance (deal-id uint))
  (match (map-get? deals { deal-id: deal-id })
    deal (ok (get amount-escrowed deal))
    ERR-DEAL-NOT-FOUND
  )
)

(define-read-only (is-deal-expired (deal-id uint))
  (match (map-get? deals { deal-id: deal-id })
    deal (ok (>= stacks-block-height (get expiry-block deal)))
    ERR-DEAL-NOT-FOUND
  )
)

(define-read-only (are-all-docs-submitted (deal-id uint))
  (match (map-get? deals { deal-id: deal-id })
    deal (ok (all-bits-set (get docs-submitted deal) (get docs-required deal)))
    ERR-DEAL-NOT-FOUND
  )
)

(define-read-only (are-all-gates-cleared (deal-id uint))
  (match (map-get? deals { deal-id: deal-id })
    deal (ok (all-bits-set (get gates-cleared deal) (get gates-required deal)))
    ERR-DEAL-NOT-FOUND
  )
)

(define-read-only (get-platform-stats)
  {
    total-volume-stx:      (var-get total-volume-stx),
    total-deals-completed: (var-get total-deals-completed),
    total-deals-disputed:  (var-get total-deals-disputed),
    current-deal-nonce:    (var-get deal-nonce),
    treasury:              (var-get platform-treasury)
  }
)

(define-read-only (estimate-stx-for-deal (deal-id uint))
  (match (map-get? deals { deal-id: deal-id })
    deal
      (if (is-eq (get currency deal) CURRENCY-STX)
        (ok (get amount-gross deal))
        (match (map-get? currency-oracles { currency: (get currency deal) })
          oracle (ok (/ (* (get amount-gross deal) (get rate-to-stx oracle)) u1000000))
          ERR-ORACLE-NOT-FOUND
        )
      )
    ERR-DEAL-NOT-FOUND
  )
)
