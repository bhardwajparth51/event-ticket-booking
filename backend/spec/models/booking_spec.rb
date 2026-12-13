require "rails_helper"

RSpec.describe Booking, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:event) }
  end

  describe "valid bookings and price snapshot" do
    it "creates valid confirmed and cancelled bookings and preserves decimal(15, 2) totals" do
      user = create(:user)
      event = create(:event, ticket_price: BigDecimal("1500.50"))

      confirmed_booking = Booking.create!(
        user: user,
        event: event,
        tickets: 2,
        ticket_price: BigDecimal("1500.50"),
        total_price: BigDecimal("3001.00"),
        booked_at: Time.current,
        status: "confirmed"
      )
      expect(confirmed_booking).to be_persisted
      expect(confirmed_booking).to be_confirmed

      cancelled_booking = create(
        :booking,
        user: user,
        event: event,
        tickets: 20_000,
        ticket_price: BigDecimal("99999999.99"),
        total_price: BigDecimal("1999999999800.00"),
        status: "cancelled"
      )
      expect(cancelled_booking).to be_persisted
      expect(cancelled_booking).to be_cancelled
      expect(cancelled_booking.total_price).to eq(BigDecimal("1999999999800.00"))

      max_total = BigDecimal("214748364678525163.53")
      max_booking = create(
        :booking,
        user: user,
        event: event,
        tickets: Event::MAX_SEATS,
        ticket_price: Event::MAX_TICKET_PRICE,
        total_price: max_total,
        status: "confirmed"
      )
      expect(max_booking).to be_persisted
      expect(max_booking.reload.total_price).to eq(max_total)

      event.update!(ticket_price: BigDecimal("2500.00"))
      expect(confirmed_booking.reload.ticket_price).to eq(BigDecimal("1500.50"))
      expect(confirmed_booking.total_price).to eq(BigDecimal("3001.00"))
    end

    it "defaults status to confirmed" do
      booking = Booking.new
      expect(booking.status).to eq("confirmed")
    end
  end

  describe "validations" do
    it "requires user, event, tickets, ticket_price, total_price, booked_at, and status" do
      %i[user event tickets ticket_price total_price booked_at status].each do |attr|
        booking = build(:booking, attr => nil)
        expect(booking).not_to be_valid
        expect(booking.errors[attr]).to be_present
      end
    end

    it "requires tickets to be an integer >= 1" do
      expect(build(:booking, tickets: 1)).to be_valid
      expect(build(:booking, tickets: 0)).not_to be_valid
      expect(build(:booking, tickets: -2)).not_to be_valid
      expect(build(:booking, tickets: 1.5)).not_to be_valid
    end

    it "allows non-negative prices and rejects negative or overflowing prices" do
      expect(build(:booking, ticket_price: BigDecimal("0.00"), total_price: BigDecimal("0.00"))).to be_valid
      expect(build(:booking, ticket_price: BigDecimal("-0.01"))).not_to be_valid
      expect(build(:booking, total_price: BigDecimal("-0.01"))).not_to be_valid
      expect(build(:booking, ticket_price: BigDecimal("100000000.00"))).not_to be_valid
      expect(build(:booking, total_price: BigDecimal("214748364678525163.53"))).to be_valid
      expect(build(:booking, total_price: BigDecimal("214748364678525163.54"))).not_to be_valid
    end

    it "accepts only confirmed and cancelled statuses" do
      expect(build(:booking, status: "confirmed")).to be_valid
      expect(build(:booking, status: "cancelled")).to be_valid

      invalid_status = build(:booking, status: "pending")
      expect(invalid_status).not_to be_valid
      expect(invalid_status.errors[:status]).to be_present
    end
  end

  describe "event and user deletion protection" do
    it "prevents deleting an event or user that has existing bookings" do
      booking = create(:booking)

      expect(booking.event.destroy).to be(false)
      expect(booking.event.errors[:base]).to be_present
      expect(Event.exists?(booking.event_id)).to be(true)

      expect(booking.user.destroy).to be(false)
      expect(booking.user.errors[:base]).to be_present
      expect(User.exists?(booking.user_id)).to be(true)
    end
  end

  describe "database constraints" do
    it "enforces NOT NULL, foreign key, and CHECK constraints in PostgreSQL" do
      user = create(:user)
      event = create(:event)
      base_values = {
        user_id: user.id.to_s,
        event_id: event.id.to_s,
        tickets: "2",
        ticket_price: "100.00",
        total_price: "200.00",
        booked_at: "NOW()",
        status: "'confirmed'"
      }

      base_values.each_key do |column|
        values = base_values.merge(column => "NULL").values.join(", ")
        sql = "INSERT INTO bookings (#{base_values.keys.join(', ')}, created_at, updated_at) VALUES (#{values}, NOW(), NOW())"

        expect {
          Booking.transaction(requires_new: true) { Booking.connection.execute(sql) }
        }.to raise_error(ActiveRecord::NotNullViolation)
      end

      [
        [ base_values.merge(tickets: "0"), /bookings_tickets_positive/ ],
        [ base_values.merge(ticket_price: "-1.00"), /bookings_ticket_price_non_negative/ ],
        [ base_values.merge(total_price: "-1.00"), /bookings_total_price_non_negative/ ],
        [ base_values.merge(status: "'pending'"), /bookings_status_check/ ]
      ].each do |overrides, constraint_regex|
        values = overrides.values.join(", ")
        sql = "INSERT INTO bookings (#{base_values.keys.join(', ')}, created_at, updated_at) VALUES (#{values}, NOW(), NOW())"

        expect {
          Booking.transaction(requires_new: true) { Booking.connection.execute(sql) }
        }.to raise_error(ActiveRecord::StatementInvalid, constraint_regex)
      end

      [
        "INSERT INTO bookings (#{base_values.keys.join(', ')}, created_at, updated_at) VALUES (#{base_values.merge(user_id: '999999999').values.join(', ')}, NOW(), NOW())",
        "INSERT INTO bookings (#{base_values.keys.join(', ')}, created_at, updated_at) VALUES (#{base_values.merge(event_id: '999999999').values.join(', ')}, NOW(), NOW())"
      ].each do |sql|
        expect {
          Booking.transaction(requires_new: true) { Booking.connection.execute(sql) }
        }.to raise_error(ActiveRecord::InvalidForeignKey)
      end

      create(:booking, user: user, event: event)
      expect {
        Event.transaction(requires_new: true) do
          Event.connection.execute("DELETE FROM events WHERE id = #{event.id}")
        end
      }.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end
end
