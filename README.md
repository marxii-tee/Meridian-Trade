# Meridian-Trade

International trade escrow smart contract built on the Stacks blockchain. Meridian-Trade implements letter-of-credit (LC) logic, multi-stage customs clearance gates, trade document presentment, multi-currency settlement via oracle-priced exchange rates, dispute arbitration, and bilateral amendment workflows for cross-border commercial deals.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
  - [Deal State Machine](#deal-state-machine)
  - [Clearance Gates](#clearance-gates)
  - [Document Types](#document-types)
  - [Supported Currencies](#supported-currencies)
  - [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Admin Functions](#admin-functions)
  - [Deal Lifecycle](#deal-lifecycle)
  - [Document Management](#document-management)
  - [Customs Clearance](#customs-clearance)
  - [Settlement](#settlement)
  - [Dispute Resolution](#dispute-resolution)
  - [Amendments](#amendments)
  - [Release Schedule Management](#release-schedule-management)
  - [Party Management](#party-management)
  - [Read-Only Functions](#read-only-functions)
- [Platform Fees](#platform-fees)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Overview

Meridian-Trade digitises the traditional letter-of-credit process on-chain. An importer (LC applicant) creates a deal, the exporter (LC beneficiary) accepts the terms, the importer deposits STX into the contract's escrow, and funds are only released after all required trade documents have been verified and all customs clearance gates have been stamped by registered authorities. Disputes can be escalated to a pre-agreed arbitrator who may award the full balance to either party or split it proportionally.

---

## Features

- **Letter-of-credit escrow** — Funds are locked until all documentary and physical compliance conditions are satisfied, mirroring UCP 600 concepts on-chain.
- **Document presentment gate** — Exporter submits required trade documents (bill of lading, commercial invoice, certificate of origin, etc.) as SHA-256 hash commitments. Importer or arbitrator verifies or rejects each document.
- **Multi-stage customs clearance** — Up to five distinct gate types (export customs, import customs, phytosanitary, quality inspection, payment documents) are tracked via bitmasks. Each gate is assigned to a registered authority.
- **Multi-currency settlement** — Deals can be denominated in STX, BTC, USD, EUR, GBP, JPY, or CNY. Foreign-currency amounts are converted to micro-STX at deal funding time using on-chain oracle rates.
- **Partial shipment support** — Importer can pre-define a release schedule of tranches. Each tranche is released independently once conditions are met.
- **Bilateral amendments** — Either party may propose changes to the deal amount, expiry block, or shipment deadline. The amendment is applied automatically only after both parties agree.
- **Dispute arbitration** — A dispute freezes the escrow and routes resolution to a pre-assigned arbitrator who can award to exporter, award to importer, or split the balance at any basis-point ratio.
- **Expired deal reclaim** — If the LC expiry block passes before completion, the importer can reclaim the full escrowed balance.
- **Third-party roles** — Freight forwarders, issuing banks, and other observers can be registered against a deal (up to five additional parties).
- **Platform fee** — A 50 basis-point (0.5 %) fee is deducted from each settlement and directed to a configurable treasury address.

---

## Architecture

### Deal State Machine

```
DRAFT (0)
  |-- accept-deal (exporter) --> ACTIVE (1)
  |-- cancel-deal (importer) --> CANCELLED (8)

ACTIVE (1)
  |-- fund-escrow (importer) stays ACTIVE
  |-- submit-document --> DOCS-SUBMITTED (2)
  |-- raise-dispute --> DISPUTED (7)
  |-- expiry passed --> reclaim-expired --> EXPIRED (9)

DOCS-SUBMITTED (2)
  |-- verify-document (last required doc) --> CUSTOMS-PENDING (3)
  |-- raise-dispute --> DISPUTED (7)

CUSTOMS-PENDING (3)
  |-- clear-gate (last required gate) --> CUSTOMS-CLEARED (4)
  |-- raise-dispute --> DISPUTED (7)

CUSTOMS-CLEARED (4)
  |-- trigger-settlement --> SETTLEMENT (5)
  |-- raise-dispute --> DISPUTED (7)

SETTLEMENT (5)
  |-- release-payment --> COMPLETED (6)
  |-- release-partial (last tranche) --> COMPLETED (6)
  |-- raise-dispute --> DISPUTED (7)

DISPUTED (7)
  |-- resolve-dispute-for-exporter --> COMPLETED (6)
  |-- resolve-dispute-for-importer --> CANCELLED (8)
  |-- resolve-dispute-split --> COMPLETED (6)
```

### Clearance Gates

Gates are tracked as a bitmask stored in the deal record. Each gate type maps to a unique bit position.

| Gate Type Constant    | ID  | Bit  | Description                        |
|-----------------------|-----|------|------------------------------------|
| GATE-EXPORT-CUSTOMS   | u1  | 1    | Origin country customs clearance   |
| GATE-IMPORT-CUSTOMS   | u2  | 2    | Destination country customs        |
| GATE-PHYTOSANITARY    | u3  | 4    | Plant/food health inspection       |
| GATE-QUALITY-INSPECT  | u4  | 8    | Third-party quality certification  |
| GATE-PAYMENT-DOCS     | u5  | 16   | Payment document compliance check  |

### Document Types

Required documents are also tracked as a bitmask. Exporter submits each document individually; importer verifies or rejects.

| Document Constant        | ID  | Bit  | Description                    |
|--------------------------|-----|------|--------------------------------|
| DOC-BILL-OF-LADING       | u1  | 1    | Carrier receipt and title      |
| DOC-COMMERCIAL-INVOICE   | u2  | 2    | Seller's invoice               |
| DOC-PACKING-LIST         | u3  | 4    | Itemised packing details       |
| DOC-CERTIFICATE-ORIGIN   | u4  | 8    | Country-of-origin certificate  |
| DOC-INSPECTION-CERT      | u5  | 16   | Pre-shipment inspection report |
| DOC-INSURANCE-CERT       | u6  | 32   | Cargo insurance certificate    |
| DOC-CUSTOMS-DECLARATION  | u7  | 64   | Customs declaration form       |

### Supported Currencies

| Constant      | ID  | Notes                                        |
|---------------|-----|----------------------------------------------|
| CURRENCY-STX  | u0  | Native; no oracle required                   |
| CURRENCY-BTC  | u1  | Requires oracle registration                 |
| CURRENCY-USD  | u2  | Requires oracle registration                 |
| CURRENCY-EUR  | u3  | Requires oracle registration                 |
| CURRENCY-GBP  | u4  | Requires oracle registration                 |
| CURRENCY-JPY  | u5  | Requires oracle registration                 |
| CURRENCY-CNY  | u6  | Requires oracle registration                 |

Oracle rates are expressed as micro-STX per one currency unit, scaled by 1,000,000. For example, if 1 USD = 2 STX, the rate value submitted is `2,000,000`.

### Error Codes

| Constant                   | Code | Trigger Condition                                       |
|----------------------------|------|---------------------------------------------------------|
| ERR-NOT-AUTHORIZED         | u100 | Caller does not have the required role                  |
| ERR-DEAL-NOT-FOUND         | u101 | Requested deal-id does not exist                        |
| ERR-DEAL-ALREADY-EXISTS    | u102 | Attempted duplicate deal creation                       |
| ERR-INVALID-STATE          | u103 | Function called in a disallowed deal state              |
| ERR-INSUFFICIENT-FUNDS     | u104 | Escrowed balance is too low for the operation           |
| ERR-DEADLINE-PASSED        | u105 | Block height is past expiry or shipment deadline        |
| ERR-DEADLINE-NOT-PASSED    | u106 | Reclaim called before the expiry block                  |
| ERR-DOCUMENT-NOT-FOUND     | u107 | Requested document does not exist or is not required    |
| ERR-DOCUMENT-ALREADY-EXISTS| u108 | Duplicate document submission                           |
| ERR-GATE-NOT-FOUND         | u109 | Gate type not registered or not required                |
| ERR-GATE-NOT-CLEARED       | u110 | Settlement triggered before all gates are cleared       |
| ERR-ALREADY-CLEARED        | u111 | Gate or document already in cleared/verified state      |
| ERR-INVALID-AMOUNT         | u112 | Zero or out-of-range amount provided                    |
| ERR-INVALID-CURRENCY       | u113 | Currency code unsupported or oracle inactive            |
| ERR-ORACLE-NOT-FOUND       | u114 | No oracle registered for the requested currency         |
| ERR-PARTY-ALREADY-ADDED    | u115 | Principal already registered as a deal party            |
| ERR-MAX-PARTIES-REACHED    | u116 | Additional party limit (5) already reached              |
| ERR-AMENDMENT-NOT-FOUND    | u117 | Requested amendment-id does not exist                   |
| ERR-AMENDMENT-PENDING      | u118 | An unresolved amendment is still open                   |
| ERR-DISPUTE-ACTIVE         | u119 | Operation blocked while a dispute is in progress        |
| ERR-NO-DISPUTE             | u120 | Arbitration function called on a non-disputed deal      |
| ERR-ARBITRATOR-NOT-SET     | u121 | Dispute raised but no arbitrator assigned to deal       |
| ERR-SELF-DEAL              | u122 | Importer and exporter are the same principal            |

---

## Contract Functions

### Admin Functions

These functions are callable only by `CONTRACT-OWNER`, the principal that deployed the contract.

---

#### `set-platform-treasury`

```clarity
(define-public (set-platform-treasury (new-treasury principal))
```

| Parameter       | Type        | Description                              |
|-----------------|-------------|------------------------------------------|
| `new-treasury`  | `principal` | New address to receive all platform fees |

Updates the treasury address. Platform fees from all future settlements will be routed to this address. Returns `(ok true)`.

---

#### `register-gate-authority`

```clarity
(define-public (register-gate-authority
    (authority  principal)
    (name       (string-ascii 64))
    (gate-types uint))
```

| Parameter    | Type               | Description                                         |
|--------------|--------------------|-----------------------------------------------------|
| `authority`  | `principal`        | Wallet or contract address of the inspection body   |
| `name`       | `string-ascii 64`  | Human-readable name of the authority                |
| `gate-types` | `uint`             | Bitmask of gate types this authority may clear      |

Registers a trusted customs or inspection authority. The `gate-types` bitmask is constructed by OR-ing the bit values of the gates the authority is permitted to clear (e.g. export customs + import customs = `1 | 2 = 3`). Returns `(ok true)`.

---

#### `deactivate-gate-authority`

```clarity
(define-public (deactivate-gate-authority (authority principal))
```

| Parameter   | Type        | Description                     |
|-------------|-------------|---------------------------------|
| `authority` | `principal` | Address of the authority to deactivate |

Marks an authority as inactive without deleting historical clearance records. Deactivated authorities can no longer be assigned to new gates. Returns `(ok true)`.

---

#### `set-currency-oracle`

```clarity
(define-public (set-currency-oracle
    (currency     uint)
    (oracle       principal)
    (initial-rate uint))
```

| Parameter      | Type        | Description                                                    |
|----------------|-------------|----------------------------------------------------------------|
| `currency`     | `uint`      | Currency ID constant (e.g. `CURRENCY-USD = u2`)                |
| `oracle`       | `principal` | Principal authorised to submit rate updates for this currency  |
| `initial-rate` | `uint`      | Initial micro-STX per currency unit, scaled x1,000,000         |

Registers an exchange-rate oracle for a foreign currency. The oracle principal is the only address permitted to call `update-exchange-rate` for this currency. Returns `(ok true)`.

---

#### `update-exchange-rate`

```clarity
(define-public (update-exchange-rate (currency uint) (new-rate uint))
```

| Parameter  | Type   | Description                                             |
|------------|--------|---------------------------------------------------------|
| `currency` | `uint` | Currency ID of the oracle to update                     |
| `new-rate` | `uint` | New micro-STX per currency unit, scaled x1,000,000      |

Called by the registered oracle principal to update the exchange rate. Must be called before each `fund-escrow` for deals denominated in foreign currency to ensure accurate conversion. Returns `(ok true)`.

---

### Deal Lifecycle

#### `create-deal`

```clarity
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
```

| Parameter           | Type                  | Description                                                                  |
|---------------------|-----------------------|------------------------------------------------------------------------------|
| `exporter`          | `principal`           | Seller / LC beneficiary; must differ from `tx-sender`                        |
| `arbitrator`        | `(optional principal)`| Optional arbitrator; required to raise a dispute later                       |
| `currency`          | `uint`                | Settlement currency ID; must be STX or have a registered oracle              |
| `amount-gross`      | `uint`                | Total deal value in micro-STX (STX deals) or smallest foreign currency units |
| `description`       | `string-ascii 256`    | Human-readable deal description                                              |
| `incoterm`          | `string-ascii 11`     | Incoterms code (e.g. `"FOB"`, `"CIF"`, `"DAP"`)                             |
| `origin-country`    | `string-ascii 3`      | ISO 3166-1 alpha-3 code of origin country                                    |
| `dest-country`      | `string-ascii 3`      | ISO 3166-1 alpha-3 code of destination country                               |
| `expiry-block`      | `uint`                | Stacks block height at which the LC expires                                  |
| `shipment-deadline` | `uint`                | Stacks block height by which documents must be submitted                     |
| `gates-required`    | `uint`                | Bitmask of clearance gates required for this deal                            |
| `docs-required`     | `uint`                | Bitmask of trade documents required for this deal                            |
| `partial-shipment`  | `bool`                | Whether partial payment tranches are permitted                               |
| `transhipment`      | `bool`                | Whether transhipment of goods is permitted                                   |

Called by the importer. Creates a new deal in `STATE-DRAFT` and returns `(ok deal-id)`. The `deal-id` is an auto-incremented uint starting at `u0`.

**Bitmask construction examples:**

To require export customs and phytosanitary gates: `1 + 4 = 5` (`gates-required = u5`).

To require bill of lading and commercial invoice: `1 + 2 = 3` (`docs-required = u3`).

---

#### `accept-deal`

```clarity
(define-public (accept-deal (deal-id uint))
```

| Parameter  | Type   | Description              |
|------------|--------|--------------------------|
| `deal-id`  | `uint` | Target deal identifier   |

Called by the exporter to accept the LC terms. Transitions deal from `DRAFT` to `ACTIVE`. Must be called before `fund-escrow`. Returns `(ok true)`.

---

#### `fund-escrow`

```clarity
(define-public (fund-escrow (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Called by the importer after the exporter has accepted. Converts `amount-gross` to micro-STX via the oracle (if a foreign currency deal) and transfers the full amount from the importer's wallet into contract custody. Records the escrowed balance and calculates the platform fee. Returns `(ok stx-amount)`.

---

#### `cancel-deal`

```clarity
(define-public (cancel-deal (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Callable by the importer only while the deal is in `DRAFT` state (i.e. before the exporter has accepted and before any funds are deposited). Transitions to `CANCELLED`. Returns `(ok true)`.

---

#### `reclaim-expired`

```clarity
(define-public (reclaim-expired (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Callable by the importer once `stacks-block-height >= expiry-block`. Returns the full escrowed balance to the importer and transitions the deal to `EXPIRED`. The deal must not be in `COMPLETED`, `CANCELLED`, or `DISPUTED` state. Returns `(ok escrowed-amount)`.

---

### Document Management

#### `submit-document`

```clarity
(define-public (submit-document
    (deal-id  uint)
    (doc-type uint)
    (doc-hash (buff 32))
    (doc-uri  (string-ascii 128)))
```

| Parameter  | Type              | Description                                        |
|------------|-------------------|----------------------------------------------------|
| `deal-id`  | `uint`            | Target deal identifier                             |
| `doc-type` | `uint`            | Document type constant (e.g. `DOC-BILL-OF-LADING`) |
| `doc-hash` | `(buff 32)`       | SHA-256 hash of the document content (32 bytes)    |
| `doc-uri`  | `string-ascii 128`| URI pointing to the off-chain document             |

Called by the exporter. Registers a document hash commitment on-chain. The document must be listed in the deal's `docs-required` bitmask. Only one submission per `(deal-id, doc-type)` pair is allowed; use `resubmit-document` after rejection. Transitions deal to `DOCS-SUBMITTED`. Returns `(ok true)`.

---

#### `verify-document`

```clarity
(define-public (verify-document (deal-id uint) (doc-type uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |
| `doc-type` | `uint` | Document type constant |

Called by the importer or arbitrator. Marks the document as verified and sets the corresponding bit in `docs-submitted`. If all required documents are now verified, the deal automatically transitions to `CUSTOMS-PENDING`. Returns `(ok true)`.

---

#### `reject-document`

```clarity
(define-public (reject-document
    (deal-id        uint)
    (doc-type       uint)
    (rejection-note (string-ascii 128)))
```

| Parameter        | Type               | Description                                 |
|------------------|--------------------|---------------------------------------------|
| `deal-id`        | `uint`             | Target deal identifier                      |
| `doc-type`       | `uint`             | Document type constant                      |
| `rejection-note` | `string-ascii 128` | Reason for rejection (stored on-chain)      |

Called by the importer. Marks the document as rejected, blocking progression until the exporter resubmits. Returns `(ok true)`.

---

#### `resubmit-document`

```clarity
(define-public (resubmit-document
    (deal-id  uint)
    (doc-type uint)
    (doc-hash (buff 32))
    (doc-uri  (string-ascii 128)))
```

| Parameter  | Type               | Description                                    |
|------------|--------------------|------------------------------------------------|
| `deal-id`  | `uint`             | Target deal identifier                         |
| `doc-type` | `uint`             | Document type constant                         |
| `doc-hash` | `(buff 32)`        | SHA-256 hash of the revised document           |
| `doc-uri`  | `string-ascii 128` | URI pointing to the revised off-chain document |

Called by the exporter to replace a previously rejected document. Resets the verification and rejection flags so the importer can review again. Returns `(ok true)`.

---

### Customs Clearance

#### `register-clearance-gate`

```clarity
(define-public (register-clearance-gate
    (deal-id   uint)
    (gate-type uint)
    (authority principal))
```

| Parameter   | Type        | Description                                         |
|-------------|-------------|-----------------------------------------------------|
| `deal-id`   | `uint`      | Target deal identifier                              |
| `gate-type` | `uint`      | Gate type constant (e.g. `GATE-EXPORT-CUSTOMS`)     |
| `authority` | `principal` | Registered gate authority to assign to this gate    |

Called by the importer. Assigns a registered and active gate authority to a specific clearance gate for the deal. The authority must be registered via `register-gate-authority` and must have the relevant gate type in its `gate-types` bitmask. Returns `(ok true)`.

---

#### `clear-gate`

```clarity
(define-public (clear-gate
    (deal-id        uint)
    (gate-type      uint)
    (reference-code (string-ascii 64))
    (notes          (string-ascii 256)))
```

| Parameter        | Type               | Description                                            |
|------------------|--------------------|--------------------------------------------------------|
| `deal-id`        | `uint`             | Target deal identifier                                 |
| `gate-type`      | `uint`             | Gate type constant to clear                            |
| `reference-code` | `string-ascii 64`  | Official reference or stamp number issued by authority |
| `notes`          | `string-ascii 256` | Additional notes from the inspection authority         |

Called by the assigned gate authority. Records the clearance on-chain with a reference code. If all required gates are now cleared, the deal automatically transitions from `CUSTOMS-PENDING` to `CUSTOMS-CLEARED`. Returns `(ok true)`.

---

### Settlement

#### `trigger-settlement`

```clarity
(define-public (trigger-settlement (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Called by either party. Verifies that all required documents are submitted and all required gates are cleared, then transitions the deal from `CUSTOMS-CLEARED` to `SETTLEMENT`. Returns `(ok true)`.

---

#### `release-payment`

```clarity
(define-public (release-payment (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Called by the importer while deal is in `SETTLEMENT` state. Transfers the net escrowed amount (gross minus platform fee) to the exporter and transfers the platform fee to the treasury. Transitions deal to `COMPLETED`. Returns `(ok payout-amount)`.

---

#### `release-partial`

```clarity
(define-public (release-partial
    (deal-id    uint)
    (amount     uint)
    (release-id uint))
```

| Parameter    | Type   | Description                                                   |
|--------------|--------|---------------------------------------------------------------|
| `deal-id`    | `uint` | Target deal identifier                                        |
| `amount`     | `uint` | Micro-STX amount to release (must match schedule entry)       |
| `release-id` | `uint` | Release schedule entry identifier                             |

Called by the importer on deals with `partial-shipment = true`. Releases a single pre-defined tranche from the escrow to the exporter. A platform fee is deducted from each tranche. If the remaining escrow reaches zero, the deal transitions to `COMPLETED`. Returns `(ok payout-amount)`.

---

### Dispute Resolution

#### `raise-dispute`

```clarity
(define-public (raise-dispute (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Called by either party. Freezes the escrow and transitions the deal to `DISPUTED`. An arbitrator must have been assigned at deal creation. Only one active dispute is permitted per deal. Returns `(ok true)`.

---

#### `resolve-dispute-for-exporter`

```clarity
(define-public (resolve-dispute-for-exporter (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Called by the arbitrator. Awards the full net balance (escrowed minus platform fee) to the exporter and routes the fee to the treasury. Transitions deal to `COMPLETED`. Returns `(ok payout-amount)`.

---

#### `resolve-dispute-for-importer`

```clarity
(define-public (resolve-dispute-for-importer (deal-id uint))
```

| Parameter  | Type   | Description            |
|------------|--------|------------------------|
| `deal-id`  | `uint` | Target deal identifier |

Called by the arbitrator. Returns the full escrowed balance to the importer. Transitions deal to `CANCELLED`. No platform fee is charged on full importer awards. Returns `(ok refund-amount)`.

---

#### `resolve-dispute-split`

```clarity
(define-public (resolve-dispute-split (deal-id uint) (exporter-bps uint))
```

| Parameter      | Type   | Description                                                          |
|----------------|--------|----------------------------------------------------------------------|
| `deal-id`      | `uint` | Target deal identifier                                               |
| `exporter-bps` | `uint` | Exporter's share in basis points (0–10000); remainder goes to importer |

Called by the arbitrator. Deducts the platform fee from the net escrow, then splits the remainder between both parties according to the basis-point ratio. Transitions deal to `COMPLETED`. Returns `(ok { exporter-cut, importer-cut })`.

---

### Amendments

#### `propose-amendment`

```clarity
(define-public (propose-amendment
    (deal-id               uint)
    (new-amount            (optional uint))
    (new-expiry-block      (optional uint))
    (new-shipment-deadline (optional uint))
    (reason                (string-ascii 256)))
```

| Parameter               | Type               | Description                                           |
|-------------------------|--------------------|-------------------------------------------------------|
| `deal-id`               | `uint`             | Target deal identifier                                |
| `new-amount`            | `(optional uint)`  | Revised gross amount; `none` keeps the current value  |
| `new-expiry-block`      | `(optional uint)`  | Revised LC expiry block; `none` keeps current value   |
| `new-shipment-deadline` | `(optional uint)`  | Revised shipment deadline; `none` keeps current value |
| `reason`                | `string-ascii 256` | Explanation for the proposed amendment                |

Called by either party while deal is `ACTIVE` or `DOCS-SUBMITTED`. Creates a new amendment record with the proposer's consent pre-set to `true`. Returns `(ok amendment-id)`.

---

#### `agree-amendment`

```clarity
(define-public (agree-amendment (deal-id uint) (amendment-id uint))
```

| Parameter      | Type   | Description             |
|----------------|--------|-------------------------|
| `deal-id`      | `uint` | Target deal identifier  |
| `amendment-id` | `uint` | Amendment to agree to   |

Called by the counterparty. Once both parties have called this function for the same amendment, it is automatically applied to the live deal record (amount, expiry, and/or shipment deadline are updated). Returns `(ok true)`.

---

#### `reject-amendment`

```clarity
(define-public (reject-amendment (deal-id uint) (amendment-id uint))
```

| Parameter      | Type   | Description              |
|----------------|--------|--------------------------|
| `deal-id`      | `uint` | Target deal identifier   |
| `amendment-id` | `uint` | Amendment to reject      |

Called by either party to permanently close a pending amendment without applying it. Returns `(ok true)`.

---

### Release Schedule Management

#### `add-release-schedule-entry`

```clarity
(define-public (add-release-schedule-entry
    (deal-id    uint)
    (release-id uint)
    (amount     uint)
    (condition  (string-ascii 128)))
```

| Parameter    | Type               | Description                                                   |
|--------------|--------------------|---------------------------------------------------------------|
| `deal-id`    | `uint`             | Target deal identifier                                        |
| `release-id` | `uint`             | Unique identifier for this tranche (caller-assigned)          |
| `amount`     | `uint`             | Micro-STX amount for this tranche                             |
| `condition`  | `string-ascii 128` | Human-readable condition that must be satisfied for release   |

Called by the importer on deals with `partial-shipment = true` while in `ACTIVE` state. Defines a payment tranche that can later be triggered with `release-partial`. Returns `(ok true)`.

---

### Party Management

#### `add-deal-party`

```clarity
(define-public (add-deal-party
    (deal-id uint)
    (party   principal)
    (role    (string-ascii 32)))
```

| Parameter  | Type              | Description                                                        |
|------------|-------------------|--------------------------------------------------------------------|
| `deal-id`  | `uint`            | Target deal identifier                                             |
| `party`    | `principal`       | Third-party principal to add (freight forwarder, issuing bank, etc.) |
| `role`     | `string-ascii 32` | Role description (e.g. `"freight-forwarder"`, `"issuing-bank"`)   |

Called by either the importer or exporter while the deal is in `DRAFT` or `ACTIVE` state. A maximum of five additional parties may be registered per deal. Returns `(ok true)`.

---

### Read-Only Functions

| Function                   | Parameters                        | Returns                                                    | Description                                                           |
|----------------------------|-----------------------------------|------------------------------------------------------------|-----------------------------------------------------------------------|
| `get-deal`                 | `deal-id uint`                    | `(optional deal-tuple)`                                    | Full deal record or `none`                                            |
| `get-deal-state`           | `deal-id uint`                    | `(response uint uint)`                                     | Current state uint or `ERR-DEAL-NOT-FOUND`                            |
| `get-document`             | `deal-id uint, doc-type uint`     | `(optional document-tuple)`                                | Document record or `none`                                             |
| `get-clearance-gate`       | `deal-id uint, gate-type uint`    | `(optional gate-tuple)`                                    | Gate record or `none`                                                 |
| `get-gate-authority`       | `authority principal`             | `(optional authority-tuple)`                               | Authority record or `none`                                            |
| `get-exchange-rate`        | `currency uint`                   | `(optional oracle-tuple)`                                  | Oracle record including current rate or `none`                        |
| `get-amendment`            | `deal-id uint, amendment-id uint` | `(optional amendment-tuple)`                               | Amendment record or `none`                                            |
| `get-release-entry`        | `deal-id uint, release-id uint`   | `(optional schedule-tuple)`                                | Release schedule entry or `none`                                      |
| `get-deal-party`           | `deal-id uint, party principal`   | `(optional party-tuple)`                                   | Third-party record or `none`                                          |
| `get-escrow-balance`       | `deal-id uint`                    | `(response uint uint)`                                     | Current escrowed micro-STX or error                                   |
| `is-deal-expired`          | `deal-id uint`                    | `(response bool uint)`                                     | `true` if current block >= expiry-block                               |
| `are-all-docs-submitted`   | `deal-id uint`                    | `(response bool uint)`                                     | `true` if all required documents are verified                         |
| `are-all-gates-cleared`    | `deal-id uint`                    | `(response bool uint)`                                     | `true` if all required gates are cleared                              |
| `get-platform-stats`       | —                                 | `{ total-volume-stx, total-deals-completed, total-deals-disputed, current-deal-nonce, treasury }` | Aggregate platform statistics |
| `estimate-stx-for-deal`    | `deal-id uint`                    | `(response uint uint)`                                     | Estimated micro-STX equivalent of `amount-gross` at current oracle rate |

---

## Platform Fees

A 50 basis-point (0.5 %) fee is applied to each settlement:

```
platform-fee = (amount * 50) / 10000
```

The fee is calculated from the gross escrowed STX amount. Exporters receive the net payout after fee deduction. The treasury address defaults to `CONTRACT-OWNER` at deployment and can be updated with `set-platform-treasury`.

For dispute splits, the fee is deducted from the net balance before the ratio is applied.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later (for integration tests)
- [Stacks CLI](https://docs.stacks.co/docs/cli) (for mainnet/testnet deployment)

### Install Clarinet

**macOS (Homebrew):**
```bash
brew install clarinet
```

**Linux / Windows (via Cargo):**
```bash
cargo install clarinet
```

**Verify installation:**
```bash
clarinet --version
```

### Clone the Repository

```bash
git clone https://github.com/your-org/meridian-trade.git
cd meridian-trade
```

### Project Structure

```
meridian-trade/
├── contracts/
│   └── meridian-trade.clar
├── tests/
│   └── meridian-trade_test.ts
├── Clarinet.toml
└── README.md
```

### Clarinet.toml

Ensure your `Clarinet.toml` references the contract correctly:

```toml
[project]
name = "meridian-trade"
requirements = []

[contracts.meridian-trade]
path = "contracts/meridian-trade.clar"
clarity_version = 2
epoch = "2.5"
```

---

## Testing

### Run All Tests

```bash
clarinet test
```

### Run Tests with Coverage

```bash
clarinet test --coverage
```

### Interactive Console

Open a REPL with the contract pre-loaded:

```bash
clarinet console
```

### Example REPL Session

```clarity
;; Create a deal (as importer ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)
(contract-call? .meridian-trade create-deal
  'ST2CY5V39NHDPWSXMW9QDT3HC3GD6Q6XX4CFRK9AG  ;; exporter
  (some 'ST2JHG361ZXG51QTKY2NQCVBPPRRE2KZB1HR05NNC) ;; arbitrator
  u2            ;; CURRENCY-USD
  u1000000000   ;; $1,000.00 (in cents x1e6 scaled representation)
  "Electronics components FOB Shanghai"
  "FOB"
  "CHN"
  "USA"
  u150000       ;; expiry block
  u140000       ;; shipment deadline
  u3            ;; gates-required: export + import customs
  u3            ;; docs-required: bill of lading + commercial invoice
  false         ;; no partial shipment
  false         ;; no transhipment
)
```

---

## Deployment

### Testnet Deployment

1. **Configure your wallet.** Add your testnet private key to the Stacks CLI keychain:

   ```bash
   stx set_network testnet
   ```

2. **Acquire testnet STX** from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

3. **Deploy the contract:**

   ```bash
   clarinet deployments apply --testnet
   ```

   Or via Stacks CLI directly:

   ```bash
   stx deploy_contract \
     meridian-trade \
     contracts/meridian-trade.clar \
     2000 \
     0 \
     <your-private-key> \
     --testnet
   ```

4. **Verify deployment** on the [Hiro Testnet Explorer](https://explorer.hiro.so/?chain=testnet) by searching for your deployer address.

### Mainnet Deployment

> Mainnet deployment requires real STX for transaction fees. Verify contract behaviour exhaustively on testnet before proceeding.

1. **Estimate deployment fee:**

   ```bash
   stx estimate_contract_deploy \
     contracts/meridian-trade.clar \
     --mainnet
   ```

2. **Deploy:**

   ```bash
   stx deploy_contract \
     meridian-trade \
     contracts/meridian-trade.clar \
     <estimated-fee> \
     0 \
     <your-private-key> \
     --mainnet
   ```

3. **Post-deployment configuration.** After deployment, the deployer address becomes `CONTRACT-OWNER`. Run the following administrative setup transactions:

   a. Set the treasury address (if different from deployer):
   ```clarity
   (contract-call? .meridian-trade set-platform-treasury 'SP_YOUR_TREASURY_ADDRESS)
   ```

   b. Register USD oracle:
   ```clarity
   (contract-call? .meridian-trade set-currency-oracle u2 'SP_ORACLE_ADDRESS u2000000)
   ```

   c. Register customs authorities:
   ```clarity
   (contract-call? .meridian-trade register-gate-authority
     'SP_AUTHORITY_ADDRESS
     "US Customs and Border Protection"
     u3)  ;; export + import customs bitmask
   ```

4. **Verify on Mainnet Explorer:**
   ```
   https://explorer.hiro.so/txid/<deployment-tx-id>
   ```

### Using Clarinet Deployments

Clarinet supports deployment plan files for repeatable deployments. Generate a deployment plan:

```bash
clarinet deployments generate --testnet
```

Edit `deployments/default.testnet-plan.yaml` as needed, then apply:

```bash
clarinet deployments apply --testnet --deployment-plan-path deployments/default.testnet-plan.yaml
```

---

## Security Considerations

- **Oracle trust** — Exchange rates are submitted by oracle principals configured by `CONTRACT-OWNER`. Use a multi-sig or time-locked oracle address in production to prevent rate manipulation between deal creation and funding.
- **Block height expiry** — Expiry and deadline parameters are set in block heights, not wall-clock time. On Stacks, blocks are produced roughly every 10 minutes but this is not guaranteed. Add appropriate buffer when setting deadlines.
- **Bitmask integrity** — `gates-required` and `docs-required` bitmasks must be constructed accurately at deal creation. Passing `u0` for either means no gates or documents are required and the deal can progress immediately after funding.
- **Arbitrator selection** — The arbitrator address is set at deal creation and cannot be changed without a bilateral amendment. Choose a trusted, independent principal. Without an arbitrator, disputes cannot be raised.
- **Partial release ordering** — There is no enforced ordering of `release-id` values. Callers are responsible for defining and honouring the intended sequence of tranche releases.
- **Re-entrancy** — The contract uses `as-contract` for all outbound STX transfers. Clarity's post-condition model and lack of dynamic dispatch prevent re-entrancy attacks by design.
- **CONTRACT-OWNER** — The deployer address holds permanent administrative rights with no time-lock or multi-sig mechanism in this contract. In production, deploy from a multi-sig wallet or a DAO-controlled address.