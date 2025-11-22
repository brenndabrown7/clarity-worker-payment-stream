# Clarity Worker Payment Stream

A decentralized real-time payroll streaming system for contractors and remote teams, enabling continuous micro-payments tied to active work sessions.

## Overview

This smart contract system allows employers to stream payments to workers in real-time rather than traditional batch payments. Workers receive compensation continuously as they work, with payments automatically calculated based on elapsed time and agreed hourly rates.

## Features

- **Stream Creation**: Employers can create payment streams for workers with defined hourly rates
- **Real-time Tracking**: Tracks elapsed work time and calculates payments automatically
- **Micro-payments**: Releases payments in small increments tied to work sessions
- **Pause/Resume**: Ability to pause and resume payment streams
- **Termination**: Either party can terminate streams with proper settlement
- **Balance Management**: Employers deposit funds that are streamed over time
- **Withdrawal**: Workers can withdraw accumulated earnings at any time

## Contracts

### stream-core.clar

The core contract managing all payment stream functionality including:
- Stream initialization and configuration
- Time tracking and payment calculation
- Fund deposit and withdrawal
- Stream state management (active, paused, terminated)
- Balance tracking for both employers and workers

## Use Cases

- Remote team payroll management
- Freelance contractor payments
- Gig economy worker compensation
- Task-based payment distribution
- Hourly work compensation

## Getting Started

### Prerequisites

- Clarinet CLI installed
- Node.js and npm (for testing)

### Installation

```bash
npm install
```

### Testing

```bash
clarinet check
npm test
```

## Contract Architecture

The system uses a single contract architecture for simplicity:
- No cross-contract calls
- No trait usage
- Direct state management
- Simple function interfaces

## Security Considerations

- Only authorized parties can modify streams
- Funds are locked in contract until properly released
- Time-based calculations prevent overpayment
- State transitions are carefully controlled

## License

MIT
