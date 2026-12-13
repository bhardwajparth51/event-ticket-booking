export type UserRole = "user" | "admin";

export interface User {
  id: number;
  email: string;
  role: UserRole;
}

export interface RegisterPayload {
  email: string;
  password: string;
  password_confirmation: string;
}

export interface RegisterResponse {
  user: User;
}

export interface LoginPayload {
  email: string;
  password: string;
}

export interface LoginResponse {
  token: string;
  user: User;
}

export interface Event {
  id: number;
  event_code: string;
  name: string;
  venue: string;
  category: string;
  date_time: string;
  ticket_price: string;
  seats_available: number;
}

export interface EventInput {
  event_code: string;
  name: string;
  venue: string;
  category: string;
  date_time: string;
  ticket_price: string;
  seats_available: number;
}

export interface EventSearchFilters {
  name?: string;
  venue?: string;
  category?: string;
  start_date?: string;
  end_date?: string;
  min_price?: string;
  max_price?: string;
}

export type BookingStatus = "confirmed" | "cancelled";

export interface Booking {
  id: number;
  event_id: number;
  event_name: string;
  tickets: number;
  ticket_price: string;
  total_price: string;
  booked_at: string;
  status: BookingStatus;
}

export interface BookingHistoryItem extends Booking {
  event_venue: string;
  event_category: string;
  event_date_time: string;
}

export interface BookEventPayload {
  tickets: number;
}

export interface AddSeatsPayload {
  seats: number;
}
