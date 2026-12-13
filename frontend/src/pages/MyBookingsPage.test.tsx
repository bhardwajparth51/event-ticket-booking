import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import App from "../App";
import type { BookingHistoryItem } from "../types/api";

function createFakeJwt(expOffsetSeconds: number): string {
  const header = btoa(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const payload = btoa(
    JSON.stringify({
      sub: 1,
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

function seedSession() {
  window.localStorage.setItem(
    "event_booking_session",
    JSON.stringify({
      token: createFakeJwt(3600),
      user: { id: 1, email: "alice@example.com", role: "user" }
    })
  );
}

const sampleBookings: BookingHistoryItem[] = [
  {
    id: 101,
    event_id: 1,
    event_name: "Evening Jazz Night",
    event_venue: "NCPA, Mumbai",
    event_category: "Concert",
    event_date_time: "2027-05-15T13:00:00Z", // Future, confirmed -> cancellable
    tickets: 2,
    ticket_price: "1500.50",
    total_price: "3001.00",
    booked_at: "2026-12-13T06:30:00Z", // 13 Dec 2026, 12:00 PM IST
    status: "confirmed"
  },
  {
    id: 102,
    event_id: 2,
    event_name: "Past Indie Gig",
    event_venue: "Indiranagar Club, Bengaluru",
    event_category: "Music",
    event_date_time: "2025-01-10T13:00:00Z", // Past event, confirmed -> NOT cancellable
    tickets: 1,
    ticket_price: "750.00",
    total_price: "750.00",
    booked_at: "2025-01-01T10:00:00Z",
    status: "confirmed"
  },
  {
    id: 103,
    event_id: 3,
    event_name: "Systems Conf India",
    event_venue: "Pragati Maidan, New Delhi",
    event_category: "Conference",
    event_date_time: "2027-06-20T04:30:00Z", // Cancelled -> NOT cancellable
    tickets: 3,
    ticket_price: "2000.00",
    total_price: "6000.00",
    booked_at: "2026-12-12T10:00:00Z",
    status: "cancelled"
  }
];

describe("My bookings and cancellation page", () => {
  beforeEach(() => {
    window.localStorage.clear();
    seedSession();
    window.history.pushState({}, "", "/bookings");
    vi.restoreAllMocks();
  });

  it("shows loading state without empty flash and renders confirmed, started, and cancelled bookings accurately", async () => {
    let resolveFetch!: (res: Response) => void;
    const pendingFetch = new Promise<Response>((resolve) => {
      resolveFetch = resolve;
    });

    vi.spyOn(globalThis, "fetch").mockReturnValueOnce(pendingFetch);

    render(<App />);

    expect(screen.getByRole("status")).toHaveTextContent(/loading your bookings/i);
    expect(screen.queryByText(/have not booked any tickets/i)).not.toBeInTheDocument();

    resolveFetch(jsonResponse({ bookings: sampleBookings }));

    expect(await screen.findByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();

    const futureCard = screen.getByRole("heading", { name: "Evening Jazz Night" }).closest("article")!;
    expect(within(futureCard).getByText(/NCPA, Mumbai/)).toBeInTheDocument();
    expect(within(futureCard).getByText(/15 May 2027/)).toBeInTheDocument();
    expect(within(futureCard).getByText("₹3,001.00")).toBeInTheDocument();
    expect(within(futureCard).getByText("Confirmed")).toBeInTheDocument();
    expect(within(futureCard).getByRole("button", { name: /cancel booking/i })).toBeEnabled();

    const pastCard = screen.getByRole("heading", { name: "Past Indie Gig" }).closest("article")!;
    expect(within(pastCard).getByText("Confirmed")).toBeInTheDocument();
    expect(within(pastCard).queryByRole("button", { name: /cancel booking/i })).not.toBeInTheDocument();
    expect(within(pastCard).getByText(/event already started/i)).toBeInTheDocument();

    const cancelledCard = screen.getByRole("heading", { name: "Systems Conf India" }).closest("article")!;
    expect(within(cancelledCard).getByText("Cancelled")).toBeInTheDocument();
    expect(within(cancelledCard).queryByRole("button", { name: /cancel booking/i })).not.toBeInTheDocument();
  });

  it("renders empty bookings state with link to browse upcoming events", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(jsonResponse({ bookings: [] }));

    render(<App />);

    expect(await screen.findByText(/have not booked any tickets/i)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /browse upcoming events/i })).toHaveAttribute("href", "/");
  });

  it("asks for confirmation, cancels booking cleanly, refreshes bookings, and keeps booking if aborted", async () => {
    let resolveCancel!: (res: Response) => void;
    const pendingCancel = new Promise<Response>((resolve) => {
      resolveCancel = resolve;
    });

    const refreshedBookings: BookingHistoryItem[] = [
      { ...sampleBookings[0], status: "cancelled" },
      sampleBookings[1],
      sampleBookings[2]
    ];

    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ bookings: sampleBookings }))
      .mockImplementationOnce(() => pendingCancel)
      .mockResolvedValueOnce(jsonResponse({ bookings: refreshedBookings }));

    render(<App />);

    const futureCard = (await screen.findByRole("heading", { name: "Evening Jazz Night" })).closest("article")!;
    fireEvent.click(within(futureCard).getByRole("button", { name: /cancel booking/i }));

    // Dismissing confirmation makes no API call
    const dialog = await screen.findByRole("dialog");
    expect(within(dialog).getByText(/Evening Jazz Night/)).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole("button", { name: /keep booking/i }));
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    // Re-open and confirm cancellation
    fireEvent.click(within(futureCard).getByRole("button", { name: /cancel booking/i }));
    const confirmDialog = await screen.findByRole("dialog");
    fireEvent.click(within(confirmDialog).getByRole("button", { name: /confirm cancellation/i }));

    expect(within(confirmDialog).getByRole("button", { name: /cancelling/i })).toBeDisabled();
    expect(fetchSpy).toHaveBeenNthCalledWith(
      2,
      "/api/bookings/101/cancel",
      expect.objectContaining({ method: "POST" })
    );

    resolveCancel(
      jsonResponse({
        booking: {
          id: 101,
          event_id: 1,
          event_name: "Evening Jazz Night",
          tickets: 2,
          ticket_price: "1500.50",
          total_price: "3001.00",
          booked_at: "2026-12-13T06:30:00Z",
          status: "cancelled"
        }
      })
    );

    expect(await screen.findByRole("status")).toHaveTextContent(/booking #101.*cancelled/i);

    await waitFor(() => {
      const updatedCard = screen.getByRole("heading", { name: "Evening Jazz Night" }).closest("article")!;
      expect(within(updatedCard).getByText("Cancelled")).toBeInTheDocument();
      expect(within(updatedCard).queryByRole("button", { name: /cancel booking/i })).not.toBeInTheDocument();
    });
  });

  it("handles initial load retry and cancellation errors without pretending cancellation succeeded", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ error: "Server unavailable" }, 500))
      .mockResolvedValueOnce(jsonResponse({ bookings: [sampleBookings[0]] }))
      .mockResolvedValueOnce(
        jsonResponse({ errors: ["Past or started events cannot be cancelled"] }, 422)
      );

    render(<App />);

    expect(await screen.findByRole("alert")).toHaveTextContent("Server unavailable");
    fireEvent.click(screen.getByRole("button", { name: /try again/i }));

    const card = (await screen.findByRole("heading", { name: "Evening Jazz Night" })).closest("article")!;
    expect(fetchSpy).toHaveBeenCalledTimes(2);

    fireEvent.click(within(card).getByRole("button", { name: /cancel booking/i }));
    const dialog = await screen.findByRole("dialog");
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm cancellation/i }));

    expect(await within(dialog).findByRole("alert")).toHaveTextContent(
      "Past or started events cannot be cancelled"
    );
    expect(within(card).getByText("Confirmed")).toBeInTheDocument();
  });

  it("preserves cancelled state and notice when post-cancellation booking refresh fails", async () => {
    vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ bookings: [sampleBookings[0]] }))
      .mockResolvedValueOnce(
        jsonResponse({
          booking: {
            id: 101,
            event_id: 1,
            event_name: "Evening Jazz Night",
            tickets: 2,
            ticket_price: "1500.50",
            total_price: "3001.00",
            booked_at: "2026-12-13T06:30:00Z",
            status: "cancelled"
          }
        })
      )
      .mockResolvedValueOnce(jsonResponse({ error: "Temporary refresh error" }, 500));

    render(<App />);

    const card = (await screen.findByRole("heading", { name: "Evening Jazz Night" })).closest("article")!;
    fireEvent.click(within(card).getByRole("button", { name: /cancel booking/i }));
    const dialog = await screen.findByRole("dialog");
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm cancellation/i }));

    expect(await screen.findByRole("status")).toHaveTextContent(/booking #101.*cancelled/i);
    const updatedCard = screen.getByRole("heading", { name: "Evening Jazz Night" }).closest("article")!;
    expect(within(updatedCard).getByText("Cancelled")).toBeInTheDocument();
    expect(within(updatedCard).queryByRole("button", { name: /cancel booking/i })).not.toBeInTheDocument();
  });
});
