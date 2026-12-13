import type {
  AddSeatsPayload,
  BookEventPayload,
  Booking,
  BookingHistoryItem,
  Event,
  EventInput,
  EventSearchFilters,
  LoginPayload,
  LoginResponse,
  RegisterPayload,
  RegisterResponse,
  User
} from "../types/api";

export class ApiError extends Error {
  readonly status: number;
  readonly messages: string[];

  constructor(status: number, messages: string[]) {
    super(messages.join("; "));
    this.name = "ApiError";
    this.status = status;
    this.messages = messages;
  }
}

export function getApiErrorMessages(err: unknown, fallback: string): string[] {
  if (err instanceof ApiError && err.messages.length > 0) {
    return err.messages;
  }
  return [fallback];
}

export interface ApiClientOptions {
  baseUrl?: string;
  getToken?: () => string | null;
  onUnauthorized?: () => void;
  fetchFn?: typeof fetch;
}

interface RequestOptions {
  method: "GET" | "POST" | "PUT" | "DELETE";
  path: string;
  body?: unknown;
  auth?: boolean;
}

function normalizeBaseUrl(rawUrl: string | undefined): string {
  return (rawUrl ?? "").replace(/\/+$/, "");
}

function buildSearchQuery(filters: EventSearchFilters): string {
  const params = new URLSearchParams();

  for (const [key, value] of Object.entries(filters)) {
    if (typeof value === "string" && value.trim() !== "") {
      params.set(key, value);
    }
  }

  const encoded = params.toString();
  return encoded ? `?${encoded}` : "";
}

async function parseErrorMessages(response: Response): Promise<string[]> {
  try {
    const payload = (await response.json()) as { error?: unknown; errors?: unknown };
    if (Array.isArray(payload.errors)) {
      const items = payload.errors.filter((item): item is string => typeof item === "string");
      if (items.length > 0) return items;
    }
    if (typeof payload.error === "string" && payload.error.length > 0) {
      return [payload.error];
    }
  } catch {
    // Non-JSON error bodies fall back to status text below.
  }

  return [response.statusText || "Request failed"];
}

export function createApiClient(options: ApiClientOptions = {}) {
  const baseUrl = normalizeBaseUrl(options.baseUrl ?? import.meta.env.VITE_API_BASE_URL);
  const fetchFn = options.fetchFn ?? fetch;

  async function request<T>({ method, path, body, auth = false }: RequestOptions): Promise<T> {
    const headers: Record<string, string> = { Accept: "application/json" };

    if (body !== undefined) {
      headers["Content-Type"] = "application/json";
    }

    if (auth) {
      const token = options.getToken?.();
      if (token) {
        headers.Authorization = `Bearer ${token}`;
      }
    }

    let response: Response;
    try {
      response = await fetchFn(`${baseUrl}${path}`, {
        method,
        headers,
        body: body !== undefined ? JSON.stringify(body) : undefined
      });
    } catch {
      throw new ApiError(0, ["Unable to connect to the server. Please try again."]);
    }

    if (!response.ok) {
      if (response.status === 401 && auth) {
        options.onUnauthorized?.();
      }
      const messages = await parseErrorMessages(response);
      throw new ApiError(response.status, messages);
    }

    if (response.status === 204) {
      return undefined as T;
    }

    return (await response.json()) as T;
  }

  return {
    register: (payload: RegisterPayload) =>
      request<RegisterResponse>({ method: "POST", path: "/api/auth/register", body: payload }).then(
        (data): User => data.user
      ),

    login: (payload: LoginPayload) =>
      request<LoginResponse>({ method: "POST", path: "/api/auth/login", body: payload }),

    fetchEvents: () =>
      request<{ events: Event[] }>({ method: "GET", path: "/api/events" }).then((data) => data.events),

    searchEvents: (filters: EventSearchFilters) =>
      request<{ events: Event[] }>({
        method: "GET",
        path: `/api/events/search${buildSearchQuery(filters)}`
      }).then((data) => data.events),

    createEvent: (payload: EventInput) =>
      request<{ event: Event }>({
        method: "POST",
        path: "/api/events",
        body: payload,
        auth: true
      }).then((data) => data.event),

    updateEvent: (eventId: number, payload: Partial<EventInput>) =>
      request<{ event: Event }>({
        method: "PUT",
        path: `/api/events/${eventId}`,
        body: payload,
        auth: true
      }).then((data) => data.event),

    deleteEvent: (eventId: number) =>
      request<void>({
        method: "DELETE",
        path: `/api/events/${eventId}`,
        auth: true
      }),

    addSeats: (eventId: number, payload: AddSeatsPayload) =>
      request<{ event: Event }>({
        method: "POST",
        path: `/api/events/${eventId}/add-seats`,
        body: payload,
        auth: true
      }).then((data) => data.event),

    bookEvent: (eventId: number, payload: BookEventPayload) =>
      request<{ booking: Booking }>({
        method: "POST",
        path: `/api/events/${eventId}/book`,
        body: payload,
        auth: true
      }).then((data) => data.booking),

    fetchMyBookings: () =>
      request<{ bookings: BookingHistoryItem[] }>({
        method: "GET",
        path: "/api/bookings/me",
        auth: true
      }).then((data) => data.bookings),

    cancelBooking: (bookingId: number) =>
      request<{ booking: Booking }>({
        method: "POST",
        path: `/api/bookings/${bookingId}/cancel`,
        auth: true
      }).then((data) => data.booking)
  };
}
