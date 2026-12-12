# Event Ticket Booking — Backend

Rails API-only backend for the Event Ticket Booking System.

## Stack & Requirements

- **Ruby:** 3.3.10 (see `.ruby-version`)
- **Rails:** 8.1.4.1 (API-only mode)
- **Bundler:** 4.1.2
- **Database:** PostgreSQL 16+ (`backend_development` and `backend_test`)

## Setup

From `backend/`:

```bash
bundle install
```

### Environment Configuration

Local development uses PostgreSQL peer authentication by default. If your PostgreSQL setup requires explicit connection settings or credentials, copy `.env.example` to `.env` and fill in the needed values:

```bash
cp .env.example .env
```

### Database Setup

Create the development and test databases:

```bash
bin/rails db:create
```

## Running the Server

```bash
bin/rails server
```

The API listens on `http://localhost:3000`.

## Running Tests & Linter

Run the RSpec test suite:

```bash
bundle exec rspec
```

Run RuboCop:

```bash
bundle exec rubocop
```

## Health Check Endpoint

```http
GET /api/v1/health
```

Returns `200 OK`:

```json
{
  "status": "ok"
}
```
