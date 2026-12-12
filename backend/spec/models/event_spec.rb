require "rails_helper"

RSpec.describe Event, type: :model do
  describe "creation and defaults" do
    it "creates a valid event with decimal ticket price and integer seats" do
      event = Event.create!(
        event_code: "TECHCONF2027",
        name: "Technology Conference",
        venue: "Delhi Convention Centre",
        category: "Technology",
        date_time: Time.zone.parse("2027-05-15T10:00:00+05:30"),
        ticket_price: BigDecimal("1500.50"),
        seats_available: 200
      )

      expect(event).to be_persisted
      expect(event.ticket_price).to eq(BigDecimal("1500.50"))
      expect(event.seats_available).to eq(200)
    end
  end

  describe "required attributes" do
    it "requires event_code, name, venue, category, date_time, ticket_price, and seats_available" do
      %i[event_code name venue category date_time ticket_price seats_available].each do |attr|
        event = build(:event, attr => nil)
        expect(event).not_to be_valid
        expect(event.errors[attr]).to be_present
      end

      expect(build(:event, name: "   ")).not_to be_valid
      expect(build(:event, date_time: "not-a-datetime")).not_to be_valid
    end
  end

  describe "event_code normalization and uniqueness" do
    it "normalizes event_code by stripping whitespace and uppercasing" do
      event = create(:event, event_code: "  techconf2027  ")

      expect(event.event_code).to eq("TECHCONF2027")
    end

    it "enforces case-insensitive uniqueness at the model and database levels" do
      create(:event, event_code: "TECHCONF2027")
      duplicate = build(:event, event_code: "techconf2027")

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:event_code]).to be_present

      expect {
        Event.transaction(requires_new: true) do
          Event.connection.execute(
            "INSERT INTO events (event_code, name, venue, category, date_time, ticket_price, seats_available, created_at, updated_at) " \
            "VALUES ('techconf2027', 'Dup', 'Venue', 'Cat', NOW(), 100.00, 10, NOW(), NOW())"
          )
        end
      }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "numeric validations and database constraints" do
    it "allows zero and positive ticket_price, and rejects negative values" do
      expect(build(:event, ticket_price: BigDecimal("0.00"))).to be_valid
      expect(build(:event, ticket_price: BigDecimal("1500.00"))).to be_valid
      expect(build(:event, ticket_price: BigDecimal("-0.01"))).not_to be_valid
    end

    it "enforces the decimal(10, 2) maximum ticket_price boundary" do
      expect(build(:event, ticket_price: BigDecimal("99999999.99"))).to be_valid

      overflow_event = build(:event, ticket_price: BigDecimal("100000000.00"))
      expect(overflow_event).not_to be_valid
      expect(overflow_event.errors[:ticket_price]).to be_present
    end

    it "allows zero and positive integer seats_available, and rejects negative or non-integer values" do
      expect(build(:event, seats_available: 0)).to be_valid
      expect(build(:event, seats_available: -1)).not_to be_valid
      expect(build(:event, seats_available: 12.5)).not_to be_valid
    end

    it "enforces NOT NULL and non-negative CHECK constraints in PostgreSQL" do
      base_values = {
        event_code: "'VALID1'",
        name: "'Name'",
        venue: "'Venue'",
        category: "'Cat'",
        date_time: "NOW()",
        ticket_price: "10.00",
        seats_available: "5"
      }

      base_values.each_key do |column|
        values = base_values.merge(column => "NULL").values.join(", ")
        sql = "INSERT INTO events (#{base_values.keys.join(', ')}, created_at, updated_at) VALUES (#{values}, NOW(), NOW())"

        expect {
          Event.transaction(requires_new: true) { Event.connection.execute(sql) }
        }.to raise_error(ActiveRecord::NotNullViolation)
      end

      expect {
        Event.transaction(requires_new: true) do
          Event.connection.execute(
            "INSERT INTO events (event_code, name, venue, category, date_time, ticket_price, seats_available, created_at, updated_at) " \
            "VALUES ('NEGPRICE1', 'Name', 'Venue', 'Cat', NOW(), -1.00, 5, NOW(), NOW())"
          )
        end
      }.to raise_error(ActiveRecord::StatementInvalid, /events_ticket_price_non_negative/)

      expect {
        Event.transaction(requires_new: true) do
          Event.connection.execute(
            "INSERT INTO events (event_code, name, venue, category, date_time, ticket_price, seats_available, created_at, updated_at) " \
            "VALUES ('NEGSEATS1', 'Name', 'Venue', 'Cat', NOW(), 10.00, -1, NOW(), NOW())"
          )
        end
      }.to raise_error(ActiveRecord::StatementInvalid, /events_seats_available_non_negative/)
    end
  end
end
