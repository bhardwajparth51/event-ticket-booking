require "date"
require "time"

module Api
  class EventsController < ApplicationController
    STRING_FIELDS = %i[event_code name venue category].freeze
    EVENT_FIELDS = (STRING_FIELDS + %i[date_time ticket_price seats_available]).freeze
    DECIMAL_PATTERN = /\A-?\d+(?:\.\d{1,2})?\z/
    ISO_DATE_PATTERN = /\A\d{4}-\d{2}-\d{2}\z/
    MAX_SEARCH_TERM_LENGTH = 255

    before_action :require_admin!, only: %i[create update destroy add_seats]

    def index
      events = Event.upcoming.map { |event| event_response(event) }
      render json: { events: events }, status: :ok
    end

    def search
      filters, errors = parse_search_filters
      return render json: { errors: errors }, status: :unprocessable_content if errors.any?

      events = apply_search_filters(Event.upcoming, filters)
      render json: { events: events.map { |event| event_response(event) } }, status: :ok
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

      event = nil
      updated = false

      Event.transaction do
        event = Event.lock.find(params[:id])
        if event.update(event_params)
          updated = true
        else
          raise ActiveRecord::Rollback
        end
      end

      if updated
        render json: { event: event_response(event) }, status: :ok
      else
        render json: { errors: event.errors.full_messages }, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Event not found" }, status: :not_found
    rescue ActiveRecord::RecordNotUnique
      event&.errors&.add(:event_code, :taken)
      render json: { errors: event ? event.errors.full_messages : [ "Event code has already been taken" ] },
             status: :unprocessable_content
    end

    def add_seats
      seats = params[:seats]
      unless seats.is_a?(Integer) && seats.positive?
        return render json: { errors: [ "Seats must be an integer greater than 0" ] }, status: :unprocessable_content
      end

      event = nil
      overflow = false

      Event.transaction do
        event = Event.lock.find(params[:id])
        new_total = event.seats_available + seats
        if new_total > Event::MAX_SEATS
          overflow = true
          raise ActiveRecord::Rollback
        end

        event.update!(seats_available: new_total)
      end

      if overflow
        return render json: { errors: [ "Seats available exceeds maximum allowed capacity" ] }, status: :unprocessable_content
      end

      render json: { event: event_response(event) }, status: :ok
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Event not found" }, status: :not_found
    end

    def destroy
      deleted = false
      errors = nil

      Event.transaction do
        event = Event.lock.find(params[:id])
        if event.destroy
          deleted = true
        else
          errors = event.errors.full_messages
          raise ActiveRecord::Rollback
        end
      end

      if deleted
        head :no_content
      else
        render json: { errors: errors }, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Event not found" }, status: :not_found
    rescue ActiveRecord::InvalidForeignKey
      render json: { errors: [ "Cannot delete record because dependent bookings exist" ] },
             status: :unprocessable_content
    end

    private

    def event_params
      params.permit(*EVENT_FIELDS)
    end

    def event_input_errors
      errors = STRING_FIELDS.filter_map do |field|
        value = params[field]
        next if value.nil?

        if !value.is_a?(String)
          "#{field.to_s.humanize} must be a string"
        elsif value.include?("\x00")
          "#{field.to_s.humanize} cannot contain null bytes"
        end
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
        ticket_price: format_decimal(event.ticket_price),
        seats_available: event.seats_available
      }
    end

    def parse_search_filters
      errors = []
      filters = {
        name: parse_search_text(:name, errors),
        venue: parse_search_text(:venue, errors),
        category: parse_search_text(:category, errors),
        start_date: parse_iso_date(:start_date, errors),
        end_date: parse_iso_date(:end_date, errors),
        min_price: parse_price_filter(:min_price, errors),
        max_price: parse_price_filter(:max_price, errors)
      }

      if filters[:start_date] && filters[:end_date] && filters[:start_date] > filters[:end_date]
        errors << "Start date must be on or before end date"
      end

      if filters[:min_price] && filters[:max_price] && filters[:min_price] > filters[:max_price]
        errors << "Min price must be less than or equal to max price"
      end

      [ filters, errors ]
    end

    def apply_search_filters(scope, filters)
      scope = scope.matching_name(filters[:name]) if filters[:name]
      scope = scope.matching_venue(filters[:venue]) if filters[:venue]
      scope = scope.in_category(filters[:category]) if filters[:category]
      scope = scope.where("date_time >= ?", filters[:start_date].in_time_zone.beginning_of_day) if filters[:start_date]
      if filters[:end_date]
        scope = scope.where("date_time < ?", (filters[:end_date] + 1.day).in_time_zone.beginning_of_day)
      end
      scope = scope.where("ticket_price >= ?", filters[:min_price]) if filters[:min_price]
      scope = scope.where("ticket_price <= ?", filters[:max_price]) if filters[:max_price]
      scope
    end

    def parse_search_text(key, errors)
      value = params[key]
      return nil if value.nil?

      unless value.is_a?(String)
        errors << "#{key.to_s.humanize} must be a string"
        return nil
      end

      if value.include?("\x00")
        errors << "#{key.to_s.humanize} cannot contain null bytes"
        return nil
      end

      stripped = value.strip
      return nil if stripped.empty?

      if stripped.length > MAX_SEARCH_TERM_LENGTH
        errors << "#{key.to_s.humanize} is too long (maximum is #{MAX_SEARCH_TERM_LENGTH} characters)"
        return nil
      end

      stripped
    end

    def parse_iso_date(key, errors)
      value = params[key]
      return nil if value.nil?

      unless value.is_a?(String)
        errors << "#{key.to_s.humanize} must be a valid YYYY-MM-DD date"
        return nil
      end

      stripped = value.strip
      return nil if stripped.empty?

      unless ISO_DATE_PATTERN.match?(stripped)
        errors << "#{key.to_s.humanize} must be a valid YYYY-MM-DD date"
        return nil
      end

      Date.iso8601(stripped)
    rescue Date::Error
      errors << "#{key.to_s.humanize} must be a valid YYYY-MM-DD date"
      nil
    end

    def parse_price_filter(key, errors)
      value = params[key]
      return nil if value.nil?

      normalized = value.is_a?(String) ? value.strip : value
      return nil if normalized.is_a?(String) && normalized.empty?

      unless valid_decimal_input?(normalized)
        errors << "#{key.to_s.humanize} must be a valid decimal amount"
        return nil
      end

      amount = BigDecimal(normalized.to_s)
      if amount.negative?
        errors << "#{key.to_s.humanize} must be greater than or equal to 0"
        return nil
      end

      if amount > Event::MAX_TICKET_PRICE
        errors << "#{key.to_s.humanize} must be less than or equal to #{Event::MAX_TICKET_PRICE.to_s('F')}"
        return nil
      end

      amount
    end
  end
end
