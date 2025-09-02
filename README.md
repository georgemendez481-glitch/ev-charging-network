# EV Charging Network

A comprehensive electric vehicle charging station management platform built on the Stacks blockchain, featuring availability tracking, payment processing, and grid load balancing.

## Key Features

• **Station Management**: Register and manage charging stations with location tracking and power ratings
• **Real-time Availability**: Track station status and current usage in real-time
• **Payment Processing**: Integrated STX-based payment system with user balance management
• **Grid Load Balancing**: Monitor and manage total grid capacity to prevent overloads

## Smart Contract Functions

### Public Functions
- `register-station`: Register a new charging station with location and pricing
- `start-charging`: Begin a charging session at an available station
- `end-charging`: Complete a session and process payment
- `add-funds`: Add STX to user balance for charging payments
- `update-station-status`: Update station availability (owner/admin only)

### Read-Only Functions
- `get-station`: Retrieve station information and status
- `get-session`: Get charging session details
- `get-user-balance`: Check user's available balance
- `get-grid-load`: Monitor current grid capacity usage
- `is-station-available`: Quick availability check for stations
