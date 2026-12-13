class BookEvent
  Result = Data.define(:booking, :errors, :status)

  def self.call(user:, event_id:, tickets:)
    new(user: user, event_id: event_id, tickets: tickets).call
  end

  def initialize(user:, event_id:, tickets:)
    @user = user
    @event_id = event_id
    @tickets = tickets
  end

  def call
    unless @tickets.is_a?(Integer) && @tickets.positive?
      return Result.new(
        booking: nil,
        errors: [ "Tickets must be an integer greater than or equal to 1" ],
        status: :unprocessable_content
      )
    end

    result = nil

    Event.transaction do
      event = Event.lock.find(@event_id)
      result = book_under_lock(event)
      raise ActiveRecord::Rollback unless result.booking
    end

    result
  rescue ActiveRecord::RecordNotFound
    Result.new(booking: nil, errors: [ "Event not found" ], status: :not_found)
  rescue ActiveRecord::RecordInvalid => e
    Result.new(booking: nil, errors: e.record.errors.full_messages, status: :unprocessable_content)
  end

  private

  def book_under_lock(event)
    if event.date_time <= Time.current
      return Result.new(booking: nil, errors: [ "Past or started events cannot be booked" ], status: :unprocessable_content)
    end

    if @tickets > event.seats_available
      return Result.new(booking: nil, errors: [ "Not enough seats available" ], status: :unprocessable_content)
    end

    booking = create_booking!(event)
    event.update!(seats_available: event.seats_available - @tickets)

    Result.new(booking: booking, errors: [], status: :created)
  end

  def create_booking!(event)
    price_snapshot = event.ticket_price

    Booking.create!(
      user: @user,
      event: event,
      tickets: @tickets,
      ticket_price: price_snapshot,
      total_price: price_snapshot * @tickets,
      booked_at: Time.current,
      status: :confirmed
    )
  end
end
