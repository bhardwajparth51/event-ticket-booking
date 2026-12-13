import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import { ApiError } from "../api/client";
import { useAuth } from "../auth/session";
import { BookingDialog } from "../components/BookingDialog";
import type { Event, EventSearchFilters } from "../types/api";
import {
  formatIndianInteger,
  formatInr,
  formatIstDateBlock,
  formatIstDateTime,
  parseDecimalToPaise
} from "../utils/format";

interface FilterFormValues {
  name: string;
  venue: string;
  category: string;
  start_date: string;
  end_date: string;
  min_price: string;
  max_price: string;
}

const EMPTY_FILTERS: FilterFormValues = {
  name: "",
  venue: "",
  category: "",
  start_date: "",
  end_date: "",
  min_price: "",
  max_price: ""
};

function normalizeFilters(values: FilterFormValues): EventSearchFilters {
  const normalized: EventSearchFilters = {};
  const entries = Object.entries(values) as Array<[keyof FilterFormValues, string]>;

  for (const [key, value] of entries) {
    const trimmed = value.trim();
    if (trimmed !== "") {
      normalized[key] = trimmed;
    }
  }

  return normalized;
}

function areFiltersEqual(a: EventSearchFilters, b: EventSearchFilters): boolean {
  const keysA = Object.keys(a) as Array<keyof EventSearchFilters>;
  const keysB = Object.keys(b) as Array<keyof EventSearchFilters>;
  if (keysA.length !== keysB.length) return false;

  return keysA.every((key) => a[key] === b[key]);
}

function deriveCategories(eventList: Event[]): string[] {
  return Array.from(new Set(eventList.map((event) => event.category))).sort((a, b) =>
    a.localeCompare(b)
  );
}

export function EventsPage() {
  const { api, user } = useAuth();
  const navigate = useNavigate();
  const [searchParams, setSearchParams] = useSearchParams();

  const [events, setEvents] = useState<Event[]>([]);
  const [categories, setCategories] = useState<string[]>([]);
  const [initialLoading, setInitialLoading] = useState(true);
  const [searching, setSearching] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [searchError, setSearchError] = useState<string | null>(null);
  const [selectedEvent, setSelectedEvent] = useState<Event | null>(null);

  const [formValues, setFormValues] = useState<FilterFormValues>(EMPTY_FILTERS);
  const [validationError, setValidationError] = useState<string | null>(null);
  const [dateRangeInvalid, setDateRangeInvalid] = useState(false);
  const [priceRangeInvalid, setPriceRangeInvalid] = useState(false);

  const activeFiltersRef = useRef<EventSearchFilters>({});
  const [hasActiveSearch, setHasActiveSearch] = useState(false);
  const [moreFiltersOpen, setMoreFiltersOpen] = useState(false);

  const loadUpcomingEvents = useCallback(async () => {
    setInitialLoading(true);
    setLoadError(null);
    setSearchError(null);

    try {
      const data = await api.fetchEvents();
      setEvents(data);
      setCategories(deriveCategories(data));
      activeFiltersRef.current = {};
      setHasActiveSearch(false);
    } catch (err: unknown) {
      setLoadError(err instanceof ApiError ? err.message : "Failed to load upcoming events.");
    } finally {
      setInitialLoading(false);
    }
  }, [api]);

  useEffect(() => {
    void loadUpcomingEvents();
  }, [loadUpcomingEvents]);

  useEffect(() => {
    const bookId = searchParams.get("book");
    if (!bookId || !user || initialLoading) return;

    const targetId = Number(bookId);
    const matching = events.find(
      (item) =>
        item.id === targetId &&
        item.seats_available > 0 &&
        new Date(item.date_time).getTime() > Date.now()
    );

    if (matching) {
      setSelectedEvent(matching);
    }
    setSearchParams({}, { replace: true });
  }, [events, initialLoading, searchParams, setSearchParams, user]);

  async function refreshDisplayedEvents() {
    const activeFilters = activeFiltersRef.current;
    const hasAnyFilter = Object.keys(activeFilters).length > 0;
    const data = hasAnyFilter ? await api.searchEvents(activeFilters) : await api.fetchEvents();
    setEvents(data);
    if (!hasAnyFilter) {
      setCategories(deriveCategories(data));
    }
  }

  function handleBookClick(event: Event) {
    if (!user) {
      navigate("/login", { state: { from: `/?book=${event.id}` } });
      return;
    }
    setSelectedEvent(event);
  }

  async function handleSearchSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setValidationError(null);
    setDateRangeInvalid(false);
    setPriceRangeInvalid(false);
    setSearchError(null);

    const nextFilters = normalizeFilters(formValues);

    if (nextFilters.start_date && nextFilters.end_date && nextFilters.start_date > nextFilters.end_date) {
      setDateRangeInvalid(true);
      setValidationError("Start date cannot be after end date.");
      return;
    }

    const minPaise = nextFilters.min_price ? parseDecimalToPaise(nextFilters.min_price) : null;
    if (nextFilters.min_price && minPaise === null) {
      setPriceRangeInvalid(true);
      setValidationError("Minimum price must be a non-negative amount with up to 2 decimal places.");
      return;
    }

    const maxPaise = nextFilters.max_price ? parseDecimalToPaise(nextFilters.max_price) : null;
    if (nextFilters.max_price && maxPaise === null) {
      setPriceRangeInvalid(true);
      setValidationError("Maximum price must be a non-negative amount with up to 2 decimal places.");
      return;
    }

    if (minPaise !== null && maxPaise !== null && minPaise > maxPaise) {
      setPriceRangeInvalid(true);
      setValidationError("Minimum price cannot exceed maximum price.");
      return;
    }

    if (areFiltersEqual(nextFilters, activeFiltersRef.current)) {
      return;
    }

    setSearching(true);
    try {
      const hasAnyFilter = Object.keys(nextFilters).length > 0;
      const results = hasAnyFilter ? await api.searchEvents(nextFilters) : await api.fetchEvents();
      setEvents(results);
      if (!hasAnyFilter) {
        setCategories(deriveCategories(results));
      }
      activeFiltersRef.current = nextFilters;
      setHasActiveSearch(hasAnyFilter);
    } catch (err: unknown) {
      setSearchError(err instanceof ApiError ? err.message : "Unable to search events right now.");
    } finally {
      setSearching(false);
    }
  }

  async function handleClearFilters() {
    setFormValues(EMPTY_FILTERS);
    setValidationError(null);
    setDateRangeInvalid(false);
    setPriceRangeInvalid(false);
    setSearchError(null);
    setMoreFiltersOpen(false);

    if (!hasActiveSearch && Object.keys(activeFiltersRef.current).length === 0) {
      return;
    }

    setSearching(true);
    try {
      const data = await api.fetchEvents();
      setEvents(data);
      setCategories(deriveCategories(data));
      activeFiltersRef.current = {};
      setHasActiveSearch(false);
    } catch (err: unknown) {
      setSearchError(err instanceof ApiError ? err.message : "Unable to restore upcoming events.");
    } finally {
      setSearching(false);
    }
  }

  function updateField(field: keyof FilterFormValues, value: string) {
    setFormValues((prev) => ({ ...prev, [field]: value }));
  }

  const hasMoreFilterValues =
    formValues.start_date.trim() !== "" ||
    formValues.end_date.trim() !== "" ||
    formValues.min_price.trim() !== "" ||
    formValues.max_price.trim() !== "";
  const isMoreFiltersOpen = moreFiltersOpen || hasMoreFilterValues || dateRangeInvalid || priceRangeInvalid;
  const isEmptyFilteredState = !initialLoading && !loadError && events.length === 0 && hasActiveSearch;
  const hasAnyFilterInput =
    hasActiveSearch || Object.keys(normalizeFilters(formValues)).length > 0;

  return (
    <div className="space-y-4">
      <h1 className="font-display text-page-title text-ink">Upcoming events</h1>

      <section
        aria-label="Search and filter events"
        className="rounded-card border border-divider bg-surface p-4"
      >
        <form onSubmit={handleSearchSubmit} className="space-y-3" noValidate>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-[1fr_1fr_1fr_auto] lg:items-end">
            <div>
              <label htmlFor="filter-name" className="block text-label text-ink">
                Event name
              </label>
              <input
                id="filter-name"
                name="name"
                type="text"
                value={formValues.name}
                onChange={(e) => updateField("name", e.target.value)}
                placeholder="Search by event name"
                className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink placeholder:text-muted/75 focus:border-primary focus:outline-none"
              />
            </div>

            <div>
              <label htmlFor="filter-venue" className="block text-label text-ink">
                Event venue
              </label>
              <input
                id="filter-venue"
                name="venue"
                type="text"
                value={formValues.venue}
                onChange={(e) => updateField("venue", e.target.value)}
                placeholder="Filter by venue"
                className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink placeholder:text-muted/75 focus:border-primary focus:outline-none"
              />
            </div>

            <div>
              <label htmlFor="filter-category" className="block text-label text-ink">
                Category
              </label>
              <select
                id="filter-category"
                name="category"
                value={formValues.category}
                onChange={(e) => updateField("category", e.target.value)}
                className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
              >
                <option value="">All categories</option>
                {categories.map((category) => (
                  <option key={category} value={category}>
                    {category}
                  </option>
                ))}
              </select>
            </div>

            <div className="flex flex-wrap items-center gap-2 sm:col-span-2 lg:col-span-1">
              <button
                type="submit"
                disabled={searching || initialLoading}
                className="inline-flex min-h-[44px] flex-1 items-center justify-center rounded-control bg-primary px-5 text-label text-white hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-60 lg:flex-none"
              >
                {searching && <span aria-hidden="true" className="motion-spinner" />}
                {searching ? "Searching..." : "Search"}
              </button>
              {hasAnyFilterInput && !isEmptyFilteredState && (
                <button
                  type="button"
                  onClick={handleClearFilters}
                  disabled={searching || initialLoading}
                  className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-input-border bg-surface px-4 text-label text-ink hover:bg-canvas disabled:cursor-not-allowed disabled:opacity-60"
                >
                  Clear filters
                </button>
              )}
            </div>
          </div>

          <details
            open={isMoreFiltersOpen}
            onToggle={(e) => setMoreFiltersOpen(e.currentTarget.open)}
            className="border-t border-divider pt-2"
          >
            <summary className="inline-flex min-h-[44px] cursor-pointer items-center rounded-control px-1 text-label text-ink hover:text-primary">
              More filters
            </summary>

            <div className="grid grid-cols-1 gap-3 pt-2 sm:grid-cols-2 lg:grid-cols-4">
              <div>
                <label htmlFor="filter-start-date" className="block text-label text-ink">
                  From date
                </label>
                <input
                  id="filter-start-date"
                  name="start_date"
                  type="date"
                  value={formValues.start_date}
                  aria-invalid={dateRangeInvalid}
                  aria-describedby={dateRangeInvalid ? "filter-validation-error" : "utc-date-hint"}
                  onChange={(e) => updateField("start_date", e.target.value)}
                  className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
                />
              </div>

              <div>
                <label htmlFor="filter-end-date" className="block text-label text-ink">
                  To date
                </label>
                <input
                  id="filter-end-date"
                  name="end_date"
                  type="date"
                  value={formValues.end_date}
                  aria-invalid={dateRangeInvalid}
                  aria-describedby={dateRangeInvalid ? "filter-validation-error" : "utc-date-hint"}
                  onChange={(e) => updateField("end_date", e.target.value)}
                  className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
                />
              </div>

              <div>
                <label htmlFor="filter-min-price" className="block text-label text-ink">
                  Min price (₹)
                </label>
                <input
                  id="filter-min-price"
                  name="min_price"
                  type="text"
                  inputMode="decimal"
                  value={formValues.min_price}
                  aria-invalid={priceRangeInvalid}
                  aria-describedby={priceRangeInvalid ? "filter-validation-error" : undefined}
                  onChange={(e) => updateField("min_price", e.target.value)}
                  placeholder="0"
                  className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink tabular-nums placeholder:text-muted/75 focus:border-primary focus:outline-none"
                />
              </div>

              <div>
                <label htmlFor="filter-max-price" className="block text-label text-ink">
                  Max price (₹)
                </label>
                <input
                  id="filter-max-price"
                  name="max_price"
                  type="text"
                  inputMode="decimal"
                  value={formValues.max_price}
                  aria-invalid={priceRangeInvalid}
                  aria-describedby={priceRangeInvalid ? "filter-validation-error" : undefined}
                  onChange={(e) => updateField("max_price", e.target.value)}
                  placeholder="5000"
                  className="mt-1 block min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink tabular-nums placeholder:text-muted/75 focus:border-primary focus:outline-none"
                />
              </div>
            </div>

            <p id="utc-date-hint" className="mt-2 text-meta text-muted">
              Dates are matched in UTC.
            </p>
          </details>

          {validationError && (
            <div
              id="filter-validation-error"
              role="alert"
              className="motion-fade rounded-control border border-danger/25 bg-danger/5 px-4 py-3 text-meta text-danger"
            >
              {validationError}
            </div>
          )}
        </form>
      </section>

      {initialLoading && (
        <div
          role="status"
          className="motion-fade rounded-card border border-divider bg-surface p-6 text-body text-muted"
        >
          Loading upcoming events...
        </div>
      )}

      {!initialLoading && loadError && (
        <div
          role="alert"
          className="motion-fade flex flex-col items-start justify-between gap-4 rounded-card border border-danger/25 bg-surface p-6 sm:flex-row sm:items-center"
        >
          <div>
            <h2 className="font-display text-section-heading text-ink">Unable to load events</h2>
            <p className="mt-1 text-body text-danger">{loadError}</p>
          </div>
          <button
            type="button"
            onClick={() => void loadUpcomingEvents()}
            className="inline-flex min-h-[44px] items-center rounded-control bg-primary px-4 text-label text-white hover:bg-primary-hover"
          >
            Try again
          </button>
        </div>
      )}

      {!initialLoading && !loadError && (
        <>
          {searching && (
            <p role="status" className="motion-fade text-meta text-muted">
              Updating event results...
            </p>
          )}

          {searchError && (
            <div
              role="alert"
              className="motion-fade rounded-control border border-danger/25 bg-danger/5 px-4 py-3 text-meta text-danger"
            >
              {searchError}
            </div>
          )}

          {events.length === 0 ? (
            <div className="motion-fade rounded-card border border-divider bg-surface p-8 text-center">
              <p className="font-display text-section-heading text-ink">
                {hasActiveSearch
                  ? "No events match your filters"
                  : "No upcoming events yet. Check back soon."}
              </p>
              {hasActiveSearch && (
                <button
                  type="button"
                  onClick={handleClearFilters}
                  className="mt-4 inline-flex min-h-[44px] items-center rounded-control border border-input-border bg-surface px-4 text-label text-ink hover:bg-canvas"
                >
                  Clear filters
                </button>
              )}
            </div>
          ) : (
            <div className="space-y-3">
              {events.map((event, index) => {
                const dateBlock = formatIstDateBlock(event.date_time);
                const hasStarted = new Date(event.date_time).getTime() <= Date.now();
                const soldOut = event.seats_available <= 0;
                const lowAvailability = !soldOut && event.seats_available < 10;

                return (
                  <article
                    key={event.id}
                    style={{ animationDelay: `${Math.min(index, 6) * 35}ms` }}
                    className="motion-card motion-surface flex flex-col gap-4 rounded-card border border-divider bg-surface p-4 hover:border-muted/50 hover:shadow-sm sm:flex-row sm:items-center sm:justify-between sm:p-5"
                  >
                    <div className="flex min-w-0 flex-1 items-start gap-4">
                      <div className="shrink-0 rounded-control bg-[#FBEAE6] px-3 py-2 text-center">
                        <span className="block font-display text-2xl font-bold leading-none text-primary tabular-nums">
                          {dateBlock.day}
                        </span>
                        <span className="mt-1 block text-[11px] font-semibold uppercase tracking-wide text-primary">
                          {dateBlock.month}
                        </span>
                      </div>

                      <div className="min-w-0 flex-1">
                        <h2 className="font-display text-event-name font-bold text-ink">
                          {event.name}
                        </h2>
                        <p className="mt-1 text-meta text-muted">{event.venue}</p>
                        <div className="mt-1.5 flex flex-wrap items-center gap-2 text-meta text-muted">
                          <span>{formatIstDateTime(event.date_time)}</span>
                          <span className="rounded-control border border-divider bg-canvas px-2 py-0.5 text-ink">
                            {event.category}
                          </span>
                          <span className="rounded-control border border-divider bg-canvas px-2 py-0.5 font-medium text-muted tabular-nums">
                            {event.event_code}
                          </span>
                        </div>
                      </div>
                    </div>

                    <div className="flex flex-col items-start gap-2.5 border-t border-divider pt-3 sm:shrink-0 sm:items-end sm:border-t-0 sm:pt-0 sm:text-right">
                      <div>
                        <span className="block font-display text-lg font-semibold text-ink tabular-nums">
                          {formatInr(event.ticket_price)}
                        </span>
                        <div className="mt-1">
                          {soldOut ? (
                            <span className="inline-block rounded-control border border-danger/25 bg-danger/5 px-2.5 py-0.5 text-meta font-medium text-danger">
                              Sold out
                            </span>
                          ) : hasStarted ? (
                            <span className="inline-block rounded-control border border-divider bg-canvas px-2.5 py-0.5 text-meta font-medium text-muted">
                              Event started
                            </span>
                          ) : lowAvailability ? (
                            <span className="inline-block rounded-control border border-warning/30 bg-warning/5 px-2.5 py-0.5 text-meta font-medium text-warning tabular-nums">
                              {`Only ${formatIndianInteger(event.seats_available)} left`}
                            </span>
                          ) : (
                            <span className="text-meta text-muted">
                              <span className="font-medium text-ink tabular-nums">
                                {formatIndianInteger(event.seats_available)}
                              </span>{" "}
                              available seats
                            </span>
                          )}
                        </div>
                      </div>

                      {!soldOut && !hasStarted && (
                        <button
                          type="button"
                          onClick={() => handleBookClick(event)}
                          className="inline-flex min-h-[44px] w-full items-center justify-center rounded-control bg-primary px-5 text-label text-white hover:bg-primary-hover sm:w-auto"
                        >
                          Book tickets
                        </button>
                      )}
                    </div>
                  </article>
                );
              })}
            </div>
          )}
        </>
      )}
      <BookingDialog
        event={selectedEvent}
        onClose={() => setSelectedEvent(null)}
        onBookingConfirmed={refreshDisplayedEvents}
        onSessionExpired={(eventId) => {
          setSelectedEvent(null);
          navigate("/login", { state: { from: `/?book=${eventId}` } });
        }}
      />
    </div>
  );
}
