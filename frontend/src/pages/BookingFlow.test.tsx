import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import App from "../App";
import type { Event } from "../types/api";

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

const sampleEvent: Event = {
  id: 1,
  event_code: "MUMJAZZ2027",
  name: "Evening Jazz Night",
  venue: "NCPA, Mumbai",
  category: "Concert",
  date_time: "2027-05-15T13:00:00Z",
  ticket_price: "1500.50",
  seats_available: 10
};

describe("Booking flow and native booking dialog", () => {
  beforeEach(() => {
    window.localStorage.clear();
    window.history.pushState({}, "", "/");
    vi.restoreAllMocks();
  });

  it("redirects signed-out users to sign in when clicking Book tickets and resumes booking dialog after sign in", async () => {
    const token = createFakeJwt(3600);
    vi.spyOn(globalThis, "fetch").mockImplementation((input) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url === "/api/auth/login") {
        return Promise.resolve(
          jsonResponse({ token, user: { id: 1, email: "alice@example.com", role: "user" } })
        );
      }
      return Promise.resolve(jsonResponse({ events: [sampleEvent] }));
    });

    render(<App />);

    const bookBtn = await screen.findByRole("button", { name: /book tickets/i });
    expect(bookBtn).toBeEnabled();
    fireEvent.click(bookBtn);

    expect(screen.getByRole("heading", { name: /sign in/i })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText(/^email$/i), { target: { value: "alice@example.com" } });
    fireEvent.change(screen.getByLabelText(/^password$/i), { target: { value: "password123" } });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    const dialog = await screen.findByRole("dialog");
    expect(within(dialog).getByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();
  });

  it("validates quantities, previews decimal-safe estimated total, confirms server total, prevents double submit, and refreshes seats", async () => {
    const token = createFakeJwt(3600);
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token,
        user: { id: 1, email: "alice@example.com", role: "user" }
      })
    );

    let resolveBooking!: (res: Response) => void;
    const pendingBooking = new Promise<Response>((resolve) => {
      resolveBooking = resolve;
    });

    const updatedEvent: Event = { ...sampleEvent, seats_available: 7 };

    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: [sampleEvent] }))
      .mockImplementationOnce(() => pendingBooking)
      .mockResolvedValueOnce(jsonResponse({ events: [updatedEvent] }));

    render(<App />);

    fireEvent.click(await screen.findByRole("button", { name: /book tickets/i }));

    const dialog = await screen.findByRole("dialog");
    expect(within(dialog).getAllByText("₹1,500.50")).toHaveLength(2);
    expect(within(dialog).getByText(/estimated total/i)).toBeInTheDocument();
    expect(within(dialog).getByText(/estimate only/i)).toBeInTheDocument();

    const qtyInput = within(dialog).getByLabelText(/number of tickets/i);
    const decreaseBtn = within(dialog).getByRole("button", { name: /decrease tickets/i });
    const increaseBtn = within(dialog).getByRole("button", { name: /increase tickets/i });

    expect(decreaseBtn).toBeDisabled();
    expect(increaseBtn).toBeEnabled();

    fireEvent.click(increaseBtn);
    expect(qtyInput).toHaveValue(2);
    expect(within(dialog).getByText("₹3,001.00")).toBeInTheDocument();
    expect(decreaseBtn).toBeEnabled();

    fireEvent.click(decreaseBtn);
    expect(qtyInput).toHaveValue(1);
    expect(decreaseBtn).toBeDisabled();

    fireEvent.change(qtyInput, { target: { value: "0" } });
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm booking/i }));
    expect(within(dialog).getByRole("alert")).toHaveTextContent(/at least 1/i);
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    fireEvent.change(qtyInput, { target: { value: "11" } });
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm booking/i }));
    expect(within(dialog).getByRole("alert")).toHaveTextContent(/cannot exceed 10/i);
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    fireEvent.change(qtyInput, { target: { value: "3" } });
    expect(within(dialog).getByText("₹4,501.50")).toBeInTheDocument();

    const confirmBtn = within(dialog).getByRole("button", { name: /confirm booking/i });
    fireEvent.click(confirmBtn);
    fireEvent.submit(confirmBtn.closest("form")!);

    expect(within(dialog).getByRole("button", { name: /booking\.\.\./i })).toBeDisabled();
    expect(fetchSpy).toHaveBeenCalledTimes(2);
    expect(fetchSpy).toHaveBeenNthCalledWith(
      2,
      "/api/events/1/book",
      expect.objectContaining({
        method: "POST",
        body: JSON.stringify({ tickets: 3 })
      })
    );

    resolveBooking(
      jsonResponse(
        {
          booking: {
            id: 42,
            event_id: 1,
            event_name: "Evening Jazz Night",
            tickets: 3,
            ticket_price: "1500.50",
            total_price: "4501.50",
            booked_at: "2027-05-01T10:00:00Z",
            status: "confirmed"
          }
        },
        201
      )
    );

    expect(await within(dialog).findByText(/booking confirmed/i)).toBeInTheDocument();
    expect(within(dialog).getByText("₹4,501.50")).toBeInTheDocument();

    fireEvent.click(within(dialog).getByRole("button", { name: /done/i }));

    await waitFor(() => {
      const card = screen.getByRole("heading", { name: "Evening Jazz Night" }).closest("article");
      expect(within(card!).getByText("Only 7 left")).toBeInTheDocument();
    });
  });

  it("displays definite backend error messages cleanly without fake success", async () => {
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: createFakeJwt(3600),
        user: { id: 1, email: "alice@example.com", role: "user" }
      })
    );

    vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: [sampleEvent] }))
      .mockResolvedValueOnce(jsonResponse({ errors: ["Not enough seats available"] }, 422));

    render(<App />);

    fireEvent.click(await screen.findByRole("button", { name: /book tickets/i }));
    const dialog = await screen.findByRole("dialog");

    fireEvent.click(within(dialog).getByRole("button", { name: /confirm booking/i }));

    expect(await within(dialog).findByRole("alert")).toHaveTextContent("Not enough seats available");
    expect(within(dialog).queryByText(/booking confirmed/i)).not.toBeInTheDocument();
  });

  it("handles ambiguous network errors without retrying and instructs user to check My bookings", async () => {
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: createFakeJwt(3600),
        user: { id: 1, email: "alice@example.com", role: "user" }
      })
    );

    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: [sampleEvent] }))
      .mockRejectedValueOnce(new TypeError("Failed to fetch"));

    render(<App />);

    fireEvent.click(await screen.findByRole("button", { name: /book tickets/i }));
    const dialog = await screen.findByRole("dialog");

    fireEvent.click(within(dialog).getByRole("button", { name: /confirm booking/i }));

    const alert = await within(dialog).findByRole("alert");
    expect(alert).toHaveTextContent(/outcome is unknown|could not confirm/i);
    expect(alert).toHaveTextContent(/my bookings/i);
    expect(within(dialog).getByRole("link", { name: /my bookings/i })).toHaveAttribute("href", "/bookings");
    expect(fetchSpy).toHaveBeenCalledTimes(2);
  });

  it("closes booking dialog, redirects to login with session notice on 401, and resumes booking without auto-retrying after sign in", async () => {
    const expiredToken = createFakeJwt(3600);
    const freshToken = createFakeJwt(3600);
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: expiredToken,
        user: { id: 1, email: "alice@example.com", role: "user" }
      })
    );

    const fetchSpy = vi.spyOn(globalThis, "fetch").mockImplementation((input) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url === "/api/events/1/book") {
        return Promise.resolve(jsonResponse({ error: "Unauthorized" }, 401));
      }
      if (url === "/api/auth/login") {
        return Promise.resolve(
          jsonResponse({ token: freshToken, user: { id: 1, email: "alice@example.com", role: "user" } })
        );
      }
      return Promise.resolve(jsonResponse({ events: [sampleEvent] }));
    });

    render(<App />);

    fireEvent.click(await screen.findByRole("button", { name: /book tickets/i }));
    const dialog = await screen.findByRole("dialog");
    fireEvent.change(within(dialog).getByLabelText(/number of tickets/i), { target: { value: "2" } });
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm booking/i }));

    await waitFor(() => {
      expect(screen.getByRole("heading", { name: /sign in/i })).toBeInTheDocument();
    });

    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
    expect(screen.getByRole("alert")).toHaveTextContent(/session expired/i);
    expect(window.localStorage.getItem("event_booking_session")).toBeNull();

    fireEvent.change(screen.getByLabelText(/^email$/i), { target: { value: "alice@example.com" } });
    fireEvent.change(screen.getByLabelText(/^password$/i), { target: { value: "password123" } });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    const resumedDialog = await screen.findByRole("dialog");
    expect(within(resumedDialog).getByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();

    const bookingCalls = fetchSpy.mock.calls.filter(([input]) => {
      const url = typeof input === "string" ? input : input.toString();
      return url === "/api/events/1/book";
    });
    expect(bookingCalls).toHaveLength(1);
  });

  it("preserves server-confirmed booking receipt when background seat refresh fails", async () => {
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: createFakeJwt(3600),
        user: { id: 1, email: "alice@example.com", role: "user" }
      })
    );

    vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: [sampleEvent] }))
      .mockResolvedValueOnce(
        jsonResponse(
          {
            booking: {
              id: 77,
              event_id: 1,
              event_name: "Evening Jazz Night",
              tickets: 2,
              ticket_price: "1500.50",
              total_price: "3001.00",
              booked_at: "2027-05-01T10:00:00Z",
              status: "confirmed"
            }
          },
          201
        )
      )
      .mockResolvedValueOnce(jsonResponse({ error: "Temporary refresh error" }, 500));

    render(<App />);

    fireEvent.click(await screen.findByRole("button", { name: /book tickets/i }));
    const dialog = await screen.findByRole("dialog");
    fireEvent.click(within(dialog).getByRole("button", { name: /confirm booking/i }));

    expect(await within(dialog).findByRole("status")).toHaveTextContent(/booking confirmed/i);
    expect(within(dialog).getByText("₹3,001.00")).toBeInTheDocument();
  });
});
