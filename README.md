
A simple on-chain fund that channels STX donations to registered cultural heritage projects, issues non-transferable "Impact Tokens" to donors as proof of support, and records transparent impact milestones and disbursements. No cross-contract calls or traits are used.

## Goals
- Accept STX donations into the contract for specific projects
- Issue impact tokens at a fixed rate per micro-STX donated
- Track per-project totals, donor totals, milestones, and disbursements
- Allow the contract owner to register projects and authorize project curators
- Allow authorized parties to disburse funds to work recipients with audit trails
- Keep the design minimal, auditable, and predictable

## Design Overview
- Single Clarity contract: `heritage-fund.clar`
- No external calls or traits; all logic is local
- Tokens are simple internal balances (not SIP-010), non-transferable by users, minted on donation, and burnable by owner only (e.g., for revocation or migration)
- Projects have metadata, status, goal, and cumulative accounting
- Milestones and disbursements are append-only log maps

## Roles
- Contract owner: the deployer, can register projects, set curators, update configuration, pause/unpause, and withdraw or disburse funds when appropriate
- Curator (per project): can post milestones and request or execute disbursements for that project (based on simple checks)
- Donor: any caller who sends STX to donate to a specific project

## Token Model (Impact Tokens)
- Symbol: `IMPACT`
- Decimals: 6 (mirrors micro-STX scale)
- Non-transferable by users; only the contract can transfer for administrative operations (transfer is restricted)
- Mint rate: configurable (default 1 IMPACT per 1_000_000 micro-STX = 1 STX), defined in contract constant

## Data Model
- Projects: map `projects` by `uint` id with fields: `name`, `location`, `meta-hash`, `goal`, `active`, `total-donated`, `total-disbursed`
- Curators: map `project-curators` project-id -> principal bool
- Donor totals: map `donor-totals` (project-id, principal) -> uint donated
- Milestones: map `milestones` (project-id, index) -> struct { timestamp, title-hash, note-hash, amount-spent }
- Disbursements: map `disbursements` (project-id, index) -> struct { timestamp, recipient, amount, note-hash }
- Impact token balances: map `balances` principal -> uint
- Config: pause flag, mint rate, next project id, and per-project milestone/disbursement counters

## Key Functions
- Public
  - `donate` (payable): donate to a project, mints impact tokens to donor
  - `register-project`: owner-only, create a new project id
  - `set-project-active`: owner-only, toggle project active status
  - `set-curator`: owner-only, grant/revoke curator for a project
  - `log-milestone`: curator/owner, record milestone
  - `disburse`: owner/curator, send STX to recipient and record disbursement
  - `pause` / `unpause`: owner-only
- Read-only
  - `get-project`, `get-milestone-count`, `get-disbursement-count`
  - `get-donor-total`, `get-impact-balance`, `get-config`

## Invariants and Checks
- Donations only accepted to active projects and when not paused
- Disbursements cannot exceed total donated minus already disbursed
- Non-transferable impact tokens for end-users (no public transfer)
- Owner can burn tokens from any principal (administrative)

## Quickstart

Prerequisites: Clarinet installed.

- Create the project (already done below by automation):
  ```bash
  echo "y" | clarinet new cultural-heritage-fund
  ```

- Create the contract scaffold:
  ```bash
  clarinet contract new heritage-fund
  ```

- Check contracts:
  ```bash
  clarinet check
  ```

## Testing Locally
- Use `clarinet console` to simulate calls and donations
- Verify donation minting, milestone logging, and disbursements

## Security Notes
- Single-owner administration
- No external dependencies
- All state transitions validated by guard checks

## License
MIT
