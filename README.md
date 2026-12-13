# Event Ticket Booking System

Full-stack Event Ticket Booking System built with a Ruby on Rails API + PostgreSQL backend (`backend/`) and a React + TypeScript + Vite + Tailwind CSS frontend (`frontend/`).

## Repository Structure

```text
event-ticket-booking/
├── backend/            # Rails 8.1 API-only application & RSpec suite
├── frontend/           # React 18 + TypeScript + Vite + Vitest application
├── prompts/            # Raw AI conversation exports
├── screenshots/        # Application UI screenshots
├── .gitignore
├── .ruby-version       # Ruby 3.3.14
└── README.md
```

For full backend endpoint contracts, PostgreSQL schema details, and Rails security documentation, see [`backend/README.md`](backend/README.md).

## Technology Stack

- **Backend:** Ruby `3.3.14`, Ruby on Rails `8.1.4.1` (API-only), PostgreSQL `16`, `bcrypt`, `jwt` (HS256), Puma
- **Frontend:** React `18.3`, TypeScript `~5.6.3`, Vite `5.4`, React Router `7` (`7.18.7`), Tailwind CSS `3.4`
- **Testing & Quality:**
  - Backend: RSpec, FactoryBot, Shoulda Matchers, RuboCop Rails Omakase, Brakeman, Bundler Audit
  - Frontend: Vitest, Testing Library (`@testing-library/react`), ESLint `9`, TypeScript (`tsc -b`)

## Prerequisites

- **Ruby:** `3.3.14` (matching root [`.ruby-version`](.ruby-version)) and Bundler
- **PostgreSQL:** `16+` running locally (with `libpq-dev` for `pg`)
- **Node.js:** `20.19+` (`v20.20.1` and `npm 10.8.2` verified locally; `react-router-dom` `7.18.7` requires `>=20.0.0`)

## Getting Started

### 1. Start the Rails API (`backend/`)

```bash
cd backend
bundle install
bin/rails db:create db:migrate
bin/rails server
```

The Rails API runs at `http://localhost:3000` (health check: `GET /api/v1/health`).

#### Promoting an Administrator User (Development)

Public registration (`POST /api/auth/register`) always assigns the `user` role, and no default admin account is seeded. Register the account first through `/register` or `POST /api/auth/register`, then promote that existing user to `admin` for managing events in `/admin/events`:

```bash
cd backend
bin/rails runner 'User.find_by!(email: "admin@example.com").admin!'
```

### 2. Start the Frontend (`frontend/`)

In a second terminal:

```bash
cd frontend
npm install
npm run dev
```

The Vite dev server runs at `http://localhost:5173` and proxies `/api/*` requests to `http://localhost:3000` by default (configurable via `VITE_DEV_PROXY_TARGET`; leave `VITE_API_BASE_URL` unset in local development since CORS is not enabled on Rails; see [`frontend/.env.example`](frontend/.env.example)).

## Core Features

- **Authentication & Authorization:** Account creation, sign-in (`POST /api/auth/login`), persistent JWT session handling with expiry checks, `401` session clearing, and protected attendee/admin routes (authoritatively enforced by Rails).
- **Upcoming Events & Search:** Browse upcoming events (`GET /api/events`) and filter by event name, venue, category, UTC date range, and INR price range (`GET /api/events/search`) with client-side range validation.
- **Regional Formatting (India):** Ticket prices and booking totals displayed in Indian Rupees (`₹`) with `BigInt`-based paise calculations for preview totals, alongside `Asia/Kolkata` (`IST`) event timestamps (`15 May 2027, 6:30 PM IST`).
- **Concurrency-Safe Booking & Cancellation:** Native `<dialog>` booking and cancellation workflows backed by PostgreSQL row locks (`SELECT ... FOR UPDATE`), snapshot pricing (`ticket_price` and `total_price`), explicit ambiguity handling on incomplete network failures, and `GET /api/bookings/me` booking history.
- **Admin Event Management (`/admin/events`):** Upcoming events management table, create and edit forms with `Intl.DateTimeFormat` (`Asia/Kolkata` ↔ UTC) conversion, seat addition (`POST /api/events/:id/add-seats`), and delete confirmation (`DELETE /api/events/:id`, preserving dependent-booking protection).
- **Accessibility:** Skip-to-main-content link, active navigation indicators (`aria-current="page"`), keyboard-dismissible native `<dialog>` modals, accessible alerts (`role="alert"`) and status regions (`role="status"`), `>= 44px` interactive controls, `prefers-reduced-motion` support, and a route fallback for unknown paths.

## Application Screenshots

### Upcoming Events & Compact Filters
![Upcoming events page](screenshots/events-page.png)

### User Registration & Validation
![Create account page](screenshots/register.png)

### Sign In
![Sign in page](screenshots/login.png)

### Booking Dialog (Dimmed Backdrop & Quantity Steppers)
![Booking dialog](screenshots/booking-dialog.png)

### My Bookings & Cancellation
![My bookings page](screenshots/my-bookings.png)

### Admin Events Dashboard
![Admin events dashboard](screenshots/admin-dashboard.jpg)

### Admin Create Event Form
![Admin create event form](screenshots/create-event.jpg)

## Running Tests & Checks

### Backend (`backend/`)

```bash
cd backend
bundle exec rspec
bundle exec rubocop
bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error
bin/bundler-audit check
```

### Frontend (`frontend/`)

```bash
cd frontend
npm test
npm run lint
npm exec tsc -- -b --noEmit
npm run build
npm audit --omit=dev
```

(`npm run build` executes `tsc -b && vite build`.)

## Test Report

Latest verified runs executed locally against the repository:

| Check | Result | Scope / Details |
|---|---|---|
| Backend RSpec (`bundle exec rspec`) | **Passed** | `145 examples, 0 failures` (4.64s) |
| RuboCop (`bundle exec rubocop`) | **Passed** | `62 files inspected, no offenses detected` |
| Brakeman (`bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error`) | **Passed** | `0` errors, `0` security warnings |
| Bundler Audit (`bin/bundler-audit check`) | **Passed** | `No vulnerabilities found` |
| Frontend Vitest (`npm test`) | **Passed** | `8` test files, `37` tests passed |
| ESLint (`npm run lint`) | **Passed** | `0` errors, `0` warnings |
| TypeScript (`npx tsc -b --noEmit`) | **Passed** | `0` errors |
| Production build (`npm run build`) | **Passed** | `54 modules transformed` |
| Production npm audit (`npm audit --omit=dev`) | **Passed** | `0` vulnerabilities in runtime dependencies (`npm audit` reports 6 dev-only advisories in `vitest`/`vite`/`esbuild`/`tinypool` resolved only by a breaking major upgrade to Vitest 4) |

## Known Limitations

- **Search Date Filters Use UTC:** Event schedules and booking timestamps are displayed and entered for admin creation/editing in `IST` (`Asia/Kolkata`), whereas `GET /api/events/search` (`From date` / `To date`) matches UTC calendar dates (`Time.zone` defaults to UTC in Rails).
- **Same-Origin Development Proxy:** CORS is not enabled on the Rails backend; local development routes browser `/api/*` requests through Vite's proxy (`VITE_DEV_PROXY_TARGET`).
- **Admin Provisioning:** Administrator accounts are promoted via Rails console/runner in development rather than through a public registration endpoint.

## My AI Usage

- **AI tools used:** Google Antigravity (powered by Gemini) for backend/frontend code generation, testing, refactoring, and documentation; ChatGPT for review feedback, UX critiques, and submission-readiness checklist audits.
- **Tasks assisted:** Initial scaffolding and incremental RSpec specs across backend phases (`BookEvent`, `CancelBooking`, concurrency specs, JWT/BCrypt guards), React SPA implementation, Vitest suites, CSS motion/backdrop refinements, and README documentation.
- **Developer responsibilities and decisions:** The developer chose the Rails 8 API + PostgreSQL + React/TypeScript/Tailwind architecture, verified API contracts, directed UI localization (INR/IST) and UX revisions, reviewed diffs, fixed Git author attribution, and verified all automated checks and live UI flows manually in the browser.
- **Where AI had to be checked or corrected:**
  - Corrected Git commit trailers after discovering `AI@users.noreply.github.com` mapped to an unrelated GitHub account (`@ai`).
  - Caught that Tailwind v3 opacity utilities (like `backdrop:bg-ink/40`) were omitted when paired with hex CSS variables, switching `<dialog>` backdrops to `backdrop:bg-black/40 backdrop:backdrop-blur-[1px]` and reverting an overly subtle border pass back to crisp dividers.
  - Upgraded `react-router-dom` from v6 to v7 (`7.18.7`) and updated Node prerequisites after inspecting lockfile `engines` (`>=20.0.0`).
  - Replaced `document.startViewTransition`-free subtle CSS animations paired with `@media (prefers-reduced-motion: reduce)` and ensured empty/filter/stepper states matched backend rules accurately.
- **What I learned about responsible AI use:** Automated tests and static tools (`RSpec`, `Vitest`, `Brakeman`, `RuboCop`, `tsc`) must verify actual outputs, CSS builds, and edge cases directly rather than trusting generated assumptions.
- **Conversation records:** The Antigravity session export (with local `/home/...` file paths redacted to `<USER_HOME>`) is stored at [`prompts/antigravity-session.jsonl`](prompts/antigravity-session.jsonl).
