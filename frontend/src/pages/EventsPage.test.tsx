import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import App from "../App";
import type { Event } from "../types/api";

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" }
  });
}

const sampleEvents: Event[] = [
  {
    id: 1,
    event_code: "MUMJAZZ2027",
    name: "Evening Jazz Night",
    venue: "NCPA Tata Theatre, Mumbai",
    category: "Concert",
    date_time: "2027-05-15T13:00:00Z", // 15 May 2027, 6:30 PM IST
    ticket_price: "1500.00",
    seats_available: 120
  },
  {
    id: 2,
    event_code: "DELTECH2027",
    name: "Systems Conf India",
    venue: "Pragati Maidan, New Delhi",
    category: "Conference",
    date_time: "2027-06-20T04:30:00Z", // 20 Jun 2027, 10:00 AM IST
    ticket_price: "150000.50",
    seats_available: 0
  },
  {
    id: 3,
    event_code: "BLRINDIE2027",
    name: "Indie Acoustic Session",
    venue: "Chowdiah Hall, Bengaluru",
    category: "Music",
    date_time: "2027-07-10T13:30:00Z", // 10 Jul 2027, 7:00 PM IST
    ticket_price: "800.00",
    seats_available: 4
  },
  {
    id: 4,
    event_code: "PAST2020",
    name: "Archive Showcase",
    venue: "Ravindra Bhavan, Panaji",
    category: "Theatre",
    date_time: "2020-01-10T12:00:00Z",
    ticket_price: "500.00",
    seats_available: 15
  }
];

describe("Events listing and search page", () => {
  beforeEach(() => {
    window.localStorage.clear();
    window.history.pushState({}, "", "/");
    vi.restoreAllMocks();
  });

  it("shows accessible loading state without flashing empty state, then renders cards in IST and INR", async () => {
    let resolveFetch!: (res: Response) => void;
    const pendingFetch = new Promise<Response>((resolve) => {
      resolveFetch = resolve;
    });

    vi.spyOn(globalThis, "fetch").mockReturnValueOnce(pendingFetch);

    render(<App />);

    expect(screen.getByRole("status")).toHaveTextContent(/loading upcoming events/i);
    expect(screen.queryByText(/no upcoming events/i)).not.toBeInTheDocument();

    resolveFetch(jsonResponse({ events: sampleEvents }));

    expect(await screen.findByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();

    const jazzCard = screen.getByRole("heading", { name: "Evening Jazz Night" }).closest("article");
    expect(jazzCard).not.toBeNull();
    expect(within(jazzCard!).getByText("MUMJAZZ2027")).toBeInTheDocument();
    expect(within(jazzCard!).getByText(/NCPA Tata Theatre, Mumbai/)).toBeInTheDocument();
    expect(within(jazzCard!).getByText("Concert")).toBeInTheDocument();
    expect(within(jazzCard!).getByText(/15 May 2027/)).toBeInTheDocument();
    expect(within(jazzCard!).getByText(/6:30 PM IST/i)).toBeInTheDocument();
    expect(within(jazzCard!).getByText("₹1,500.00")).toBeInTheDocument();
    expect(within(jazzCard!).getByText("120")).toBeInTheDocument();

    const techCard = screen.getByRole("heading", { name: "Systems Conf India" }).closest("article");
    expect(techCard).not.toBeNull();
    expect(within(techCard!).getByText("DELTECH2027")).toBeInTheDocument();
    expect(within(techCard!).getByText("₹1,50,000.50")).toBeInTheDocument();
    expect(within(techCard!).getByText("Sold out")).toBeInTheDocument();
    expect(within(techCard!).queryByRole("button")).not.toBeInTheDocument();

    const indieCard = screen.getByRole("heading", { name: "Indie Acoustic Session" }).closest("article");
    expect(indieCard).not.toBeNull();
    expect(within(indieCard!).getByText("Only 4 left")).toBeInTheDocument();
    expect(within(indieCard!).getByRole("button", { name: /book tickets/i })).toBeEnabled();

    const pastCard = screen.getByRole("heading", { name: "Archive Showcase" }).closest("article");
    expect(pastCard).not.toBeNull();
    expect(within(pastCard!).getByText("Event started")).toBeInTheDocument();
    expect(within(pastCard!).queryByRole("button")).not.toBeInTheDocument();
  });

  it("derives category options from unfiltered events, collapses More filters until needed, keeps dates empty by default, and clears filters", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ events: sampleEvents }))
      .mockResolvedValueOnce(jsonResponse({ events: [sampleEvents[0]] }))
      .mockResolvedValueOnce(jsonResponse({ events: sampleEvents }));

    render(<App />);

    expect(await screen.findByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();

    const moreFiltersSummary = screen.getByText(/more filters/i);
    const detailsEl = moreFiltersSummary.closest("details");
    expect(detailsEl).not.toBeNull();
    expect(detailsEl!.open).toBe(false);

    const fromDateInput = screen.getByLabelText(/from date/i);
    const toDateInput = screen.getByLabelText(/to date/i);
    expect(fromDateInput).toHaveValue("");
    expect(toDateInput).toHaveValue("");

    const categorySelect = screen.getByLabelText(/^category$/i);
    expect(within(categorySelect).getByRole("option", { name: "Concert" })).toBeInTheDocument();
    expect(within(categorySelect).getByRole("option", { name: "Conference" })).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText(/event name/i), { target: { value: "jazz" } });
    fireEvent.change(screen.getByLabelText(/event venue/i), { target: { value: "mumbai" } });
    fireEvent.change(categorySelect, { target: { value: "Concert" } });
    fireEvent.change(fromDateInput, { target: { value: "2027-05-01" } });
    fireEvent.change(toDateInput, { target: { value: "2027-05-31" } });
    fireEvent.change(screen.getByLabelText(/min price/i), { target: { value: "500" } });
    fireEvent.change(screen.getByLabelText(/max price/i), { target: { value: "2000" } });

    expect(detailsEl!.open).toBe(true);
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    fireEvent.click(screen.getByRole("button", { name: /^search$/i }));

    await waitFor(() => {
      expect(screen.queryByRole("heading", { name: "Systems Conf India" })).not.toBeInTheDocument();
    });

    expect(fetchSpy).toHaveBeenNthCalledWith(
      2,
      "/api/events/search?name=jazz&venue=mumbai&category=Concert&start_date=2027-05-01&end_date=2027-05-31&min_price=500&max_price=2000",
      expect.objectContaining({ method: "GET" })
    );

    // Submitting identical unchanged filters again should not trigger a duplicate request
    fireEvent.click(screen.getByRole("button", { name: /^search$/i }));
    expect(fetchSpy).toHaveBeenCalledTimes(2);

    fireEvent.click(screen.getByRole("button", { name: /clear filters/i }));

    await waitFor(() => {
      expect(screen.getByRole("heading", { name: "Systems Conf India" })).toBeInTheDocument();
    });
    expect(screen.getByLabelText(/event name/i)).toHaveValue("");
    expect(screen.getByLabelText(/from date/i)).toHaveValue("");
    expect(screen.getByLabelText(/to date/i)).toHaveValue("");
    expect(fetchSpy).toHaveBeenNthCalledWith(3, "/api/events", expect.objectContaining({ method: "GET" }));
  });

  it("validates invalid date and price ranges client-side without calling search API and keeps More filters open", async () => {
    const fetchSpy = vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(jsonResponse({ events: sampleEvents }));

    render(<App />);
    expect(await screen.findByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();

    const detailsEl = screen.getByText(/more filters/i).closest("details")!;
    fireEvent.change(screen.getByLabelText(/from date/i), { target: { value: "2027-06-01" } });
    fireEvent.change(screen.getByLabelText(/to date/i), { target: { value: "2027-05-01" } });
    fireEvent.click(screen.getByRole("button", { name: /^search$/i }));

    expect(screen.getByRole("alert")).toHaveTextContent(/start date cannot be after end date/i);
    expect(detailsEl.open).toBe(true);
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    fireEvent.change(screen.getByLabelText(/from date/i), { target: { value: "" } });
    fireEvent.change(screen.getByLabelText(/to date/i), { target: { value: "" } });
    fireEvent.change(screen.getByLabelText(/min price/i), { target: { value: "3000" } });
    fireEvent.change(screen.getByLabelText(/max price/i), { target: { value: "1000" } });
    fireEvent.click(screen.getByRole("button", { name: /^search$/i }));

    expect(screen.getByRole("alert")).toHaveTextContent(/minimum price cannot exceed maximum price/i);
    expect(detailsEl.open).toBe(true);
    expect(fetchSpy).toHaveBeenCalledTimes(1);
  });

  it("renders empty state when no upcoming events exist", async () => {
    vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(jsonResponse({ events: [] }));

    render(<App />);
    expect(await screen.findByText("No upcoming events yet. Check back soon.")).toBeInTheDocument();
  });

  it("shows empty search message with a single clear button without losing prior events on search error, and supports initial retry", async () => {
    const fetchSpy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValueOnce(jsonResponse({ error: "Database unavailable" }, 500))
      .mockResolvedValueOnce(jsonResponse({ events: sampleEvents }))
      .mockResolvedValueOnce(jsonResponse({ errors: ["Invalid date format"] }, 422))
      .mockResolvedValueOnce(jsonResponse({ events: [] }));

    render(<App />);

    expect(await screen.findByRole("alert")).toHaveTextContent(/database unavailable/i);
    fireEvent.click(screen.getByRole("button", { name: /try again/i }));

    expect(await screen.findByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();
    expect(fetchSpy).toHaveBeenCalledTimes(2);

    // Search failure preserves existing events rather than clearing the grid
    fireEvent.change(screen.getByLabelText(/event name/i), { target: { value: "nonexistent" } });
    fireEvent.click(screen.getByRole("button", { name: /^search$/i }));

    expect(await screen.findByRole("alert")).toHaveTextContent(/invalid date format/i);
    expect(screen.getByRole("heading", { name: "Evening Jazz Night" })).toBeInTheDocument();

    // Successful empty search shows clear-filters empty state with only one Clear filters button on page
    fireEvent.change(screen.getByLabelText(/event name/i), { target: { value: "opera" } });
    fireEvent.click(screen.getByRole("button", { name: /^search$/i }));

    expect(await screen.findByText("No events match your filters")).toBeInTheDocument();
    expect(screen.getAllByRole("button", { name: /clear filters/i })).toHaveLength(1);
  });
});
