require "rails_helper"

RSpec.describe BookEvent do
  let(:user) { create(:user) }
  let!(:event) { create(:event, seats_available: 10) }

  describe ".call argument validation" do
    it "rejects non-integer and non-positive ticket counts before starting a transaction" do
      [ "2", 1.5, nil, true, false, 0, -3, [ 1 ], { count: 1 } ].each do |invalid_tickets|
        allow(Event).to receive(:transaction).and_call_original

        result = described_class.call(user: user, event_id: event.id, tickets: invalid_tickets)

        expect(Event).not_to have_received(:transaction)
        expect(result.booking).to be_nil
        expect(result.status).to eq(:unprocessable_content)
        expect(result.errors).to eq([ "Tickets must be an integer greater than or equal to 1" ])
        expect(Booking.count).to eq(0)
        expect(event.reload.seats_available).to eq(10)
      end
    end
  end
end
