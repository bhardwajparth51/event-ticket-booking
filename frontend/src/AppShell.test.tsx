import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import App from "./App";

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

describe("Application shell accessibility and routing", () => {
  beforeEach(() => {
    window.localStorage.clear();
    vi.restoreAllMocks();
  });

  it("provides a skip-to-main-content link and marks active primary navigation links with aria-current", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ bookings: [] }), {
        status: 200,
        headers: { "Content-Type": "application/json" }
      })
    );

    window.localStorage.setItem(
      "event_booking_session",
      JSON.stringify({
        token: createFakeJwt(3600),
        user: { id: 1, email: "user@example.com", role: "user" }
      })
    );
    window.history.pushState({}, "", "/bookings");

    render(<App />);

    const skipLink = screen.getByRole("link", { name: /skip to main content/i });
    expect(skipLink).toHaveAttribute("href", "#main-content");

    const main = screen.getByRole("main");
    expect(main).toHaveAttribute("id", "main-content");
    expect(main).toHaveAttribute("tabindex", "-1");

    expect(screen.getByRole("link", { name: "My bookings" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Events" })).not.toHaveAttribute("aria-current", "page");

    expect(await screen.findByText(/you have not booked any tickets yet/i)).toBeInTheDocument();
  });

  it("renders a readable not-found state with navigation home for unknown routes", () => {
    window.history.pushState({}, "", "/nonexistent-route");

    render(<App />);

    expect(screen.getByRole("heading", { name: /page not found/i })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /browse upcoming events/i })).toHaveAttribute("href", "/");
  });

  it("supports browser back and forward navigation across routes", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(JSON.stringify({ events: [] }), {
        status: 200,
        headers: { "Content-Type": "application/json" }
      })
    );

    window.history.pushState({}, "", "/");
    render(<App />);

    expect(await screen.findByRole("heading", { name: /upcoming events/i })).toBeInTheDocument();

    fireEvent.click(screen.getByRole("link", { name: /sign in/i }));
    expect(screen.getByRole("heading", { name: /sign in/i })).toBeInTheDocument();

    window.history.back();
    await waitFor(() => {
      expect(screen.getByRole("heading", { name: /upcoming events/i })).toBeInTheDocument();
    });

    window.history.forward();
    await waitFor(() => {
      expect(screen.getByRole("heading", { name: /sign in/i })).toBeInTheDocument();
    });
  });
});
