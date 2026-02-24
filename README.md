# PackTrace

PackTrace is a Stacks smart contract that tracks sustainable packaging on-chain. It tokenizes recycling throughput and compliance metrics across circular material flows, rewarding verified recycling activity with PRT (PackTrace Recycling Token) and enabling transparent producer compliance reporting.

---

## Features

- Register producers and certified recyclers on-chain
- Track individual packaging units through their full lifecycle (created, in-use, collected, recycled, composted, or landfilled)
- Submit and verify recycling batches by material type and weight
- Issue PRT token rewards to recyclers based on material type and verified weight
- Record producer compliance snapshots with recycling rate calculations (basis points)
- Delegated token transfers via allowance model
- Protocol-wide pause mechanism for emergency governance
- Authorized verifier roles for decentralized oversight

---

## Token: PRT (PackTrace Recycling Token)

| Property | Value |
|---|---|
| Name | PackTrace Recycling Token |
| Symbol | PRT |
| Decimals | 6 |
| Supply | Dynamic (minted on verified recycling) |

### Reward Rates (micro-tokens per gram recycled)

| Material | Rate |
|---|---|
| Plastic | 10 |
| Paper | 8 |
| Glass | 6 |
| Metal | 12 |
| Composite | 5 |
| Bio-based | 15 |

---

## Contract Functions

### Admin

#### `set-verifier`
```
(set-verifier (verifier principal) (authorized bool))
```
Grants or revokes verifier authorization for a principal. Only callable by the contract owner.

#### `set-paused`
```
(set-paused (paused bool))
```
Pauses or unpauses the contract. Pausing blocks package registration, batch submission, and new registrations. Only callable by the contract owner.

#### `start-compliance-period`
```
(start-compliance-period)
```
Sets the compliance period start to the current block height. Only callable by the contract owner. Must be called before compliance records can be written.

---

### Producer Registration

#### `register-producer`
```
(register-producer (name (string-ascii 64)))
```
Registers the caller as a producer. Each principal can register once. Requires a non-empty name.

#### `update-producer-name`
```
(update-producer-name (name (string-ascii 64)))
```
Updates the display name of the calling producer. Producer must be active.

#### `deactivate-producer`
```
(deactivate-producer)
```
Marks the calling producer as inactive. Deactivated producers cannot register new packages.

---

### Recycler Registration

#### `register-recycler`
```
(register-recycler (name (string-ascii 64)))
```
Registers the caller as a recycler. Newly registered recyclers start uncertified and cannot submit batches until certified.

#### `certify-recycler`
```
(certify-recycler (recycler principal) (certified bool))
```
Certifies or decertifies a registered recycler. Only callable by the contract owner or an authorized verifier.

#### `deactivate-recycler`
```
(deactivate-recycler)
```
Marks the calling recycler as inactive.

---

### Package Management

#### `register-package`
```
(register-package (material-type uint) (weight-grams uint) (description (string-ascii 128)))
```
Registers a new packaging unit on-chain. Returns the assigned package ID. The calling principal must be an active registered producer.

Valid material type codes:
- `u1` — Plastic
- `u2` — Paper
- `u3` — Glass
- `u4` — Metal
- `u5` — Composite
- `u6` — Bio-based

Weight must be between 1 and 1,000,000 grams (1 metric ton).

#### `mark-package-in-use`
```
(mark-package-in-use (package-id uint))
```
Transitions a package from `CREATED` to `IN-USE`. Only callable by the producer who registered the package.

#### `mark-package-collected`
```
(mark-package-collected (package-id uint))
```
Transitions a package from `IN-USE` to `COLLECTED`. Only callable by a certified active recycler.

#### `assign-package-to-batch`
```
(assign-package-to-batch (package-id uint) (batch-id uint))
```
Associates a collected package with a recycling batch. The caller must be the recycler who owns the batch. A package can only be assigned to one batch.

---

### Recycling Batch Submission

#### `submit-recycling-batch`
```
(submit-recycling-batch (material-type uint) (total-weight-grams uint) (package-count uint) (outcome uint))
```
Submits a new recycling batch. Returns the assigned batch ID. The caller must be a certified active recycler.

Valid outcome codes:
- `u4` — Recycled
- `u5` — Composted
- `u6` — Landfilled

Only `RECYCLED` and `COMPOSTED` outcomes qualify for PRT rewards.

---

### Batch Verification and Reward Issuance

#### `verify-batch`
```
(verify-batch (batch-id uint))
```
Marks a submitted batch as verified. Only callable by the contract owner or an authorized verifier. A batch can only be verified once.

#### `issue-batch-reward`
```
(issue-batch-reward (batch-id uint))
```
Mints PRT tokens to the recycler for a verified batch. Only applicable to `RECYCLED` or `COMPOSTED` outcomes. Can only be called once per batch. Only callable by the contract owner or an authorized verifier.

Reward formula: `total-weight-grams * reward-rate-for-material`

---

### Compliance Reporting

#### `record-compliance`
```
(record-compliance (producer principal) (weight-recycled-grams uint))
```
Records a compliance snapshot for a producer in the current compliance period. Calculates recycling rate in basis points against the producer's total weight produced. A producer is considered compliant if their recycling rate is at or above 70% (7000 bps). Updates the producer's on-chain compliance score (0–100). Only callable by the contract owner or an authorized verifier.

---

### Token Functions

#### `transfer-tokens`
```
(transfer-tokens (amount uint) (recipient principal))
```
Transfers PRT tokens from the caller to a recipient. Sender and recipient must differ.

#### `approve-tokens`
```
(approve-tokens (spender principal) (amount uint))
```
Approves a spender to transfer up to `amount` tokens on the caller's behalf.

#### `transfer-from-tokens`
```
(transfer-from-tokens (amount uint) (owner principal) (recipient principal))
```
Transfers tokens on behalf of `owner` using an approved allowance. The caller must have sufficient allowance.

---

### Read-Only Functions

| Function | Description |
|---|---|
| `get-token-name` | Returns the token name |
| `get-token-symbol` | Returns the token symbol |
| `get-token-decimals` | Returns the token decimal places |
| `get-total-supply` | Returns the total minted PRT supply |
| `get-balance (owner)` | Returns the PRT balance of a principal |
| `get-allowance (owner spender)` | Returns the approved allowance for a spender |
| `get-producer (producer)` | Returns producer registration data |
| `get-producer-package-count (producer)` | Returns the number of packages registered by a producer |
| `get-recycler (recycler)` | Returns recycler registration data |
| `get-package (package-id)` | Returns full package record |
| `get-package-status (package-id)` | Returns the current lifecycle status of a package |
| `get-batch (batch-id)` | Returns full recycling batch record |
| `get-batch-reward-estimate (batch-id)` | Returns the computed PRT reward for a batch |
| `get-compliance-record (producer period-start)` | Returns the compliance snapshot for a producer and period |
| `get-current-compliance-period` | Returns the block height of the active compliance period start |
| `is-producer-compliant (producer)` | Returns whether a producer is compliant in the current period |
| `get-protocol-stats` | Returns aggregate protocol metrics |
| `get-reward-rate (material-type)` | Returns the reward rate for a given material type |
| `estimate-reward (weight-grams material-type)` | Returns an estimated PRT reward for a weight and material |
| `is-contract-paused` | Returns whether the contract is currently paused |
| `is-authorized-verifier (addr)` | Returns whether a principal is an authorized verifier |

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| u100 | ERR-NOT-AUTHORIZED | Caller lacks permission for this action |
| u101 | ERR-ALREADY-REGISTERED | Principal is already registered |
| u102 | ERR-NOT-REGISTERED | Principal is not registered |
| u103 | ERR-INVALID-AMOUNT | Amount is zero or otherwise invalid |
| u104 | ERR-PACKAGE-NOT-FOUND | No package exists with the given ID |
| u105 | ERR-INVALID-STATUS | Package or batch is in the wrong lifecycle state |
| u106 | ERR-ALREADY-PROCESSED | Record has already been verified or rewarded |
| u107 | ERR-INSUFFICIENT-BALANCE | Insufficient token balance or allowance |
| u108 | ERR-INVALID-MATERIAL | Material type code is not recognized |
| u109 | ERR-COMPLIANCE-PERIOD | No compliance period has been started |
| u110 | ERR-BATCH-NOT-FOUND | No batch exists with the given ID |
| u111 | ERR-INVALID-WEIGHT | Weight is zero or exceeds the maximum batch weight |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- Node.js 18+ (optional, for frontend or test scripts)

### Setup

1. Clone the repository:

```bash
git clone https://github.com/your-org/packtrace.git
cd packtrace
```

2. Install Clarinet if not already installed:

```bash
brew install clarinet
```

Or via the installer on Linux/Windows: https://github.com/hirosystems/clarinet/releases

3. Verify the project structure:

```bash
clarinet check
```

This validates the Clarity contract syntax and project configuration.

4. Run the test suite:

```bash
clarinet test
```

---

## Deployment

### Local Devnet

Start a local Stacks devnet with Clarinet:

```bash
clarinet devnet start
```

Contracts are automatically deployed to the devnet as configured in `Clarinet.toml`.

### Testnet

1. Configure your deployer account in `settings/Testnet.toml` with a funded Stacks testnet address.

2. Deploy using the Clarinet console or the Stacks CLI:

```bash
clarinet deployments apply --testnet
```

Or with the Stacks CLI:

```bash
stx deploy_contract packtrace.clar packtrace 2000 0 --testnet
```

### Mainnet

1. Ensure your deployer wallet is funded with STX for transaction fees.

2. Review and finalize `settings/Mainnet.toml`.

3. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

---

## Workflow Overview

1. **Contract owner** calls `start-compliance-period` to begin a tracking period.
2. **Contract owner** calls `set-verifier` to authorize one or more verifiers.
3. **Producers** call `register-producer` and then `register-package` for each packaging unit.
4. **Recyclers** call `register-recycler`. An owner or verifier calls `certify-recycler` to enable batch submission.
5. **Certified recyclers** call `mark-package-collected` on packages they collect, then `submit-recycling-batch` with aggregate weight and outcome.
6. **Verifiers** call `verify-batch` to approve a submitted batch, then `issue-batch-reward` to mint PRT to the recycler.
7. **Verifiers** call `record-compliance` at the end of a period to snapshot each producer's recycling rate and update their compliance score.

---

## License

MIT