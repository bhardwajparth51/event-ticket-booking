class CancelBooking
  Result = Data.define(:booking, :errors, :status)

  def self.call(user:, booking_id:)
    new(user: user, booking_id: booking_id).call
  end

  def initialize(user:, booking_id:)
    @user = user
    @booking_id = booking_id
  end

  def call
    result = nil

    Booking.transaction do
      booking = Booking.lock.find_by!(id: @booking_id, user_id: @user.id)
      result = cancel_under_lock(booking)
      raise ActiveRecord::Rollback unless result.booking
    end

    result
  rescue ActiveRecord::RecordNotFound
    Result.new(booking: nil, errors: [ "Booking not found" ], status: :not_found)
  rescue ActiveRecord::RecordInvalid => e
    Result.new(booking: nil, errors: e.record.errors.full_messages, status: :unprocessable_content)
  end

  private

  def cancel_under_lock(booking)
    unless booking.confirmed?
      return Result.new(booking: nil, errors: [ "Booking is already cancelled" ], status: :unprocessable_content)
    end

    event = Event.lock.find(booking.event_id)

    if event.date_time <= Time.current
      return Result.new(booking: nil, errors: [ "Past or started events cannot be cancelled" ], status: :unprocessable_content)
    end

    new_seats = event.seats_available + booking.tickets
    if new_seats > Event::MAX_SEATS
      return Result.new(booking: nil, errors: [ "Seats available exceeds maximum allowed capacity" ], status: :unprocessable_content)
    end

    booking.update!(status: :cancelled)
    event.update!(seats_available: new_seats)

    Result.new(booking: booking, errors: [], status: :ok)
  end
end
