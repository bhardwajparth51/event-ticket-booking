import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import App from "../App";
import type { Event } from "../types/api";

function createFakeJwt(expOffsetSeconds: number): string {
  const header = btoa(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const payload = btoa(
    JSON.stringify({
      sub: 2,
      iat: Math.floor(Date.now() / 1000),
      exp: Math.floor(Date.now() / 1000) + expOffsetSeconds
    })
  );
  return `${header}.${payload}.signature`;
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" }
  });
}

function seedAdminSession() {
  window.localStorage.setItem(
    "event_booking_session",
    JSON.stringify({
      token: createFakeJwt(3600),
      user: { id: 2, email: "admin@example.com", role: "admin" }
    })
  );
}

const sampleEvents: Event[] = [
  {
    id: 1,
    event_code: "MUMJAZZ2027",
    name: "Evening Jazz Night",
    venue: "NCPA, Mumbai",
    category: "Concert",
    date_time: "2027-05-15T13:00:00Z", // 2027-05-15T18:30 IST
    ticket_price: "1500.00",
    seats_available: 120
  }
];

describe("Admin event management page", () => {
  beforeEach(() => {
    window.localStorage.clear();
    seedAdminSession();
    window.history.pushState({}, "", "/admin/events");
    vi.restoreAllMocks();
  });

  it("loads and displays upcoming events in a management table and supports retry", async () => {
    vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ error: "Service unavailable" }, 500))
      .mockResolvedValueOnce(jsonResponse({ events: sampleEvents }));

    render(<App />);

    expect(screen.getByRole("status")).toHaveTextContent(/loading events/i);
    expect(await screen.findByRole("alert")).toHaveTextContent("Service unavailable");

    fireEvent.click(screen.getByRole("button", { name: /try again/i }));

    const table = await screen.findByRole("table");
    expect(within(table).getByText("Evening Jazz Night")).toBeInTheDocument();
    expect(within(table).getByText("MUMJAZZ2027")).toBeInTheDocument();
    expect(within(table).getByText("₹1,500.00")).toBeInTheDocument();
    expect(within(table).getByText("120")).toBeInTheDocument();
    expect(within(table).getByText(/15 May 2027/)).toBeInTheDocument();
  });

  it("validates create form, converts IST datetime to UTC ISO 8601, surfaces 422 errors, and refreshes on 201", async () => {
    const createdEvent: Event = {
      id: 2,
      event_code: "BLRTECH2027",
      name: "Bengaluru Systems Day",
      venue: "BIEC, Bengaluru",
      category: "Conference",
      date_time: "2027-06-01T13:00:00Z",
      ticket_price: "2500.00",
      seats_available: 200
    };

    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: [] }))
      .mockResolvedValueOnce(jsonResponse({ errors: ["Event code has already been taken"] }, 422))
      .mockResolvedValueOnce(jsonResponse({ event: createdEvent }, 201))
      .mockResolvedValueOnce(jsonResponse({ events: [createdEvent] }));

    render(<App />);
    expect(await screen.findByText(/no upcoming events/i)).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: /create event/i }));

    // Client validation blocks empty submit without calling POST /api/events
    fireEvent.click(screen.getByRole("button", { name: /save event/i }));
    expect(screen.getByRole("alert")).toBeInTheDocument();
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    fireEvent.change(screen.getByLabelText(/event code/i), { target: { value: "BLRTECH2027" } });
    fireEvent.change(screen.getByLabelText(/event name/i), {
      target: { value: "Bengaluru Systems Day" }
    });
    fireEvent.change(screen.getByLabelText(/event venue/i), {
      target: { value: "BIEC, Bengaluru" }
    });
    fireEvent.change(screen.getByLabelText(/category/i), { target: { value: "Conference" } });
    fireEvent.change(screen.getByLabelText(/date and time \(ist\)/i), {
      target: { value: "2027-06-01T18:30" }
    });
    fireEvent.change(screen.getByLabelText(/ticket price/i), { target: { value: "2500.00" } });
    fireEvent.change(screen.getByLabelText(/available seats/i), { target: { value: "200" } });

    // Backend 422 displays cleanly
    fireEvent.click(screen.getByRole("button", { name: /save event/i }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Event code has already been taken");

    // Retry submit succeeds and sends converted UTC time
    fireEvent.click(screen.getByRole("button", { name: /save event/i }));

    await waitFor(() => {
      expect(screen.getByRole("table")).toHaveTextContent("Bengaluru Systems Day");
    });

    expect(fetchSpy).toHaveBeenNthCalledWith(
      3,
      "/api/events",
      expect.objectContaining({
        method: "POST",
        body: JSON.stringify({
          event_code: "BLRTECH2027",
          name: "Bengaluru Systems Day",
          venue: "BIEC, Bengaluru",
          category: "Conference",
          date_time: "2027-06-01T13:00:00Z",
          ticket_price: "2500.00",
          seats_available: 200
        })
      })
    );
  });

  it("edits an event converting UTC to IST and back, and adds seats cleanly", async () => {
    const editedEvent: Event = { ...sampleEvents[0], venue: "Jamshed Bhabha Theatre, Mumbai" };
    const seatsAddedEvent: Event = { ...editedEvent, seats_available: 170 };

    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: sampleEvents }))
      .mockResolvedValueOnce(jsonResponse({ event: editedEvent }))
      .mockResolvedValueOnce(jsonResponse({ events: [editedEvent] }))
      .mockResolvedValueOnce(jsonResponse({ event: seatsAddedEvent }))
      .mockResolvedValueOnce(jsonResponse({ events: [seatsAddedEvent] }));

    render(<App />);
    const table = await screen.findByRole("table");

    fireEvent.click(within(table).getByRole("button", { name: /^edit$/i }));

    expect(screen.getByLabelText(/date and time \(ist\)/i)).toHaveValue("2027-05-15T18:30");
    fireEvent.change(screen.getByLabelText(/event venue/i), {
      target: { value: "Jamshed Bhabha Theatre, Mumbai" }
    });
    fireEvent.click(screen.getByRole("button", { name: /save changes/i }));

    await waitFor(() => {
      expect(screen.getByRole("table")).toHaveTextContent("Jamshed Bhabha Theatre, Mumbai");
    });
    expect(fetchSpy).toHaveBeenNthCalledWith(
      2,
      "/api/events/1",
      expect.objectContaining({ method: "PUT" })
    );

    fireEvent.click(within(screen.getByRole("table")).getByRole("button", { name: /add seats/i }));
    const dialog = await screen.findByRole("dialog");

    fireEvent.change(within(dialog).getByLabelText(/seats to add/i), { target: { value: "0" } });
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm add seats/i }));
    expect(within(dialog).getByRole("alert")).toHaveTextContent(/at least 1/i);

    fireEvent.change(within(dialog).getByLabelText(/seats to add/i), { target: { value: "50" } });
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm add seats/i }));

    await waitFor(() => {
      expect(screen.getByRole("table")).toHaveTextContent("170");
    });
    expect(fetchSpy).toHaveBeenNthCalledWith(
      4,
      "/api/events/1/add-seats",
      expect.objectContaining({ method: "POST", body: JSON.stringify({ seats: 50 }) })
    );
  });

  it("validates price/seats client-side and surfaces server 422 errors on edit and add-seats", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: sampleEvents }))
      .mockResolvedValueOnce(jsonResponse({ errors: ["Event code has already been taken"] }, 422))
      .mockResolvedValueOnce(
        jsonResponse({ errors: ["Seats available exceeds maximum allowed capacity"] }, 422)
      );

    render(<App />);
    const table = await screen.findByRole("table");

    fireEvent.click(within(table).getByRole("button", { name: /^edit$/i }));
    fireEvent.change(screen.getByLabelText(/ticket price/i), { target: { value: "-50" } });
    fireEvent.change(screen.getByLabelText(/available seats/i), { target: { value: "-1" } });
    fireEvent.click(screen.getByRole("button", { name: /save changes/i }));

    const clientAlert = screen.getByRole("alert");
    expect(clientAlert).toHaveTextContent(/ticket price/i);
    expect(clientAlert).toHaveTextContent(/available seats/i);
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    fireEvent.change(screen.getByLabelText(/ticket price/i), { target: { value: "1500.00" } });
    fireEvent.change(screen.getByLabelText(/available seats/i), { target: { value: "120" } });
    fireEvent.click(screen.getByRole("button", { name: /save changes/i }));

    expect(await screen.findByRole("alert")).toHaveTextContent("Event code has already been taken");
    fireEvent.click(screen.getByRole("button", { name: /^cancel$/i }));

    fireEvent.click(within(screen.getByRole("table")).getByRole("button", { name: /add seats/i }));
    const dialog = await screen.findByRole("dialog");
    fireEvent.change(within(dialog).getByLabelText(/seats to add/i), { target: { value: "10" } });
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm add seats/i }));

    expect(await within(dialog).findByRole("alert")).toHaveTextContent(
      "Seats available exceeds maximum allowed capacity"
    );
  });

  it("confirms event deletion, displays 422 dependency errors without removing the event, and deletes on 204", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: sampleEvents }))
      .mockResolvedValueOnce(
        jsonResponse({ errors: ["Cannot delete record because dependent bookings exist"] }, 422)
      )
      .mockResolvedValueOnce(new Response(null, { status: 204 }))
      .mockResolvedValueOnce(jsonResponse({ events: [] }));

    render(<App />);
    const table = await screen.findByRole("table");

    fireEvent.click(within(table).getByRole("button", { name: /^delete$/i }));
    const dialog = await screen.findByRole("dialog");
    expect(within(dialog).getByText(/MUMJAZZ2027/)).toBeInTheDocument();

    fireEvent.click(within(dialog).getByRole("button", { name: /keep event/i }));
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    // Confirm deletion -> 422 dependency rejection
    fireEvent.click(within(screen.getByRole("table")).getByRole("button", { name: /^delete$/i }));
    const deleteDialog = await screen.findByRole("dialog");
    fireEvent.click(within(deleteDialog).getByRole("button", { name: /confirm deletion/i }));

    expect(await within(deleteDialog).findByRole("alert")).toHaveTextContent(
      "Cannot delete record because dependent bookings exist"
    );
    expect(screen.getByRole("table")).toHaveTextContent("Evening Jazz Night");

    // Retry deletion -> 204 success
    fireEvent.click(within(deleteDialog).getByRole("button", { name: /confirm deletion/i }));

    await waitFor(() => {
      expect(screen.getByText(/no upcoming events/i)).toBeInTheDocument();
    });
    expect(screen.getByRole("status")).toHaveTextContent(/deleted/i);
  });
});
