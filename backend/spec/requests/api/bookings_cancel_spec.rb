require "rails_helper"

RSpec.describe "POST /api/bookings/:id/cancel", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:other_user) { create(:user) }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let(:other_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(other_user)}" } }
  let!(:event) do
    create(
      :event,
      name: "Technology Conference",
      date_time: 1.week.from_now,
      ticket_price: BigDecimal("1500.50"),
      seats_available: 10
    )
  end
  let!(:booking) do
    create(
      :booking,
      user: user,
      event: event,
      tickets: 3,
      ticket_price: BigDecimal("1500.50"),
      total_price: BigDecimal("4501.50"),
      status: "confirmed"
    )
  end

  describe "authorization" do
    it "returns 401 when unauthenticated without changing booking or seats" do
      post "/api/bookings/#{booking.id}/cancel"

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
      expect(booking.reload.status).to eq("confirmed")
      expect(event.reload.seats_available).to eq(10)
    end

    it "returns 404 when another user attempts to cancel the booking" do
      post "/api/bookings/#{booking.id}/cancel", headers: other_headers

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Booking not found")
      expect(booking.reload.status).to eq("confirmed")
      expect(event.reload.seats_available).to eq(10)
    end

    it "returns 404 when the booking does not exist" do
      post "/api/bookings/999999/cancel", headers: user_headers

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Booking not found")
    end
  end

  describe "successful cancellation" do
    it "cancels the confirmed booking, restores seats, preserves history, and reflects in GET /api/bookings/me" do
      freeze_time do
        expect {
          post "/api/bookings/#{booking.id}/cancel", headers: user_headers
        }.not_to change(Booking, :count)

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body).to eq(
          "booking" => {
            "id" => booking.id,
            "event_id" => event.id,
            "event_name" => "Technology Conference",
            "tickets" => 3,
            "ticket_price" => "1500.50",
            "total_price" => "4501.50",
            "booked_at" => booking.booked_at.utc.iso8601,
            "status" => "cancelled"
          }
        )

        expect(booking.reload.status).to eq("cancelled")
        expect(event.reload.seats_available).to eq(13)

        get "/api/bookings/me", headers: user_headers
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.fetch("bookings").first).to include(
          "id" => booking.id,
          "status" => "cancelled",
          "ticket_price" => "1500.50",
          "total_price" => "4501.50"
        )
      end
    end
  end

  describe "invalid cancellations" do
    it "rejects cancelling an already-cancelled booking without changing seats" do
      booking.update!(status: "cancelled")

      post "/api/bookings/#{booking.id}/cancel", headers: user_headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(booking.reload.status).to eq("cancelled")
      expect(event.reload.seats_available).to eq(10)
    end

    it "rejects cancelling bookings for past events and events starting at Time.current" do
      freeze_time do
        past_event = create(:event, date_time: 1.second.ago, seats_available: 4)
        past_booking = create(:booking, user: user, event: past_event, tickets: 2, status: "confirmed")

        current_event = create(:event, date_time: Time.current, seats_available: 4)
        current_booking = create(:booking, user: user, event: current_event, tickets: 2, status: "confirmed")

        [ [ past_booking, past_event ], [ current_booking, current_event ] ].each do |target_booking, target_event|
          post "/api/bookings/#{target_booking.id}/cancel", headers: user_headers

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["errors"]).to be_present
          expect(target_booking.reload.status).to eq("confirmed")
          expect(target_event.reload.seats_available).to eq(4)
        end
      end
    end

    it "rejects cancellation when restoring seats would exceed Event::MAX_SEATS and accepts exact boundary" do
      event.update!(seats_available: Event::MAX_SEATS - 2)

      post "/api/bookings/#{booking.id}/cancel", headers: user_headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq("errors" => [ "Seats available exceeds maximum allowed capacity" ])
      expect(booking.reload.status).to eq("confirmed")
      expect(event.reload.seats_available).to eq(Event::MAX_SEATS - 2)

      event.update!(seats_available: Event::MAX_SEATS - 3)

      post "/api/bookings/#{booking.id}/cancel", headers: user_headers

      expect(response).to have_http_status(:ok)
      expect(booking.reload.status).to eq("cancelled")
      expect(event.reload.seats_available).to eq(Event::MAX_SEATS)
    end
  end

  describe "atomicity" do
    it "rolls back status update if seat restoration fails after booking is marked cancelled" do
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

      post "/api/bookings/#{booking.id}/cancel", headers: user_headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(status_before_seat_update).to eq("cancelled")
      expect(locked_event).to have_received(:update!).with(seats_available: 13)
      expect(booking.reload.status).to eq("confirmed")
      expect(event.reload.seats_available).to eq(10)
    end

    it "rolls back seat restoration if booking status update fails" do
      locked_booking = nil

      allow(Booking).to receive(:lock).and_wrap_original do |original_lock, *args|
        relation = original_lock.call(*args)
        allow(relation).to receive(:find_by!).and_wrap_original do |original_find_by, query|
          locked_booking = original_find_by.call(query)
          allow(locked_booking).to receive(:update!).and_raise(ActiveRecord::RecordInvalid.new(locked_booking))
          locked_booking
        end
        relation
      end

      post "/api/bookings/#{booking.id}/cancel", headers: user_headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(locked_booking).to have_received(:update!).with(status: :cancelled)
      expect(booking.reload.status).to eq("confirmed")
      expect(event.reload.seats_available).to eq(10)
    end
  end
end

RSpec.describe "POST /api/bookings/:id/cancel concurrency", type: :request do
  self.use_transactional_tests = false

  let!(:concurrent_user) { create(:user) }
  let!(:concurrent_event) { create(:event, seats_available: 10) }
  let!(:concurrent_booking) do
    create(:booking, user: concurrent_user, event: concurrent_event, tickets: 1, status: "confirmed")
  end
  let(:concurrent_headers) do
    { "Authorization" => "Bearer #{JsonWebToken.encode(concurrent_user)}" }
  end

  after do
    Booking.where(id: concurrent_booking.id).delete_all
    Event.where(id: concurrent_event.id).delete_all
    User.where(id: concurrent_user.id).delete_all
  end

  def wait_for_locked_backend(db_name)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    loop do
      waiting_count = ActiveRecord::Base.connection.select_value(<<~SQL).to_i
        SELECT COUNT(*)
        FROM pg_stat_activity
        WHERE datname = #{ActiveRecord::Base.connection.quote(db_name)}
          AND pid <> pg_backend_pid()
          AND state = 'active'
          AND wait_event_type = 'Lock'
      SQL
      return if waiting_count.positive?
      raise "Timed out waiting for PostgreSQL lock contention" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      Thread.pass
    end
  end

  it "restores seats exactly once when two requests concurrently cancel the same booking" do
    db_name = ActiveRecord::Base.connection.current_database
    first_locked = Queue.new
    release_first = Queue.new

    allow_any_instance_of(Booking).to receive(:update!).and_wrap_original do |original_update, *args, **kwargs|
      updated = original_update.call(*args, **kwargs)
      first_locked.push(:locked)
      release_first.pop
      updated
    end

    first_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/bookings/#{concurrent_booking.id}/cancel",
        headers: concurrent_headers
      )
      [ session.response.status, JSON.parse(session.response.body) ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(first_locked.pop).to eq(:locked)

    second_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/bookings/#{concurrent_booking.id}/cancel",
        headers: concurrent_headers
      )
      [ session.response.status, JSON.parse(session.response.body) ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    wait_for_locked_backend(db_name)
    release_first.push(:go)

    results = [ first_thread.value, second_thread.value ]
    statuses = results.map(&:first)
    failed_bodies = results.select { |status, _| status == 422 }.map(&:last)

    expect(statuses).to eq([ 200, 422 ])
    expect(failed_bodies).to eq([ { "errors" => [ "Booking is already cancelled" ] } ])
    expect(concurrent_booking.reload.status).to eq("cancelled")
    expect(concurrent_event.reload.seats_available).to eq(11)
    expect(Booking.where(id: concurrent_booking.id).count).to eq(1)
  ensure
    release_first&.push(:go)
    first_thread&.join(2)
    second_thread&.join(2)
  end
end
