# Script Rights Marketplace

A decentralized platform for trading screenplay licenses built on the Stacks blockchain. This smart contract enables writers to monetize their scripts through multiple licensing models with automated royalty distribution.

## Overview

The Script Rights Marketplace provides a complete infrastructure for screenplay creators to list their work and for buyers to acquire licenses with different usage rights. The platform handles payment distribution, license management, and provides a built-in review system.

## Features

- Multiple licensing tiers with customizable pricing
- Automated payment distribution between creators and platform
- Time-based license expiration for non-exclusive tiers
- Review and rating system for screenplays
- Creator earnings withdrawal system
- Availability toggle for screenplay listings

## Licensing Tiers

The platform supports four distinct license types:

1. **Personal License** - Individual, non-commercial use with one-year validity
2. **Commercial License** - Commercial usage rights with one-year validity
3. **Exclusive License** - Exclusive rights with no expiration
4. **Unlimited License** - Unlimited usage rights with no expiration

## Core Functions

### For Screenplay Creators

**register-screenplay**
```clarity
(register-screenplay 
    (screenplay-title (string-utf8 100))
    (synopsis (string-utf8 500))
    (category (string-utf8 50))
    (content-hash (string-ascii 64))
    (personal-tier-cost uint)
    (commercial-tier-cost uint)
    (exclusive-tier-cost uint)
    (creator-royalty-bps uint))
```
Registers a new screenplay with pricing for each license tier. The content-hash should be an IPFS content identifier (minimum 44 characters, maximum 64 characters). Royalty rates are specified in basis points with a maximum of 1000 (10%).

**withdraw-creator-earnings**
```clarity
(withdraw-creator-earnings)
```
Allows creators to withdraw their accumulated earnings from screenplay sales. Transfers the pending balance and updates withdrawal history.

**toggle-screenplay-availability**
```clarity
(toggle-screenplay-availability (screenplay-id uint) (available-for-purchase bool))
```
Enables or disables a screenplay for purchase. Only the original creator can modify availability status.

### For Buyers

**acquire-screenplay-license**
```clarity
(acquire-screenplay-license (screenplay-id uint) (tier uint))
```
Purchases a license for a screenplay. Automatically distributes payment between the creator and platform treasury. License tiers 1 and 2 expire after one year, while tiers 3 and 4 are perpetual.

**submit-screenplay-review**
```clarity
(submit-screenplay-review (screenplay-id uint) (star-rating uint) (written-feedback (string-utf8 300)))
```
Submits a review and rating (1-5 stars) for a screenplay. Only licensees can submit reviews to prevent spam.

### Read-Only Functions

**fetch-screenplay-details**
```clarity
(fetch-screenplay-details (screenplay-id uint))
```
Returns complete information about a screenplay including title, synopsis, pricing, and purchase count.

**fetch-license-details**
```clarity
(fetch-license-details (screenplay-id uint) (licensee principal) (tier uint))
```
Retrieves license information including validity status, acquisition block, expiration, and payment amount.

**fetch-creator-revenue**
```clarity
(fetch-creator-revenue (creator-address principal))
```
Returns financial summary for a creator including lifetime revenue, pending withdrawals, and cumulative withdrawals.

**confirm-license-validity**
```clarity
(confirm-license-validity (screenplay-id uint) (licensee principal) (tier uint))
```
Quick verification to check if a specific license is currently valid.

**fetch-screenplay-feedback**
```clarity
(fetch-screenplay-feedback (screenplay-id uint) (critic principal))
```
Retrieves a specific review for a screenplay.

## Platform Economics

- **Platform Fee**: 2.5% (250 basis points) of each transaction
- **Creator Share**: 97.5% of each transaction (after platform fee)
- **Maximum Royalty Rate**: 10% (1000 basis points)
- **License Duration**: 365 days for personal and commercial licenses (calculated in blocks)

## Administrative Functions

**configure-revenue-address**
```clarity
(configure-revenue-address (new-treasury-address principal))
```
Updates the platform treasury address. Restricted to contract deployer only.

## Error Codes

- ERR-UNAUTHORIZED-ACCESS (u100): Caller lacks permission for operation
- ERR-SCRIPT-NOT-FOUND (u101): Screenplay ID does not exist
- ERR-INSUFFICIENT-PAYMENT (u102): Payment amount too low
- ERR-SCRIPT-ALREADY-EXISTS (u103): Screenplay ID already registered
- ERR-INVALID-LICENSE-TYPE (u104): Unsupported license tier
- ERR-LICENSE-EXPIRED (u105): License validity period ended
- ERR-SCRIPT-NOT-ACTIVE (u106): Screenplay not available for purchase
- ERR-INVALID-PRICE (u107): Price must be greater than zero
- ERR-TRANSFER-FAILED (u108): STX transfer operation failed
- ERR-ALREADY-PURCHASED (u109): License already owned
- ERR-INVALID-ROYALTY-RATE (u110): Royalty exceeds maximum percentage
- ERR-INVALID-INPUT (u111): Input validation failed
- ERR-INVALID-RATING (u112): Rating outside 1-5 range

## Data Structures

### screenplay-registry
Stores screenplay metadata including creator, title, synopsis, category, content hash, pricing for all tiers, royalty settings, availability status, and purchase statistics.

### license-ownership-records
Tracks license purchases with acquisition block, expiration block, active status, and payment amount.

### creator-revenue-ledger
Maintains financial records for creators including lifetime revenue, pending withdrawals, and cumulative withdrawals.

### screenplay-feedback
Stores user reviews with star ratings, written feedback, and submission timestamps.

## Security Considerations

- Only screenplay creators can modify their listings
- Only licensees can submit reviews
- Duplicate license purchases are prevented
- All price inputs must be positive values
- Royalty rates are capped at 10%
- IPFS hash validation ensures proper content references
- Administrative functions restricted to contract deployer