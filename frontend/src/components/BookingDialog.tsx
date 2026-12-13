import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { ApiError } from "../api/client";
import { useAuth } from "../auth/session";
import type { Booking, Event } from "../types/api";
import { useDialogSync } from "../utils/dialog";
import {
  formatIndianInteger,
  formatInr,
  formatIstDateTime,
  formatPaiseToInr,
  parseDecimalToPaise
} from "../utils/format";

interface BookingDialogProps {
  event: Event | null;
  onClose: () => void;
  onBookingConfirmed: () => Promise<void>;
  onSessionExpired: (eventId: number) => void;
}

export function BookingDialog({
  event,
  onClose,
  onBookingConfirmed,
  onSessionExpired
}: BookingDialogProps) {
  const { api } = useAuth();
  const dialogRef = useRef<HTMLDialogElement>(null);

  const [quantity, setQuantity] = useState("1");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [ambiguousOutcome, setAmbiguousOutcome] = useState(false);
  const [confirmedBooking, setConfirmedBooking] = useState<Booking | null>(null);

  useDialogSync(dialogRef, event !== null);

  useEffect(() => {
    setQuantity("1");
    setSubmitting(false);
    setError(null);
    setAmbiguousOutcome(false);
    setConfirmedBooking(null);
  }, [event]);

  if (!event) {
    return <dialog ref={dialogRef} aria-hidden="true" className="hidden" />;
  }

  const trimmedQty = quantity.trim();
  const parsedNumber = /^\d+$/.test(trimmedQty) ? Number(trimmedQty) : null;
  const parsedQty = parsedNumber !== null && Number.isSafeInteger(parsedNumber) ? parsedNumber : null;
  const maxSeats = event.seats_available;
  const canDecrease = !submitting && parsedQty !== null && parsedQty > 1;
  const canIncrease = !submitting && maxSeats > 0 && (parsedQty === null || parsedQty < maxSeats);
  const ticketPaise = parseDecimalToPaise(event.ticket_price);
  const estimatedTotal =
    parsedQty !== null && parsedQty >= 1 && ticketPaise !== null
      ? formatPaiseToInr(ticketPaise * BigInt(parsedQty))
      : null;

  function handleDecrease() {
    if (parsedQty !== null && parsedQty > 1) {
      setQuantity(String(parsedQty - 1));
    }
  }

  function handleIncrease() {
    if (parsedQty === null || parsedQty < 1) {
      setQuantity("1");
    } else if (parsedQty < maxSeats) {
      setQuantity(String(parsedQty + 1));
    }
  }

  async function handleSubmit(formEvent: FormEvent<HTMLFormElement>) {
    formEvent.preventDefault();
    if (!event || submitting) return;

    setError(null);
    setAmbiguousOutcome(false);

    if (parsedQty === null || parsedQty < 1) {
      setError("Please enter a whole number of at least 1 ticket.");
      return;
    }

    if (parsedQty > maxSeats) {
      setError(`Requested tickets cannot exceed ${formatIndianInteger(maxSeats)} available seats.`);
      return;
    }

    setSubmitting(true);
    try {
      const booking = await api.bookEvent(event.id, { tickets: parsedQty });
      setConfirmedBooking(booking);
      try {
        await onBookingConfirmed();
      } catch {
        // Seat refresh failure should not discard the server-confirmed booking view.
      }
    } catch (err: unknown) {
      if (err instanceof ApiError && err.status === 401) {
        onSessionExpired(event.id);
        return;
      }
      if (err instanceof ApiError && err.status === 0) {
        setAmbiguousOutcome(true);
        setError(
          "The booking outcome is unknown because the network request did not complete. Do not retry immediately — check My bookings before attempting another booking."
        );
      } else if (err instanceof ApiError) {
        setError(err.message);
      } else {
        setError("Unable to complete booking. Please try again.");
      }
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <dialog
      ref={dialogRef}
      aria-labelledby="booking-dialog-title"
      onCancel={(e) => {
        e.preventDefault();
        if (!submitting) onClose();
      }}
      className="w-full max-w-lg rounded-card border border-divider bg-surface p-6 text-ink shadow-xl backdrop:bg-black/40 backdrop:backdrop-blur-[1px]"
    >
      <div className="flex items-start justify-between gap-4">
        <div>
          <h2 id="booking-dialog-title" className="font-display text-section-heading text-ink">
            {event.name}
          </h2>
          <p className="mt-1 text-meta text-muted">
            {event.venue} &middot; {formatIstDateTime(event.date_time)}
          </p>
        </div>
        <button
          type="button"
          onClick={onClose}
          disabled={submitting}
          aria-label="Close booking dialog"
          className="inline-flex min-h-[44px] items-center rounded-control border border-input-border px-3 text-label text-ink hover:bg-canvas disabled:opacity-60"
        >
          Close
        </button>
      </div>

      {confirmedBooking ? (
        <div className="motion-fade mt-5 space-y-4">
          <div
            role="status"
            className="rounded-control border border-success/25 bg-success/5 px-4 py-3 text-body text-success"
          >
            Booking confirmed for {formatIndianInteger(confirmedBooking.tickets)}{" "}
            {confirmedBooking.tickets === 1 ? "ticket" : "tickets"}.
          </div>

          <dl className="space-y-2 rounded-control border border-divider bg-canvas p-4 text-meta">
            <div className="flex justify-between">
              <dt className="text-muted">Booking ID</dt>
              <dd className="font-medium text-ink tabular-nums">#{confirmedBooking.id}</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-muted">Ticket price</dt>
              <dd className="font-medium text-ink tabular-nums">
                {formatInr(confirmedBooking.ticket_price)}
              </dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-muted">Confirmed total</dt>
              <dd className="font-semibold text-ink tabular-nums">
                {formatInr(confirmedBooking.total_price)}
              </dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-muted">Status</dt>
              <dd className="font-medium capitalize text-success">{confirmedBooking.status}</dd>
            </div>
          </dl>

          <div className="flex flex-col gap-3 sm:flex-row sm:justify-end">
            <Link
              to="/bookings"
              onClick={onClose}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-input-border bg-surface px-4 text-label text-ink hover:bg-canvas"
            >
              View my bookings
            </Link>
            <button
              type="button"
              onClick={onClose}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control bg-primary px-5 text-label text-white hover:bg-primary-hover"
            >
              Done
            </button>
          </div>
        </div>
      ) : (
        <form onSubmit={handleSubmit} className="mt-5 space-y-4" noValidate>
          <div className="grid grid-cols-2 gap-3 rounded-control border border-divider bg-canvas p-4 text-meta">
            <div>
              <span className="block text-muted">Ticket price</span>
              <span className="font-medium text-ink tabular-nums">
                {formatInr(event.ticket_price)}
              </span>
            </div>
            <div className="text-right">
              <span className="block text-muted">Available seats</span>
              <span className="font-medium text-ink tabular-nums">
                {formatIndianInteger(event.seats_available)}
              </span>
            </div>
          </div>

          <div>
            <label htmlFor="booking-tickets" className="block text-label text-ink">
              Number of tickets
            </label>
            <div className="mt-1 flex items-center gap-2">
              <button
                type="button"
                aria-label="Decrease tickets"
                onClick={handleDecrease}
                disabled={!canDecrease}
                className="inline-flex min-h-[44px] min-w-[44px] items-center justify-center rounded-control border border-input-border bg-surface text-body font-semibold text-ink hover:bg-canvas disabled:cursor-not-allowed disabled:opacity-50"
              >
                -
              </button>
              <input
                id="booking-tickets"
                name="tickets"
                type="number"
                min={1}
                max={event.seats_available}
                step={1}
                value={quantity}
                aria-invalid={Boolean(error)}
                aria-describedby={error ? "booking-error" : undefined}
                onChange={(e) => setQuantity(e.target.value)}
                className="block min-h-[44px] min-w-0 flex-1 rounded-control border border-input-border bg-surface px-3 py-2 text-center text-body text-ink tabular-nums focus:border-primary focus:outline-none"
              />
              <button
                type="button"
                aria-label="Increase tickets"
                onClick={handleIncrease}
                disabled={!canIncrease}
                className="inline-flex min-h-[44px] min-w-[44px] items-center justify-center rounded-control border border-input-border bg-surface text-body font-semibold text-ink hover:bg-canvas disabled:cursor-not-allowed disabled:opacity-50"
              >
                +
              </button>
            </div>
          </div>

          <div className="flex items-baseline justify-between rounded-control border border-divider bg-canvas px-4 py-3">
            <div>
              <span className="block text-label text-ink">Estimated total</span>
              <span className="block text-[12px] text-muted">
                Estimate only — final total is confirmed by the server.
              </span>
            </div>
            <span className="font-display text-lg font-semibold text-ink tabular-nums">
              {estimatedTotal ?? "—"}
            </span>
          </div>

          {error && (
            <div
              id="booking-error"
              role="alert"
              className={`motion-fade rounded-control border px-4 py-3 text-meta ${
                ambiguousOutcome
                  ? "border-warning/30 bg-warning/5 text-warning"
                  : "border-danger/25 bg-danger/5 text-danger"
              }`}
            >
              <p>{error}</p>
              {ambiguousOutcome && (
                <Link
                  to="/bookings"
                  onClick={onClose}
                  className="mt-2 inline-block font-medium underline"
                >
                  Check My bookings
                </Link>
              )}
            </div>
          )}

          <div className="flex flex-col-reverse gap-3 sm:flex-row sm:justify-end">
            <button
              type="button"
              onClick={onClose}
              disabled={submitting}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-input-border bg-surface px-4 text-label text-ink hover:bg-canvas disabled:opacity-60"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={submitting}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control bg-primary px-5 text-label text-white hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-60"
            >
              {submitting && <span aria-hidden="true" className="motion-spinner" />}
              {submitting ? "Booking..." : "Confirm booking"}
            </button>
          </div>
        </form>
      )}
    </dialog>
  );
}
