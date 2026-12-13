import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import App from "../App";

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

describe("Authentication, session persistence, and protected routes", () => {
  beforeEach(() => {
    window.localStorage.clear();
    window.history.pushState({}, "", "/");
    vi.restoreAllMocks();
  });

  it("validates registration input client-side, forbids role selection, and redirects to sign in on success", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(
        jsonResponse({ user: { id: 1, email: "alice@example.com", role: "user" } }, 201)
      );

    window.history.pushState({}, "", "/register");
    render(<App />);

    expect(screen.queryByLabelText(/role/i)).not.toBeInTheDocument();
    expect(screen.getByLabelText(/^password$/i)).toHaveAccessibleDescription(/at least 8 characters/i);

    fireEvent.change(screen.getByLabelText(/^email$/i), { target: { value: "alice@example.com" } });
    fireEvent.change(screen.getByLabelText(/^password$/i), { target: { value: "short" } });
    fireEvent.change(screen.getByLabelText(/confirm password/i), { target: { value: "different" } });
    fireEvent.click(screen.getByRole("button", { name: /create account/i }));

    expect(screen.getByRole("alert")).toHaveTextContent(/at least 8 characters/i);
    expect(fetchSpy).not.toHaveBeenCalled();

    fireEvent.change(screen.getByLabelText(/^password$/i), { target: { value: "password123" } });
    fireEvent.change(screen.getByLabelText(/confirm password/i), { target: { value: "password123" } });
    fireEvent.click(screen.getByRole("button", { name: /create account/i }));

    await waitFor(() => {
      expect(screen.getByRole("heading", { name: /sign in/i })).toBeInTheDocument();
    });

    expect(screen.getByRole("status")).toHaveTextContent(/account created.*sign in/i);
    expect(fetchSpy).toHaveBeenCalledTimes(1);
    expect(fetchSpy).toHaveBeenCalledWith(
      "/api/auth/register",
      expect.objectContaining({
        method: "POST",
        body: JSON.stringify({
          email: "alice@example.com",
          password: "password123",
          password_confirmation: "password123"
        })
      })
    );
    expect(window.localStorage.getItem("event_booking_session")).toBeNull();
  });

  it("displays sign-in errors on 401 and persists valid admin sessions", async () => {
    const adminToken = createFakeJwt(3600);

    vi.spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ error: "Invalid email or password" }, 401))
      .mockResolvedValueOnce(
        jsonResponse({
          token: adminToken,
          user: { id: 2, email: "admin@example.com", role: "admin" }
        })
      )
      .mockResolvedValueOnce(jsonResponse({ events: [] }));

    window.history.pushState({}, "", "/login");
    render(<App />);

    fireEvent.change(screen.getByLabelText(/^email$/i), { target: { value: "admin@example.com" } });
    fireEvent.change(screen.getByLabelText(/^password$/i), { target: { value: "wrongpass" } });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    expect(await screen.findByRole("alert")).toHaveTextContent("Invalid email or password");
    expect(window.localStorage.getItem("event_booking_session")).toBeNull();

    fireEvent.change(screen.getByLabelText(/^password$/i), { target: { value: "password123" } });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    await waitFor(() => {
      expect(screen.getByRole("link", { name: /admin events/i })).toBeInTheDocument();
    });
    expect(screen.queryByRole("link", { name: /sign in/i })).not.toBeInTheDocument();
    expect(window.localStorage.getItem("event_booking_session")).toContain(adminToken);
  });

  it("restores valid stored sessions across refreshes, discards expired tokens, and clears state on log out", async () => {
    const expiredToken = createFakeJwt(-60);
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: expiredToken,
        user: { id: 1, email: "stale@example.com", role: "user" }
      })
    );

    vi.spyOn(globalThis, "fetch").mockImplementation(() =>
      Promise.resolve(jsonResponse({ events: [] }))
    );

    const { unmount } = render(<App />);
    expect(await screen.findByText(/no upcoming events yet/i)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /my bookings/i })).not.toBeInTheDocument();
    expect(window.localStorage.getItem("event_booking_session")).toBeNull();
    unmount();

    const validToken = createFakeJwt(3600);
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: validToken,
        user: { id: 1, email: "alice@example.com", role: "user" }
      })
    );

    render(<App />);
    expect(await screen.findByText(/no upcoming events yet/i)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /my bookings/i })).toBeInTheDocument();
    expect(screen.getByText(/alice@example\.com/i)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /admin events/i })).not.toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: /log out/i }));
    expect(window.localStorage.getItem("event_booking_session")).toBeNull();
    expect(screen.queryByRole("link", { name: /my bookings/i })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: /sign in/i })).toBeInTheDocument();
  });

  it("redirects guests to sign in with intended destination and enforces role-based route access", async () => {
    const token = createFakeJwt(3600);
    vi.spyOn(globalThis, "fetch").mockImplementation((input) => {
      const url = typeof input === "string" ? input : input.toString();
      if (url === "/api/auth/login") {
        return Promise.resolve(
          jsonResponse({ token, user: { id: 1, email: "alice@example.com", role: "user" } })
        );
      }
      if (url === "/api/bookings/me") {
        return Promise.resolve(jsonResponse({ bookings: [] }));
      }
      return Promise.resolve(jsonResponse({ events: [] }));
    });

    window.history.pushState({}, "", "/bookings");
    const { unmount } = render(<App />);
    expect(screen.getByRole("heading", { name: /sign in/i })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText(/^email$/i), { target: { value: "alice@example.com" } });
    fireEvent.change(screen.getByLabelText(/^password$/i), { target: { value: "password123" } });
    fireEvent.click(screen.getByRole("button", { name: /sign in/i }));

    expect(await screen.findByRole("heading", { name: /my bookings/i })).toBeInTheDocument();
    unmount();

    window.history.pushState({}, "", "/admin/events");
    const { unmount: unmountUser } = render(<App />);
    expect(screen.getByRole("alert")).toHaveTextContent(/do not have permission/i);
    unmountUser();

    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: createFakeJwt(3600),
        user: { id: 2, email: "admin@example.com", role: "admin" }
      })
    );
    window.history.pushState({}, "", "/admin/events");
    render(<App />);
    expect(screen.getByRole("heading", { name: /admin events/i })).toBeInTheDocument();
  });

  it("clears the session and prompts sign in when a protected request receives 401", async () => {
    const token = createFakeJwt(3600);
    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token,
        user: { id: 1, email: "alice@example.com", role: "user" }
      })
    );

    vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(jsonResponse({ error: "Unauthorized" }, 401));

    window.history.pushState({}, "", "/bookings");
    render(<App />);

    await waitFor(() => {
      expect(screen.getByRole("heading", { name: /sign in/i })).toBeInTheDocument();
    });
    expect(window.localStorage.getItem("event_booking_session")).toBeNull();
    expect(screen.getByRole("alert")).toHaveTextContent(/session expired/i);
  });
});
