module Api
  class BookingsController < ApplicationController
    before_action :authenticate_user!

    def create
      tickets = params[:tickets]
      unless tickets.is_a?(Integer) && tickets.positive?
        return render json: { errors: [ "Tickets must be an integer greater than or equal to 1" ] },
                      status: :unprocessable_content
      end

      result = BookEvent.call(user: current_user, event_id: params[:id], tickets: tickets)

      if result.booking
        render json: { booking: booking_response(result.booking) }, status: result.status
      elsif result.status == :not_found
        render json: { error: result.errors.first }, status: :not_found
      else
        render json: { errors: result.errors }, status: result.status
      end
    end

    private

    def booking_response(booking)
      {
        id: booking.id,
        event_id: booking.event_id,
        event_name: booking.event.name,
        tickets: booking.tickets,
        ticket_price: format("%.2f", booking.ticket_price),
        total_price: format("%.2f", booking.total_price),
        booked_at: booking.booked_at.utc.iso8601,
        status: booking.status
      }
    end
  end
end
