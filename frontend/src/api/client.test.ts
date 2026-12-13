import { describe, expect, it, vi, beforeEach } from "vitest";
import { ApiError, createApiClient } from "./client";

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" }
  });
}

describe("createApiClient", () => {
  beforeEach(() => {
    vi.restoreAllMocks();
  });

  it("fetches upcoming events from /api/events and builds clean search query params", async () => {
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(
        jsonResponse({
          events: [
            {
              id: 1,
              event_code: "TECH2027",
              name: "Tech Summit",
              venue: "Bengaluru",
              category: "Conference",
              date_time: "2027-05-15T10:00:00Z",
              ticket_price: "1500.00",
              seats_available: 100
            }
          ]
        })
      )
      .mockResolvedValueOnce(jsonResponse({ events: [] }));

    const api = createApiClient({ fetchFn: fetchMock });
    const events = await api.fetchEvents();

    expect(events).toHaveLength(1);
    expect(events[0].ticket_price).toBe("1500.00");
    expect(fetchMock).toHaveBeenNthCalledWith(1, "/api/events", {
      method: "GET",
      headers: { Accept: "application/json" },
      body: undefined
    });

    await api.searchEvents({ name: "tech", venue: "", category: "Conference", min_price: "100" });
    expect(fetchMock).toHaveBeenNthCalledWith(
      2,
      "/api/events/search?name=tech&category=Conference&min_price=100",
      {
        method: "GET",
        headers: { Accept: "application/json" },
        body: undefined
      }
    );
  });

  it("sends bearer tokens for protected requests and handles 204 No Content on event deletion", async () => {
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(
        jsonResponse(
          {
            booking: {
              id: 5,
              event_id: 1,
              event_name: "Tech Summit",
              tickets: 2,
              ticket_price: "1500.00",
              total_price: "3000.00",
              booked_at: "2027-01-01T10:00:00Z",
              status: "confirmed"
            }
          },
          201
        )
      )
      .mockResolvedValueOnce(new Response(null, { status: 204 }));

    const api = createApiClient({
      baseUrl: "http://localhost:3000",
      getToken: () => "jwt-token-123",
      fetchFn: fetchMock
    });

    const booking = await api.bookEvent(1, { tickets: 2 });
    expect(booking.total_price).toBe("3000.00");
    expect(fetchMock).toHaveBeenNthCalledWith(1, "http://localhost:3000/api/events/1/book", {
      method: "POST",
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        Authorization: "Bearer jwt-token-123"
      },
      body: JSON.stringify({ tickets: 2 })
    });

    await expect(api.deleteEvent(1)).resolves.toBeUndefined();
    expect(fetchMock).toHaveBeenNthCalledWith(2, "http://localhost:3000/api/events/1", {
      method: "DELETE",
      headers: {
        Accept: "application/json",
        Authorization: "Bearer jwt-token-123"
      },
      body: undefined
    });
  });

  it("normalizes { error } and { errors } JSON error responses and triggers onUnauthorized on 401", async () => {
    const onUnauthorized = vi.fn();
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(jsonResponse({ errors: ["Email has already been taken", "Password is too short"] }, 422))
      .mockResolvedValueOnce(jsonResponse({ error: "Unauthorized" }, 401));

    const api = createApiClient({
      getToken: () => "expired-token",
      onUnauthorized,
      fetchFn: fetchMock
    });

    await expect(
      api.register({ email: "a@b.com", password: "short", password_confirmation: "short" })
    ).rejects.toMatchObject({
      name: "ApiError",
      status: 422,
      messages: ["Email has already been taken", "Password is too short"],
      message: "Email has already been taken; Password is too short"
    });
    expect(onUnauthorized).not.toHaveBeenCalled();

    try {
      await api.fetchMyBookings();
      throw new Error("Expected fetchMyBookings to fail");
    } catch (err) {
      expect(err).toBeInstanceOf(ApiError);
      const apiErr = err as ApiError;
      expect(apiErr.status).toBe(401);
      expect(apiErr.messages).toEqual(["Unauthorized"]);
    }
    expect(onUnauthorized).toHaveBeenCalledTimes(1);
  });

  it("wraps network failures in a user-safe ApiError", async () => {
    const fetchMock = vi.fn<typeof fetch>().mockRejectedValueOnce(new TypeError("Failed to fetch"));
    const api = createApiClient({ fetchFn: fetchMock });

    await expect(api.fetchEvents()).rejects.toMatchObject({
      name: "ApiError",
      status: 0,
      message: "Unable to connect to the server. Please try again."
    });
  });

  it("does not trigger onUnauthorized when unauthenticated login receives 401", async () => {
    const onUnauthorized = vi.fn();
    const fetchMock = vi
      .fn<typeof fetch>()
      .mockResolvedValueOnce(jsonResponse({ error: "Invalid email or password" }, 401));

    const api = createApiClient({ onUnauthorized, fetchFn: fetchMock });

    await expect(
      api.login({ email: "alice@example.com", password: "wrongpassword" })
    ).rejects.toMatchObject({
      name: "ApiError",
      status: 401,
      messages: ["Invalid email or password"]
    });
    expect(onUnauthorized).not.toHaveBeenCalled();
  });
});
