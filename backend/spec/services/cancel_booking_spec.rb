require "rails_helper"

RSpec.describe CancelBooking do
  let(:owner) { create(:user) }
  let(:other_user) { create(:user) }
  let!(:event) { create(:event, seats_available: 10, date_time: 2.days.from_now) }
  let!(:booking) { create(:booking, user: owner, event: event, tickets: 3, status: "confirmed") }

  describe ".call" do
    it "cancels a confirmed booking and restores seats atomically" do
      result = described_class.call(user: owner, booking_id: booking.id)

      expect(result.status).to eq(:ok)
      expect(result.errors).to be_empty
      expect(result.booking.id).to eq(booking.id)
      expect(booking.reload.status).to eq("cancelled")
      expect(event.reload.seats_available).to eq(13)
    end

    it "rejects cancelling an already-cancelled booking without modifying seats" do
      booking.update!(status: "cancelled")

      result = described_class.call(user: owner, booking_id: booking.id)

      expect(result.status).to eq(:unprocessable_content)
      expect(result.booking).to be_nil
      expect(result.errors).to eq([ "Booking is already cancelled" ])
      expect(event.reload.seats_available).to eq(10)
    end

    it "returns not_found when called by a user who does not own the booking or for a missing booking" do
      [
        [ other_user, booking.id ],
        [ owner, 999_999 ]
      ].each do |acting_user, target_booking_id|
        result = described_class.call(user: acting_user, booking_id: target_booking_id)

        expect(result.status).to eq(:not_found)
        expect(result.booking).to be_nil
        expect(result.errors).to eq([ "Booking not found" ])
        expect(booking.reload.status).to eq("confirmed")
        expect(event.reload.seats_available).to eq(10)
      end
    end

    it "rolls back the booking status update if event seat restoration fails after status update" do
      status_before_seat_update = nil
      locked_event = nil

      allow(Event).to receive(:lock).and_wrap_original do |original_lock, *args|
        relation = original_lock.call(*args)
        allow(relation).to receive(:find).and_wrap_original do |original_find, id|
          locked_event = original_find.call(id)
          allow(locked_event).to receive(:update!) do |**_attrs|
            status_before_seat_update = Booking.where(id: booking.id).pick(:status)
            raise ActiveRecord::RecordInvalid, locked_event
          end
          locked_event
        end
        relation
      end

      result = described_class.call(user: owner, booking_id: booking.id)

      expect(status_before_seat_update).to eq("cancelled")
      expect(locked_event).to have_received(:update!).with(seats_available: 13)
      expect(result.booking).to be_nil
      expect(result.status).to eq(:unprocessable_content)
      expect(booking.reload.status).to eq("confirmed")
      expect(event.reload.seats_available).to eq(10)
    end
  end
end
