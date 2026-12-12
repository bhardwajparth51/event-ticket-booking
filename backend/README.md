# Event Ticket Booking — Backend

Rails API-only backend foundation for the Event Ticket Booking System.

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

Local development and test use PostgreSQL peer authentication by default via `config/database.yml`. Optional runtime variables consumed by Rails and Puma (`RAILS_MAX_THREADS`, `PORT`, `BACKEND_DATABASE_PASSWORD`, `RAILS_LOG_LEVEL`) are documented in `.env.example` and read directly from the shell environment.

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

## Running Tests, Linter & Security Checks

Run the RSpec test suite:

```bash
bundle exec rspec
```

Run RuboCop:

```bash
bundle exec rubocop
```

Run security checks:

```bash
bin/bundler-audit
bin/brakeman --quiet --no-pager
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
