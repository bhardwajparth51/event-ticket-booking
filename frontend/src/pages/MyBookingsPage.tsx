import { useCallback, useEffect, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { ApiError } from "../api/client";
import { useAuth } from "../auth/session";
import type { BookingHistoryItem } from "../types/api";
import { useDialogSync } from "../utils/dialog";
import { formatIndianInteger, formatInr, formatIstDateTime } from "../utils/format";

export function MyBookingsPage() {
  const { api } = useAuth();
  const dialogRef = useRef<HTMLDialogElement>(null);

  const [bookings, setBookings] = useState<BookingHistoryItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [cancelTarget, setCancelTarget] = useState<BookingHistoryItem | null>(null);
  const [cancelling, setCancelling] = useState(false);
  const [cancelError, setCancelError] = useState<string | null>(null);
  const [cancelNotice, setCancelNotice] = useState<string | null>(null);

  const loadBookings = useCallback(async () => {
    setLoading(true);
    setLoadError(null);

    try {
      const data = await api.fetchMyBookings();
      setBookings(data);
    } catch (err: unknown) {
      setLoadError(err instanceof ApiError ? err.message : "Failed to load your bookings.");
    } finally {
      setLoading(false);
    }
  }, [api]);

  useEffect(() => {
    void loadBookings();
  }, [loadBookings]);

  useDialogSync(dialogRef, cancelTarget !== null);

  function openCancelDialog(booking: BookingHistoryItem) {
    setCancelError(null);
    setCancelTarget(booking);
  }

  function closeCancelDialog() {
    if (cancelling) return;
    setCancelError(null);
    setCancelTarget(null);
  }

  async function handleConfirmCancellation() {
    if (!cancelTarget || cancelling) return;

    setCancelError(null);
    setCancelling(true);
    try {
      const updated = await api.cancelBooking(cancelTarget.id);
      try {
        const refreshed = await api.fetchMyBookings();
        setBookings(refreshed);
      } catch {
        setBookings((prev) =>
          prev.map((item) =>
            item.id === updated.id ? { ...item, status: updated.status } : item
          )
        );
      }
      setCancelNotice(
        `Booking #${updated.id} for ${updated.event_name} has been cancelled. Available seats have been restored.`
      );
      setCancelTarget(null);
    } catch (err: unknown) {
      setCancelError(
        err instanceof ApiError ? err.message : "Unable to cancel booking. Please try again."
      );
    } finally {
      setCancelling(false);
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="font-display text-page-title text-ink">My bookings</h1>
          <p className="mt-1 text-body text-muted">
            View your ticket history, booking totals, and cancel upcoming bookings.
          </p>
        </div>
        {!loading && !loadError && bookings.length > 0 && (
          <Link
            to="/"
            className="inline-flex min-h-[44px] items-center rounded-control border border-input-border bg-surface px-4 text-label text-ink hover:bg-canvas"
          >
            Browse upcoming events
          </Link>
        )}
      </div>

      {cancelNotice && (
        <div
          role="status"
          className="motion-fade rounded-control border border-success/25 bg-success/5 px-4 py-3 text-body text-success"
        >
          {cancelNotice}
        </div>
      )}

      {loading && (
        <div
          role="status"
          className="motion-fade rounded-card border border-divider bg-surface p-6 text-body text-muted"
        >
          Loading your bookings...
        </div>
      )}

      {!loading && loadError && (
        <div
          role="alert"
          className="motion-fade flex flex-col items-start justify-between gap-4 rounded-card border border-danger/25 bg-surface p-6 sm:flex-row sm:items-center"
        >
          <div>
            <h2 className="font-display text-section-heading text-ink">Unable to load bookings</h2>
            <p className="mt-1 text-body text-danger">{loadError}</p>
          </div>
          <button
            type="button"
            onClick={() => void loadBookings()}
            className="inline-flex min-h-[44px] items-center rounded-control bg-primary px-4 text-label text-white hover:bg-primary-hover"
          >
            Try again
          </button>
        </div>
      )}

      {!loading && !loadError && bookings.length === 0 && (
        <div className="motion-fade rounded-card border border-divider bg-surface p-8 text-center">
          <p className="font-display text-section-heading text-ink">
            You have not booked any tickets yet.
          </p>
          <p className="mt-2 text-body text-muted">
            Explore upcoming events to book tickets in a few clicks.
          </p>
          <Link
            to="/"
            className="mt-4 inline-flex min-h-[44px] items-center rounded-control bg-primary px-5 text-label text-white hover:bg-primary-hover"
          >
            Browse upcoming events
          </Link>
        </div>
      )}

      {!loading && !loadError && bookings.length > 0 && (
        <div className="space-y-4">
          {bookings.map((booking, index) => {
            const isFutureEvent = new Date(booking.event_date_time).getTime() > Date.now();
            const isConfirmed = booking.status === "confirmed";
            const canCancel = isConfirmed && isFutureEvent;
            const statusLabel = isConfirmed ? "Confirmed" : "Cancelled";

            return (
              <article
                key={booking.id}
                style={{ animationDelay: `${Math.min(index, 6) * 35}ms` }}
                className="motion-card motion-surface rounded-card border border-divider bg-surface p-5 hover:border-muted/50 hover:shadow-sm"
              >
                <div className="flex flex-wrap items-start justify-between gap-3">
                  <div>
                    <div className="flex flex-wrap items-center gap-2 text-meta text-muted">
                      <span className="tabular-nums">Booking #{booking.id}</span>
                      <span aria-hidden="true">&middot;</span>
                      <span>{booking.event_category}</span>
                      <span aria-hidden="true">&middot;</span>
                      <span>Booked {formatIstDateTime(booking.booked_at)}</span>
                    </div>
                    <h2 className="mt-1 font-display text-event-name text-ink">
                      {booking.event_name}
                    </h2>
                  </div>

                  <span
                    key={booking.status}
                    className={`motion-fade rounded-control border px-3 py-1 text-label ${
                      isConfirmed
                        ? "border-success/30 bg-success/5 text-success"
                        : "border-divider bg-canvas text-muted"
                    }`}
                  >
                    {statusLabel}
                  </span>
                </div>

                <dl className="mt-4 grid grid-cols-1 gap-3 border-t border-divider pt-4 text-meta sm:grid-cols-2 lg:grid-cols-4">
                  <div>
                    <dt className="text-muted">Event venue</dt>
                    <dd className="mt-0.5 font-medium text-ink">{booking.event_venue}</dd>
                  </div>
                  <div>
                    <dt className="text-muted">Event date</dt>
                    <dd className="mt-0.5 font-medium text-ink">
                      {formatIstDateTime(booking.event_date_time)}
                    </dd>
                  </div>
                  <div>
                    <dt className="text-muted">Tickets</dt>
                    <dd className="mt-0.5 font-medium text-ink tabular-nums">
                      {formatIndianInteger(booking.tickets)} (
                      {formatInr(booking.ticket_price)} each)
                    </dd>
                  </div>
                  <div>
                    <dt className="text-muted">Price paid</dt>
                    <dd className="mt-0.5 font-display text-base font-semibold text-ink tabular-nums">
                      {formatInr(booking.total_price)}
                    </dd>
                  </div>
                </dl>

                {(canCancel || (isConfirmed && !isFutureEvent)) && (
                  <div className="mt-4 flex items-center justify-end border-t border-divider pt-4">
                    {canCancel ? (
                      <button
                        type="button"
                        onClick={() => openCancelDialog(booking)}
                        className="inline-flex min-h-[44px] items-center rounded-control border border-danger bg-surface px-4 text-label text-danger hover:bg-danger/5"
                      >
                        Cancel booking
                      </button>
                    ) : (
                      <span className="text-meta text-muted">
                        Event already started — cancellation closed.
                      </span>
                    )}
                  </div>
                )}
              </article>
            );
          })}
        </div>
      )}

      {cancelTarget ? (
        <dialog
          ref={dialogRef}
          aria-labelledby="cancel-dialog-title"
          onCancel={(e) => {
            e.preventDefault();
            closeCancelDialog();
          }}
          className="w-full max-w-md rounded-card border border-divider bg-surface p-6 text-ink shadow-xl backdrop:bg-black/40 backdrop:backdrop-blur-[1px]"
        >
          <h2 id="cancel-dialog-title" className="font-display text-section-heading text-ink">
            Cancel booking for {cancelTarget.event_name}?
          </h2>
          <p className="mt-2 text-body text-muted">
            Cancelling booking #{cancelTarget.id} will release{" "}
            <span className="font-medium text-ink tabular-nums">
              {formatIndianInteger(cancelTarget.tickets)}
            </span>{" "}
            {cancelTarget.tickets === 1 ? "ticket" : "tickets"} (price paid{" "}
            <span className="font-medium text-ink tabular-nums">
              {formatInr(cancelTarget.total_price)}
            </span>
            ). This cannot be undone.
          </p>

          {cancelError && (
            <div
              role="alert"
              className="motion-fade mt-4 rounded-control border border-danger/25 bg-danger/5 px-4 py-3 text-meta text-danger"
            >
              {cancelError}
            </div>
          )}

          <div className="mt-5 flex flex-col-reverse gap-3 sm:flex-row sm:justify-end">
            <button
              type="button"
              onClick={closeCancelDialog}
              disabled={cancelling}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-input-border bg-surface px-4 text-label text-ink hover:bg-canvas disabled:opacity-60"
            >
              Keep booking
            </button>
            <button
              type="button"
              onClick={() => void handleConfirmCancellation()}
              disabled={cancelling}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-danger bg-surface px-4 text-label text-danger hover:bg-danger/5 disabled:cursor-not-allowed disabled:opacity-60"
            >
              {cancelling && <span aria-hidden="true" className="motion-spinner" />}
              {cancelling ? "Cancelling..." : "Confirm cancellation"}
            </button>
          </div>
        </dialog>
      ) : (
        <dialog ref={dialogRef} aria-hidden="true" className="hidden" />
      )}
    </div>
  );
}
