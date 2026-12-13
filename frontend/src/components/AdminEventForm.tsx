import { useState, type FormEvent } from "react";
import { getApiErrorMessages } from "../api/client";
import type { Event, EventInput } from "../types/api";
import {
  formatIndianInteger,
  istInputToUtcIso,
  parseDecimalToPaise,
  toIstDateTimeLocalInput
} from "../utils/format";

const MAX_SEATS = 2_147_483_647;
const MAX_TICKET_PRICE_PAISE = 9_999_999_999n;
const INTEGER_RE = /^\d+$/;

interface EventFormState {
  eventCode: string;
  name: string;
  venue: string;
  category: string;
  dateTimeLocal: string;
  ticketPrice: string;
  seatsAvailable: string;
}

const EMPTY_FORM: EventFormState = {
  eventCode: "",
  name: "",
  venue: "",
  category: "",
  dateTimeLocal: "",
  ticketPrice: "",
  seatsAvailable: ""
};

function eventToFormState(event: Event): EventFormState {
  return {
    eventCode: event.event_code,
    name: event.name,
    venue: event.venue,
    category: event.category,
    dateTimeLocal: toIstDateTimeLocalInput(event.date_time),
    ticketPrice: event.ticket_price,
    seatsAvailable: String(event.seats_available)
  };
}

function validateEventForm(form: EventFormState): {
  payload: EventInput | null;
  errors: string[];
} {
  const errors: string[] = [];
  const eventCode = form.eventCode.trim();
  const name = form.name.trim();
  const venue = form.venue.trim();
  const category = form.category.trim();
  const ticketPrice = form.ticketPrice.trim();
  const seatsRaw = form.seatsAvailable.trim();

  if (!eventCode) errors.push("Event code is required.");
  if (!name) errors.push("Event name is required.");
  if (!venue) errors.push("Event venue is required.");
  if (!category) errors.push("Category is required.");

  const utcDateTime = istInputToUtcIso(form.dateTimeLocal);
  if (!utcDateTime) {
    errors.push("Enter a valid date and time in IST.");
  }

  const paise = parseDecimalToPaise(ticketPrice);
  if (paise === null || paise < 0n || paise > MAX_TICKET_PRICE_PAISE) {
    errors.push(
      "Ticket price must be a non-negative amount up to ₹9,99,99,999.99 with at most 2 decimal places."
    );
  }

  const seatsValid = INTEGER_RE.test(seatsRaw);
  const seatsNumber = seatsValid ? Number(seatsRaw) : -1;
  if (!seatsValid || !Number.isSafeInteger(seatsNumber) || seatsNumber < 0 || seatsNumber > MAX_SEATS) {
    errors.push(
      `Available seats must be a non-negative whole number up to ${formatIndianInteger(MAX_SEATS)}.`
    );
  }

  if (errors.length > 0 || !utcDateTime) {
    return { payload: null, errors };
  }

  return {
    payload: {
      event_code: eventCode,
      name,
      venue,
      category,
      date_time: utcDateTime,
      ticket_price: ticketPrice,
      seats_available: seatsNumber
    },
    errors: []
  };
}

interface AdminEventFormProps {
  mode: "create" | "edit";
  editingEvent: Event | null;
  onSave: (payload: EventInput, editingEvent: Event | null) => Promise<void>;
  onCancel: () => void;
}

export function AdminEventForm({ mode, editingEvent, onSave, onCancel }: AdminEventFormProps) {
  const [formState, setFormState] = useState<EventFormState>(() =>
    mode === "edit" && editingEvent ? eventToFormState(editingEvent) : EMPTY_FORM
  );
  const [formErrors, setFormErrors] = useState<string[]>([]);
  const [isSaving, setIsSaving] = useState(false);

  function updateField<K extends keyof EventFormState>(field: K, value: EventFormState[K]) {
    setFormState((prev) => ({ ...prev, [field]: value }));
  }

  async function handleSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (isSaving) return;

    const { payload, errors } = validateEventForm(formState);
    if (!payload) {
      setFormErrors(errors);
      return;
    }

    setFormErrors([]);
    setIsSaving(true);
    try {
      await onSave(payload, editingEvent);
    } catch (err: unknown) {
      setFormErrors(getApiErrorMessages(err, "Unable to save event. Please review your details."));
    } finally {
      setIsSaving(false);
    }
  }

  return (
    <section
      aria-labelledby="event-form-heading"
      className="motion-rise rounded-card border border-divider bg-surface p-6"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 id="event-form-heading" className="font-display text-section-heading text-ink">
          {mode === "edit" ? `Edit event: ${editingEvent?.name ?? ""}` : "New event"}
        </h2>
        <button
          type="button"
          onClick={() => {
            if (!isSaving) onCancel();
          }}
          disabled={isSaving}
          className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-divider bg-surface px-4 text-body font-medium text-ink hover:bg-canvas disabled:cursor-not-allowed disabled:opacity-60"
        >
          Cancel
        </button>
      </div>

      <form noValidate onSubmit={handleSubmit} className="mt-5 space-y-4">
        {formErrors.length > 0 && (
          <div
            role="alert"
            className="motion-fade rounded-control border border-danger/30 bg-danger/5 px-4 py-3 text-body text-danger"
          >
            {formErrors.length === 1 ? (
              <p>{formErrors[0]}</p>
            ) : (
              <ul className="list-disc space-y-1 pl-5">
                {formErrors.map((message, index) => (
                  <li key={`${index}-${message}`}>{message}</li>
                ))}
              </ul>
            )}
          </div>
        )}

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <div>
            <label htmlFor="event-code-input" className="block text-label font-medium text-ink">
              Event code
            </label>
            <input
              id="event-code-input"
              type="text"
              value={formState.eventCode}
              onChange={(e) => updateField("eventCode", e.target.value)}
              disabled={isSaving}
              placeholder="e.g. TECHCONF2027"
              className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
            />
          </div>

          <div>
            <label htmlFor="event-name-input" className="block text-label font-medium text-ink">
              Event name
            </label>
            <input
              id="event-name-input"
              type="text"
              value={formState.name}
              onChange={(e) => updateField("name", e.target.value)}
              disabled={isSaving}
              className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
            />
          </div>

          <div>
            <label htmlFor="event-venue-input" className="block text-label font-medium text-ink">
              Event venue
            </label>
            <input
              id="event-venue-input"
              type="text"
              value={formState.venue}
              onChange={(e) => updateField("venue", e.target.value)}
              disabled={isSaving}
              className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
            />
          </div>

          <div>
            <label htmlFor="event-category-input" className="block text-label font-medium text-ink">
              Category
            </label>
            <input
              id="event-category-input"
              type="text"
              value={formState.category}
              onChange={(e) => updateField("category", e.target.value)}
              disabled={isSaving}
              className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink focus:border-primary focus:outline-none"
            />
          </div>

          <div>
            <label htmlFor="event-datetime-input" className="block text-label font-medium text-ink">
              Date and time (IST)
            </label>
            <input
              id="event-datetime-input"
              type="datetime-local"
              value={formState.dateTimeLocal}
              onChange={(e) => updateField("dateTimeLocal", e.target.value)}
              disabled={isSaving}
              className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink tabular-nums focus:border-primary focus:outline-none"
            />
          </div>

          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            <div>
              <label htmlFor="event-price-input" className="block text-label font-medium text-ink">
                Ticket price (₹)
              </label>
              <input
                id="event-price-input"
                type="text"
                inputMode="decimal"
                value={formState.ticketPrice}
                onChange={(e) => updateField("ticketPrice", e.target.value)}
                disabled={isSaving}
                placeholder="1500.00"
                className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink tabular-nums focus:border-primary focus:outline-none"
              />
            </div>

            <div>
              <label htmlFor="event-seats-input" className="block text-label font-medium text-ink">
                Available seats
              </label>
              <input
                id="event-seats-input"
                type="number"
                min={0}
                max={MAX_SEATS}
                step={1}
                value={formState.seatsAvailable}
                onChange={(e) => updateField("seatsAvailable", e.target.value)}
                disabled={isSaving}
                className="mt-1.5 min-h-[44px] w-full rounded-control border border-input-border bg-surface px-3 py-2 text-body text-ink tabular-nums focus:border-primary focus:outline-none"
              />
            </div>
          </div>
        </div>

        <div className="flex flex-wrap items-center justify-end gap-3 pt-2">
          <button
            type="submit"
            disabled={isSaving}
            className="inline-flex min-h-[44px] items-center justify-center rounded-control bg-primary px-5 text-body font-semibold text-white hover:bg-primary-hover disabled:cursor-not-allowed disabled:opacity-60"
          >
            {isSaving && <span aria-hidden="true" className="motion-spinner" />}
            {isSaving ? "Saving..." : mode === "edit" ? "Save changes" : "Save event"}
          </button>
        </div>
      </form>
    </section>
  );
}
