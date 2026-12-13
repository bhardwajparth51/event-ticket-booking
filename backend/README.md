# Event Ticket Booking — Backend

Rails API-only backend for the Event Ticket Booking System, providing JWT authentication, role-based authorization, event management and search, transaction-safe ticket booking, booking history, and booking cancellation.

## Technology Stack

- **Ruby:** 3.3.14 (pinned in root `.ruby-version`)
- **Rails:** 8.1.4.1 (API-only mode)
- **Bundler:** 4.1.2
- **Database:** PostgreSQL 16 (`pg` `1.7.1`)
- **Web Server:** Puma `8.2.0`
- **Authentication & Hashing:** `jwt` `3.4.0` (HS256), `bcrypt` `3.1.22` (`has_secure_password`)
- **Testing:** `rspec-rails` `8.1.0` (`rspec-core` `3.13.7`), `factory_bot_rails` `6.5.1`, `shoulda-matchers` `8.0.1`
- **Code Quality & Security:** `rubocop-rails-omakase` `1.1.0`, `brakeman` `8.1.1`, `bundler-audit` `0.9.3`

## Prerequisites & Setup

- Ruby `3.3.14` (e.g., via `rbenv` using root `.ruby-version`)
- PostgreSQL `16+` running locally (`libpq-dev` for building `pg`)

### 1. Install dependencies

From `backend/`:

```bash
bundle install
```

### 2. Environment configuration

Local development and test use PostgreSQL peer authentication by default via `config/database.yml` (`backend_development` and `backend_test`). Optional runtime variables consumed by Rails, Puma, and JWT authentication (`RAILS_MAX_THREADS`, `PORT`, `BACKEND_DATABASE_PASSWORD`, `RAILS_LOG_LEVEL`, `JWT_SECRET`) are documented in `.env.example` and read from the shell environment (no `dotenv` gem is used). In `development` and `test`, `JWT_SECRET` falls back to `Rails.application.secret_key_base` when unset; in `production`, `JWT_SECRET` must be exported and at least `32` bytes long.

### 3. Database creation and migration

```bash
bin/rails db:create
bin/rails db:migrate
```

### 4. Start the Rails server

```bash
bin/rails server
```

The API listens on `http://localhost:3000`.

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

## Authentication API

### Register a user

```http
POST /api/auth/register
Content-Type: application/json
```

Request body (flat JSON only):

```json
{
  "email": "user@example.com",
  "password": "password123",
  "password_confirmation": "password123"
}
```

- **Email handling:** Stripped and downcased before validation and persistence; uniqueness is enforced case-insensitively in both Active Record and PostgreSQL (`index_users_on_lower_email`).
- **Password requirements:** Minimum `8` characters, maximum `72` bytes (BCrypt ceiling enforced by `has_secure_password`), hashed with BCrypt (`password_digest`). `password_confirmation` is required whenever a password is supplied.
- **Role assignment:** Newly registered users always receive the `user` role. Public registration permits only `email`, `password`, and `password_confirmation`; submitting `role` is ignored.
- **Response serialization:** Controllers must serialize explicit public user fields (`id`, `email`, `role`) rather than rendering ActiveRecord `User` records directly, and `User` excludes `password_digest` from `attribute_names_for_serialization` as defense-in-depth.

Success response (`201 Created`):

```json
{
  "user": {
    "id": 1,
    "email": "user@example.com",
    "role": "user"
  }
}
```

Validation failure (`422 Unprocessable Content`):

```json
{
  "errors": [
    "Email has already been taken"
  ]
}
```

### Log in

```http
POST /api/auth/login
Content-Type: application/json
```

Request body:

```json
{
  "email": "user@example.com",
  "password": "password123"
}
```

Success response (`200 OK`):

```json
{
  "token": "<jwt>",
  "user": {
    "id": 1,
    "email": "user@example.com",
    "role": "user"
  }
}
```

Invalid credentials (`401 Unauthorized` — identical response for unknown email, wrong password, or missing credentials):

```json
{
  "error": "Invalid email or password"
}
```

## JWT Authentication & Authorization

- **Signing & claims:** `JsonWebToken` signs tokens with `HS256` using `JWT_SECRET` (minimum `32` bytes; required in non-local environments, falling back to `Rails.application.secret_key_base` in `development`/`test` when unset). Tokens require a persisted valid `User` and enforce positive integer `sub`, `iat`, and `exp` (`24` hours from issuance, with `exp > iat`).
- **Bearer header:** Protected endpoints read `Authorization: Bearer <token>` (case-insensitive `Bearer` scheme) and reject missing, malformed, expired, wrong-signature, wrong-algorithm, or deleted-user tokens.
- **Controller opt-in:** `ApplicationController` includes the `Authentication` concern without applying global callbacks. Protected controllers opt in explicitly via `before_action :authenticate_user!` and `before_action :require_admin!`, and read `current_user` (memoized per request).
- **`401` vs `403`:** `401 Unauthorized` (`{ "error": "Unauthorized" }`) is returned when authentication fails or is missing (including when `require_admin!` is called unauthenticated). `403 Forbidden` (`{ "error": "Forbidden" }`) is returned when an authenticated user lacks the `admin` role.
- **Provisioning admin users:** There is no public admin registration endpoint or seeded default admin password. In development, promote or create an admin through a controlled Rails console session:

```bash
bin/rails runner 'User.find_by!(email: "admin@example.com").admin!'
```

## Event Management API

- **Event fields:** `id`, `event_code` (normalized uppercase, case-insensitively unique in PostgreSQL), `name`, `venue`, `category`, `date_time` (ISO 8601 UTC), `ticket_price` (`numeric(10,2)`, serialized as a 2-decimal string), and `seats_available` (non-negative integer).

### List Upcoming Events (Public)

```http
GET /api/events
```

Returns `200 OK` with upcoming events (`date_time > Time.current`) ordered ascending by `date_time`:

```json
{
  "events": [
    {
      "id": 1,
      "event_code": "TECHCONF2027",
      "name": "Technology Conference",
      "venue": "Delhi Convention Centre",
      "category": "Technology",
      "date_time": "2027-05-15T04:30:00Z",
      "ticket_price": "1500.00",
      "seats_available": 200
    }
  ]
}
```

### Search Upcoming Events (Public)

```http
GET /api/events/search?name=music&venue=gurugram&category=concert&start_date=2027-01-01&end_date=2027-06-30&min_price=100&max_price=1500
```

Publicly accessible (no JWT required). Uses `Event.upcoming` (`date_time > Time.current`, ordered ascending by `date_time` then `id`) and combines all supplied query parameters with logical `AND` (blank/whitespace values are ignored):

- `name` (`string`, max `255` chars): trimmed, case-insensitive literal substring match (`ILIKE` with escaped `%`/`_`).
- `venue` (`string`, max `255` chars): trimmed, case-insensitive literal substring match (`ILIKE` with escaped `%`/`_`).
- `category` (`string`, max `255` chars): trimmed, case-insensitive exact match.
- `start_date` / `end_date` (`YYYY-MM-DD` string): inclusive calendar-day bounds in `Time.zone` (`date_time >= start_date.beginning_of_day` and `date_time < (end_date + 1.day).beginning_of_day`).
- `min_price` / `max_price` (decimal up to `2` decimal places, `0.00`..`99999999.99`): inclusive `ticket_price` bounds.

Success response (`200 OK`, or `{ "events": [] }` when no upcoming events match):

```json
{
  "events": [
    {
      "id": 1,
      "event_code": "MUSIC2027",
      "name": "Summer Music Festival",
      "venue": "Gurugram",
      "category": "Concert",
      "date_time": "2027-05-15T18:00:00Z",
      "ticket_price": "1200.00",
      "seats_available": 200
    }
  ]
}
```

Invalid parameter types, malformed dates/prices, negative prices, values exceeding `99999999.99`, or reversed ranges return `422 Unprocessable Content`:

```json
{
  "errors": [
    "Start date must be on or before end date"
  ]
}
```

### Create Event (Admin Only)

```http
POST /api/events
Authorization: Bearer <admin-jwt>
Content-Type: application/json
```

Returns `201 Created` with `{ "event": { ... } }`, or `422 Unprocessable Content` with `{ "errors": [ "..." ] }` on invalid types, missing fields, duplicate `event_code`, negative values, or invalid ISO 8601 `date_time`.

### Update Event (Admin Only)

```http
PUT /api/events/:id
Authorization: Bearer <admin-jwt>
Content-Type: application/json
```

Partially updates permitted event attributes (`event_code`, `name`, `venue`, `category`, `date_time`, `ticket_price`, `seats_available`) and returns `200 OK` with `{ "event": { ... } }`, `404 Not Found` with `{ "error": "Event not found" }`, or `422 Unprocessable Content` with `{ "errors": [ "..." ] }`.

### Add Seats (Admin Only)

```http
POST /api/events/:id/add-seats
Authorization: Bearer <admin-jwt>
Content-Type: application/json
```

Accepts `{ "seats": 50 }` (integer `> 0`), increments `seats_available` under a PostgreSQL row lock (`with_lock`) with overflow protection, and returns `200 OK` with `{ "event": { ... } }`, `404 Not Found`, or `422 Unprocessable Content`.

### Delete Event (Admin Only)

```http
DELETE /api/events/:id
Authorization: Bearer <admin-jwt>
```

Deletes the event and returns `204 No Content`, `404 Not Found` when missing, or `422 Unprocessable Content` when dependent bookings exist.

## Ticket Booking API

### Book Tickets (Authenticated User)

```http
POST /api/events/:id/book
Authorization: Bearer <user-jwt>
Content-Type: application/json
```

Request body:

```json
{
  "tickets": 2
}
```

Locks the event row (`SELECT ... FOR UPDATE`) inside a PostgreSQL transaction, verifies the event is upcoming (`date_time > Time.current`) and has sufficient `seats_available`, captures `event.ticket_price` and `ticket_price * tickets` (`decimal(15, 2)`), creates a `confirmed` booking, and deducts seats atomically.

Success response (`201 Created`):

```json
{
  "booking": {
    "id": 1,
    "event_id": 1,
    "event_name": "Technology Conference",
    "tickets": 2,
    "ticket_price": "1500.50",
    "total_price": "3001.00",
    "booked_at": "2027-05-01T10:00:00Z",
    "status": "confirmed"
  }
}
```

Returns `401 Unauthorized` when unauthenticated, `404 Not Found` when the event does not exist, and `422 Unprocessable Content` (`{ "errors": [ "..." ] }`) on invalid `tickets` types/counts, insufficient seats, sold-out events, or past/started events.

### My Bookings (Authenticated User)

```http
GET /api/bookings/me
Authorization: Bearer <user-jwt>
```

Returns `200 OK` with the authenticated user's bookings (both `confirmed` and `cancelled`) ordered newest first (`booked_at DESC, id DESC`), preserving booking-time `ticket_price` and `total_price` snapshots:

```json
{
  "bookings": [
    {
      "id": 12,
      "event_id": 4,
      "event_name": "Technology Conference",
      "event_venue": "New Delhi",
      "event_category": "Technology",
      "event_date_time": "2027-05-01T10:00:00Z",
      "tickets": 2,
      "ticket_price": "1500.50",
      "total_price": "3001.00",
      "booked_at": "2026-12-13T12:00:00Z",
      "status": "confirmed"
    }
  ]
}
```

Returns `{ "bookings": [] }` when the user has no bookings, or `401 Unauthorized` when unauthenticated.

### Cancel Booking (Authenticated Owner)

```http
POST /api/bookings/:id/cancel
Authorization: Bearer <user-jwt>
```

Locks the owner's `Booking` row and associated `Event` row inside a PostgreSQL transaction, verifies the booking is `confirmed` and the event has not started (`date_time > Time.current`), marks the booking `cancelled` (preserving history), and restores `booking.tickets` to `event.seats_available` atomically.

Success response (`200 OK`):

```json
{
  "booking": {
    "id": 12,
    "event_id": 4,
    "event_name": "Technology Conference",
    "tickets": 2,
    "ticket_price": "1500.50",
    "total_price": "3001.00",
    "booked_at": "2026-12-13T12:00:00Z",
    "status": "cancelled"
  }
}
```

Returns `401 Unauthorized` when unauthenticated, `404 Not Found` when nonexistent or owned by another user, and `422 Unprocessable Content` (`{ "errors": [ "..." ] }`) if already cancelled or the event has already started.

## Testing, Linting & Security Checks

- **Full RSpec suite** (model, request, and concern specs):
  ```bash
  bundle exec rspec
  ```
- **Focused spec file** (example):
  ```bash
  bundle exec rspec spec/requests/api/auth_login_spec.rb
  ```
- **RuboCop** (Rails Omakase style and conventions check):
  ```bash
  bundle exec rubocop
  ```
- **Brakeman** (static security analysis for Rails vulnerabilities, failing on warnings):
  ```bash
  bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error
  ```
- **Bundler Audit** (checks `Gemfile.lock` against known gem CVEs):
  ```bash
  bin/bundler-audit check
  ```

## My AI Usage

- **AI tools used:** Antigravity (powered by Gemini).
- **Tasks assisted:** Phases 1–4B step-by-step TDD scaffolding, RSpec model/request/concern/concurrency specs, migrations, PostgreSQL row-locking workflows (`BookEvent`, `CancelBooking`), dependency/security audits, and backend documentation.
- **Review and testing process:** Every generated file, migration, security constraint (case-insensitive email uniqueness, BCrypt 72-byte limit, HS256 enforcement, `401`/`403`/`404` boundaries, parameter allowlisting, PostgreSQL row locks, check constraints, and restrict foreign keys), and test was inspected, run through genuine RED → GREEN verification with `bundle exec rspec`, and checked with `bundle exec rubocop`, `bin/brakeman`, and `bin/bundler-audit`.
- **Developer decisions and ownership:** Repository architecture, Ruby `3.3.14` security upgrade, dependency pruning (`image_processing` removal), API endpoint contracts, Git commit attribution cleanup, and step-by-step phase approvals were directed and verified by the developer. Raw unedited AI conversation exports must be saved in the root `prompts/` directory prior to final assessment submission.
