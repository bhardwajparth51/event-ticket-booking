import { useEffect, useRef, useState, type FormEvent } from "react";
import { getApiErrorMessages } from "../api/client";
import type { Event } from "../types/api";
import { useDialogSync } from "../utils/dialog";
import { formatIndianInteger } from "../utils/format";

const MAX_SEATS = 2_147_483_647;
const INTEGER_RE = /^\d+$/;

function DialogAlert({ messages }: { messages: string[] }) {
  if (messages.length === 0) return null;

  return (
    <div
      role="alert"
      className="motion-fade rounded-control border border-danger/30 bg-danger/5 px-4 py-3 text-body text-danger"
    >
      {messages.length === 1 ? (
        <p>{messages[0]}</p>
      ) : (
        <ul className="list-disc space-y-1 pl-5">
          {messages.map((message, index) => (
            <li key={`${index}-${message}`}>{message}</li>
          ))}
        </ul>
      )}
    </div>
  );
}

interface AddSeatsDialogProps {
  event: Event | null;
  onAddSeats: (eventId: number, seats: number) => Promise<Event>;
  onClose: () => void;
  onSuccess: (updatedEvent: Event) => Promise<void>;
}

export function AddSeatsDialog({ event, onAddSeats, onClose, onSuccess }: AddSeatsDialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const [seatsInput, setSeatsInput] = useState("10");
  const [errors, setErrors] = useState<string[]>([]);
  const [isSubmitting, setIsSubmitting] = useState(false);

  useDialogSync(dialogRef, event !== null);

  useEffect(() => {
    if (event) {
      setSeatsInput("10");
      setErrors([]);
      setIsSubmitting(false);
    }
  }, [event]);

  async function handleSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!event || isSubmitting) return;

    const trimmed = seatsInput.trim();
    const parsed = INTEGER_RE.test(trimmed) ? Number(trimmed) : -1;
    if (!INTEGER_RE.test(trimmed) || !Number.isSafeInteger(parsed) || parsed < 1 || parsed > MAX_SEATS) {
      setErrors([`Enter at least 1 seat (up to ${formatIndianInteger(MAX_SEATS)}).`]);
      return;
    }

    setErrors([]);
    setIsSubmitting(true);
    try {
      const updatedEvent = await onAddSeats(event.id, parsed);
      await onSuccess(updatedEvent);
    } catch (err: unknown) {
      setErrors(getApiErrorMessages(err, "Unable to add seats right now. Please try again."));
    } finally {
      setIsSubmitting(false);
    }
  }

  return (
    <dialog
      ref={dialogRef}
      aria-hidden={!event || undefined}
      aria-labelledby="add-seats-dialog-title"
      onCancel={(e) => {
        e.preventDefault();
        if (!isSubmitting) onClose();
      }}
      className={
        event
          ? "w-full max-w-md rounded-card border border-divider bg-surface p-0 text-ink shadow-xl backdrop:bg-black/40 backdrop:backdrop-blur-[1px]"
          : "hidden"
      }
    >
      {event && (
        <form noValidate onSubmit={handleSubmit} className="space-y-4 p-4 sm:p-6">
          <div>
            <h2 id="add-seats-dialog-title" className="font-display text-section-heading text-ink">
              Add seats
            </h2>
            <p className="mt-1 text-body text-muted">
              {event.name} ({event.event_code}) · Currently {formatIndianInteger(event.seats_available)}{" "}
              available seats
            </p>
          </div>

          <DialogAlert messages={errors} />

          <div>
            <label htmlFor="add-seats-input" className="block text-label font-medium text-ink">
              Seats to add
            </label>
            <input
              id="add-seats-input"
              type="number"
              min={1}
              max={MAX_SEATS}
              step={1}
              value={seatsInput}
              onChange={(e) => setSeatsInput(e.target.value)}
              disabled={isSubmitting}
              className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink tabular-nums focus:border-primary focus:outline-none"
            />
          </div>

          <div className="flex flex-wrap items-center justify-end gap-3 pt-2">
            <button
              type="button"
              onClick={onClose}
              disabled={isSubmitting}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-divider bg-surface px-4 text-body font-medium text-ink hover:bg-canvas disabled:cursor-not-allowed disabled:opacity-60"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={isSubmitting}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control bg-primary px-5 text-body font-semibold text-white hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-60"
            >
              {isSubmitting && <span aria-hidden="true" className="motion-spinner" />}
              {isSubmitting ? "Adding seats..." : "Confirm add seats"}
            </button>
          </div>
        </form>
      )}
    </dialog>
  );
}

interface DeleteEventDialogProps {
  event: Event | null;
  onDeleteEvent: (eventId: number) => Promise<void>;
  onClose: () => void;
  onSuccess: (deletedEvent: Event) => Promise<void>;
}

export function DeleteEventDialog({ event, onDeleteEvent, onClose, onSuccess }: DeleteEventDialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const [errors, setErrors] = useState<string[]>([]);
  const [isDeleting, setIsDeleting] = useState(false);

  useDialogSync(dialogRef, event !== null);

  useEffect(() => {
    if (event) {
      setErrors([]);
      setIsDeleting(false);
    }
  }, [event]);

  async function handleConfirmDelete() {
    if (!event || isDeleting) return;

    setErrors([]);
    setIsDeleting(true);
    try {
      await onDeleteEvent(event.id);
      await onSuccess(event);
    } catch (err: unknown) {
      setErrors(getApiErrorMessages(err, "Unable to delete this event right now. Please try again."));
    } finally {
      setIsDeleting(false);
    }
  }

  return (
    <dialog
      ref={dialogRef}
      aria-hidden={!event || undefined}
      aria-labelledby="delete-event-dialog-title"
      onCancel={(e) => {
        e.preventDefault();
        if (!isDeleting) onClose();
      }}
      className={
        event
          ? "w-full max-w-md rounded-card border border-divider bg-surface p-0 text-ink shadow-xl backdrop:bg-black/40 backdrop:backdrop-blur-[1px]"
          : "hidden"
      }
    >
      {event && (
        <div className="space-y-4 p-4 sm:p-6">
          <div>
            <h2 id="delete-event-dialog-title" className="font-display text-section-heading text-ink">
              Delete event
            </h2>
            <p className="mt-1 text-body text-muted">
              Are you sure you want to permanently delete{" "}
              <span className="font-semibold text-ink">{event.name}</span> ({event.event_code})? Events
              with existing bookings cannot be deleted.
            </p>
          </div>

          <DialogAlert messages={errors} />

          <div className="flex flex-wrap items-center justify-end gap-3 pt-2">
            <button
              type="button"
              onClick={onClose}
              disabled={isDeleting}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-divider bg-surface px-4 text-body font-medium text-ink hover:bg-canvas disabled:cursor-not-allowed disabled:opacity-60"
            >
              Keep event
            </button>
            <button
              type="button"
              onClick={handleConfirmDelete}
              disabled={isDeleting}
              className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-danger bg-surface px-5 text-body font-semibold text-danger hover:bg-danger/5 disabled:cursor-not-allowed disabled:opacity-60"
            >
              {isDeleting && <span aria-hidden="true" className="motion-spinner" />}
              {isDeleting ? "Deleting..." : "Confirm deletion"}
            </button>
          </div>
        </div>
      )}
    </dialog>
  );
}
