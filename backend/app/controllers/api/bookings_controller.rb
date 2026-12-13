module Api
  class BookingsController < ApplicationController
    before_action :authenticate_user!

    def me
      bookings = current_user.bookings.includes(:event).order(booked_at: :desc, id: :desc)
      render json: { bookings: bookings.map { |booking| booking_history_response(booking) } }, status: :ok
    end

    def create
      tickets = params[:tickets]
      unless tickets.is_a?(Integer) && tickets.positive?
        return render json: { errors: [ "Tickets must be an integer greater than or equal to 1" ] },
                      status: :unprocessable_content
      end

      result = BookEvent.call(user: current_user, event_id: params[:id], tickets: tickets)
      render_booking_result(result)
    end

    def cancel
      result = CancelBooking.call(user: current_user, booking_id: params[:id])
      render_booking_result(result)
    end

    private

    def render_booking_result(result)
      if result.booking
        render json: { booking: booking_response(result.booking) }, status: result.status
      elsif result.status == :not_found
        render json: { error: result.errors.first }, status: :not_found
      else
        render json: { errors: result.errors }, status: result.status
      end
    end

    def booking_response(booking)
      {
        id: booking.id,
        event_id: booking.event_id,
        event_name: booking.event.name,
        tickets: booking.tickets,
        ticket_price: format_decimal(booking.ticket_price),
        total_price: format_decimal(booking.total_price),
        booked_at: booking.booked_at.utc.iso8601,
        status: booking.status
      }
    end

    def format_decimal(amount)
      whole, fraction = amount.to_d.round(2).to_s("F").split(".", 2)
      "#{whole}.#{fraction.ljust(2, '0')}"
    end

    def booking_history_response(booking)
      booking_response(booking).merge(
        event_venue: booking.event.venue,
        event_category: booking.event.category,
        event_date_time: booking.event.date_time.utc.iso8601
      )
    end
  end
end
