import { useCallback, useEffect, useState } from "react";
import { getApiErrorMessages } from "../api/client";
import { useAuth } from "../auth/session";
import { AddSeatsDialog, DeleteEventDialog } from "../components/AdminEventDialogs";
import { AdminEventForm } from "../components/AdminEventForm";
import type { Event, EventInput } from "../types/api";
import { formatIndianInteger, formatInr, formatIstDateTime } from "../utils/format";

export function AdminEventsPage() {
  const { api } = useAuth();
  const [events, setEvents] = useState<Event[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);

  const [formMode, setFormMode] = useState<"closed" | "create" | "edit">("closed");
  const [editingEvent, setEditingEvent] = useState<Event | null>(null);
  const [addSeatsTarget, setAddSeatsTarget] = useState<Event | null>(null);
  const [deleteTarget, setDeleteTarget] = useState<Event | null>(null);

  const loadEvents = useCallback(async () => {
    setIsLoading(true);
    setLoadError(null);
    try {
      const fetchedEvents = await api.fetchEvents();
      setEvents(fetchedEvents);
    } catch (err: unknown) {
      const messages = getApiErrorMessages(err, "Unable to load events right now. Please try again.");
      setLoadError(messages[0]);
    } finally {
      setIsLoading(false);
    }
  }, [api]);

  useEffect(() => {
    void loadEvents();
  }, [loadEvents]);

  async function handleSaveEvent(payload: EventInput, targetEvent: Event | null) {
    if (formMode === "edit" && targetEvent) {
      const updatedEvent = await api.updateEvent(targetEvent.id, payload);
      setFormMode("closed");
      setEditingEvent(null);
      await loadEvents();
      setStatusMessage(`Updated event ${updatedEvent.name}.`);
      return;
    }

    const createdEvent = await api.createEvent(payload);
    setFormMode("closed");
    setEditingEvent(null);
    await loadEvents();
    setStatusMessage(`Created event ${createdEvent.name}.`);
  }

  return (
    <section className="space-y-6">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="font-display text-page-title text-ink">Admin events</h1>
          <p className="mt-1 text-body text-muted">
            Create, update, add seats to, or remove upcoming events. All schedules are entered and
            displayed in IST.
          </p>
        </div>

        <button
          type="button"
          onClick={() => {
            setFormMode("create");
            setEditingEvent(null);
            setStatusMessage(null);
          }}
          className="inline-flex min-h-[44px] items-center justify-center rounded-control bg-primary px-5 text-body font-semibold text-white hover:bg-primary-hover"
        >
          Create event
        </button>
      </div>

      {statusMessage && (
        <div
          role="status"
          className="motion-fade rounded-control border border-success/30 bg-success/5 px-4 py-3 text-body font-medium text-success"
        >
          {statusMessage}
        </div>
      )}

      {formMode !== "closed" && (
        <AdminEventForm
          key={`${formMode}-${editingEvent?.id ?? "new"}`}
          mode={formMode}
          editingEvent={editingEvent}
          onSave={handleSaveEvent}
          onCancel={() => {
            setFormMode("closed");
            setEditingEvent(null);
          }}
        />
      )}

      {isLoading ? (
        <div
          role="status"
          className="motion-fade rounded-card border border-divider bg-surface p-6 text-body text-muted"
        >
          Loading events...
        </div>
      ) : loadError ? (
        <div
          role="alert"
          className="motion-fade space-y-3 rounded-card border border-danger/30 bg-surface p-6 text-body text-danger"
        >
          <p>{loadError}</p>
          <button
            type="button"
            onClick={() => void loadEvents()}
            className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-divider bg-surface px-4 text-body font-medium text-ink hover:bg-canvas"
          >
            Try again
          </button>
        </div>
      ) : events.length === 0 ? (
        <div className="motion-fade rounded-card border border-divider bg-surface p-6 text-body text-muted">
          No upcoming events found. Use &ldquo;Create event&rdquo; above to add one.
        </div>
      ) : (
        <div className="overflow-x-auto rounded-card border border-divider bg-surface">
          <table className="w-full border-collapse text-left text-body">
            <thead>
              <tr className="border-b border-divider bg-canvas/70 text-meta font-semibold uppercase tracking-wide text-muted">
                <th scope="col" className="px-4 py-3">
                  Event
                </th>
                <th scope="col" className="px-4 py-3">
                  Event venue
                </th>
                <th scope="col" className="px-4 py-3">
                  Category
                </th>
                <th scope="col" className="px-4 py-3">
                  Schedule (IST)
                </th>
                <th scope="col" className="px-4 py-3 text-right">
                  Ticket price
                </th>
                <th scope="col" className="px-4 py-3 text-right">
                  Available seats
                </th>
                <th scope="col" className="px-4 py-3 text-right">
                  Actions
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-divider">
              {events.map((event) => (
                <tr key={event.id} className="align-top transition-colors duration-150 hover:bg-canvas/60">
                  <td className="px-4 py-3.5">
                    <div className="font-semibold text-ink">{event.name}</div>
                    <div className="text-meta font-medium text-muted">{event.event_code}</div>
                  </td>
                  <td className="px-4 py-3.5 text-ink">{event.venue}</td>
                  <td className="px-4 py-3.5 text-ink">{event.category}</td>
                  <td className="px-4 py-3.5 whitespace-nowrap text-ink">
                    {formatIstDateTime(event.date_time)}
                  </td>
                  <td className="px-4 py-3.5 text-right whitespace-nowrap font-medium text-ink tabular-nums">
                    {formatInr(event.ticket_price)}
                  </td>
                  <td className="px-4 py-3.5 text-right whitespace-nowrap font-medium text-ink tabular-nums">
                    {formatIndianInteger(event.seats_available)}
                  </td>
                  <td className="px-4 py-3.5">
                    <div className="flex flex-wrap items-center justify-end gap-2">
                      <button
                        type="button"
                        onClick={() => {
                          setFormMode("edit");
                          setEditingEvent(event);
                          setStatusMessage(null);
                        }}
                        className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-divider bg-surface px-3 text-label font-medium text-ink hover:bg-canvas"
                      >
                        Edit
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setStatusMessage(null);
                          setAddSeatsTarget(event);
                        }}
                        className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-divider bg-surface px-3 text-label font-medium text-ink hover:bg-canvas"
                      >
                        Add seats
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setStatusMessage(null);
                          setDeleteTarget(event);
                        }}
                        className="inline-flex min-h-[44px] items-center justify-center rounded-control border border-danger bg-surface px-3 text-label font-medium text-danger hover:bg-danger/5"
                      >
                        Delete
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <AddSeatsDialog
        event={addSeatsTarget}
        onAddSeats={(eventId, seats) => api.addSeats(eventId, { seats })}
        onClose={() => setAddSeatsTarget(null)}
        onSuccess={async (updatedEvent) => {
          setAddSeatsTarget(null);
          await loadEvents();
          setStatusMessage(
            `Updated seats for ${updatedEvent.name}: ${formatIndianInteger(updatedEvent.seats_available)} available seats.`
          );
        }}
      />

      <DeleteEventDialog
        event={deleteTarget}
        onDeleteEvent={(eventId) => api.deleteEvent(eventId)}
        onClose={() => setDeleteTarget(null)}
        onSuccess={async (deletedEvent) => {
          setDeleteTarget(null);
          await loadEvents();
          setStatusMessage(`Deleted event ${deletedEvent.name}.`);
        }}
      />
    </section>
  );
}
