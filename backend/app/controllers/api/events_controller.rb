require "time"

module Api
  class EventsController < ApplicationController
    STRING_FIELDS = %i[event_code name venue category].freeze
    EVENT_FIELDS = (STRING_FIELDS + %i[date_time ticket_price seats_available]).freeze
    DECIMAL_PATTERN = /\A-?\d+(?:\.\d{1,2})?\z/

    before_action :require_admin!, only: %i[create update destroy add_seats]
    before_action :set_event, only: %i[update destroy add_seats]

    def index
      events = Event.upcoming.map { |event| event_response(event) }
      render json: { events: events }, status: :ok
    end

    def create
      type_errors = event_input_errors
      return render json: { errors: type_errors }, status: :unprocessable_content if type_errors.any?

      event = Event.new(event_params)

      if event.save
        render json: { event: event_response(event) }, status: :created
      else
        render json: { errors: event.errors.full_messages }, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      event.errors.add(:event_code, :taken)
      render json: { errors: event.errors.full_messages }, status: :unprocessable_content
    end

    def update
      type_errors = event_input_errors
      return render json: { errors: type_errors }, status: :unprocessable_content if type_errors.any?

      if @event.update(event_params)
        render json: { event: event_response(@event) }, status: :ok
      else
        render json: { errors: @event.errors.full_messages }, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      @event.errors.add(:event_code, :taken)
      render json: { errors: @event.errors.full_messages }, status: :unprocessable_content
    end

    def add_seats
      seats = params[:seats]
      unless seats.is_a?(Integer) && seats.positive?
        return render json: { errors: [ "Seats must be an integer greater than 0" ] }, status: :unprocessable_content
      end

      overflow = false
      @event.with_lock do
        new_total = @event.seats_available + seats
        if new_total > Event::MAX_SEATS
          overflow = true
        else
          @event.update!(seats_available: new_total)
        end
      end

      if overflow
        return render json: { errors: [ "Seats available exceeds maximum allowed capacity" ] }, status: :unprocessable_content
      end

      render json: { event: event_response(@event) }, status: :ok
    end

    def destroy
      @event.destroy!
      head :no_content
    end

    private

    def set_event
      @event = Event.find(params[:id])
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Event not found" }, status: :not_found
    end

    def event_params
      params.permit(*EVENT_FIELDS)
    end

    def event_input_errors
      errors = STRING_FIELDS.filter_map do |field|
        value = params[field]
        next if value.nil? || value.is_a?(String)

        "#{field.to_s.humanize} must be a string"
      end

      if params.key?(:date_time) && !params[:date_time].nil? && !valid_iso8601_datetime?(params[:date_time])
        errors << "Date time must be a valid ISO 8601 datetime"
      end

      if params.key?(:ticket_price) && !params[:ticket_price].nil? && !valid_decimal_input?(params[:ticket_price])
        errors << "Ticket price must be a valid decimal amount"
      end

      if params.key?(:seats_available) && !params[:seats_available].nil? && !params[:seats_available].is_a?(Integer)
        errors << "Seats available must be an integer"
      end

      errors
    end

    def valid_iso8601_datetime?(value)
      return false unless value.is_a?(String)

      Time.iso8601(value)
      true
    rescue ArgumentError
      false
    end

    def valid_decimal_input?(value)
      case value
      when String
        DECIMAL_PATTERN.match?(value)
      when Integer
        true
      when Float
        value.finite? && BigDecimal(value.to_s).round(2) == BigDecimal(value.to_s)
      else
        false
      end
    end

    def event_response(event)
      {
        id: event.id,
        event_code: event.event_code,
        name: event.name,
        venue: event.venue,
        category: event.category,
        date_time: event.date_time.utc.iso8601,
        ticket_price: format("%.2f", event.ticket_price),
        seats_available: event.seats_available
      }
    end
  end
end
