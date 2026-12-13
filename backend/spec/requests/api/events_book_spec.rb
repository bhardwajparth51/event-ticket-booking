require "rails_helper"

RSpec.describe "POST /api/events/:id/book", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, role: "user") }
  let(:other_user) { create(:user, role: "user") }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let!(:event) do
    create(
      :event,
      name: "Technology Conference",
      date_time: 1.week.from_now,
      ticket_price: BigDecimal("1500.50"),
      seats_available: 10
    )
  end

  describe "authentication" do
    it "returns 401 when unauthenticated and does not mutate seats or bookings" do
      expect {
        post "/api/events/#{event.id}/book", params: { tickets: 2 }, as: :json
      }.not_to change(Booking, :count)

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
      expect(event.reload.seats_available).to eq(10)
    end
  end

  describe "successful booking" do
    it "creates a confirmed booking with price snapshot, deducts seats, and returns 201" do
      freeze_time do
        create(:booking, user: other_user, event: event, tickets: 1)

        expect {
          post "/api/events/#{event.id}/book",
               params: { tickets: 2 },
               headers: user_headers,
               as: :json
        }.to change(Booking, :count).by(1)

        expect(response).to have_http_status(:created)
        expect(response.media_type).to eq("application/json")

        booking = user.bookings.last
        expect(booking.user).to eq(user)
        expect(booking.event).to eq(event)
        expect(booking.tickets).to eq(2)
        expect(booking.ticket_price).to eq(BigDecimal("1500.50"))
        expect(booking.total_price).to eq(BigDecimal("3001.00"))
        expect(booking.status).to eq("confirmed")
        expect(booking.booked_at.to_i).to eq(Time.current.to_i)
        expect(event.reload.seats_available).to eq(8)

        expect(response.parsed_body).to eq(
          "booking" => {
            "id" => booking.id,
            "event_id" => event.id,
            "event_name" => "Technology Conference",
            "tickets" => 2,
            "ticket_price" => "1500.50",
            "total_price" => "3001.00",
            "booked_at" => Time.current.utc.iso8601,
            "status" => "confirmed"
          }
        )
        expect(response.parsed_body["booking"].keys).not_to include("user_id", "password_digest")
      end
    end

    it "persists exact BigDecimal total_price for maximum ticket price and maximum seat count" do
      max_event = create(
        :event,
        ticket_price: Event::MAX_TICKET_PRICE,
        seats_available: Event::MAX_SEATS
      )

      expect {
        post "/api/events/#{max_event.id}/book",
             params: { tickets: Event::MAX_SEATS + 1 },
             headers: user_headers,
             as: :json
      }.not_to change(Booking, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(max_event.reload.seats_available).to eq(Event::MAX_SEATS)

      expect {
        post "/api/events/#{max_event.id}/book",
             params: { tickets: Event::MAX_SEATS },
             headers: user_headers,
             as: :json
      }.to change(Booking, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["booking"]).to include(
        "tickets" => Event::MAX_SEATS,
        "ticket_price" => "99999999.99",
        "total_price" => "214748364678525163.53",
        "status" => "confirmed"
      )
      expect(Booking.last.total_price).to eq(BigDecimal("214748364678525163.53"))
      expect(max_event.reload.seats_available).to eq(0)
    end
  end

  describe "invalid bookings" do
    it "rejects missing, null, zero, negative, fractional, string, boolean, array, and object tickets" do
      [
        {},
        { tickets: nil },
        { tickets: 0 },
        { tickets: -2 },
        { tickets: 1.5 },
        { tickets: "2" },
        { tickets: true },
        { tickets: false },
        { tickets: [ 2 ] },
        { tickets: { count: 2 } }
      ].each do |invalid_payload|
        expect {
          post "/api/events/#{event.id}/book",
               params: invalid_payload,
               headers: user_headers,
               as: :json
        }.not_to change(Booking, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
        expect(event.reload.seats_available).to eq(10)
      end
    end

    it "rejects bookings exceeding available seats and sold-out events" do
      expect {
        post "/api/events/#{event.id}/book", params: { tickets: 11 }, headers: user_headers, as: :json
      }.not_to change(Booking, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(event.reload.seats_available).to eq(10)

      sold_out = create(:event, seats_available: 0)
      expect {
        post "/api/events/#{sold_out.id}/book", params: { tickets: 1 }, headers: user_headers, as: :json
      }.not_to change(Booking, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(sold_out.reload.seats_available).to eq(0)
    end

    it "rejects bookings for past events and events starting at Time.current" do
      freeze_time do
        past_event = create(:event, date_time: 1.second.ago, seats_available: 5)
        current_event = create(:event, date_time: Time.current, seats_available: 5)

        [ past_event, current_event ].each do |unbookable_event|
          expect {
            post "/api/events/#{unbookable_event.id}/book",
                 params: { tickets: 1 },
                 headers: user_headers,
                 as: :json
          }.not_to change(Booking, :count)

          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body["errors"]).to be_present
          expect(unbookable_event.reload.seats_available).to eq(5)
        end
      end
    end

    it "returns 404 when the event does not exist" do
      expect {
        post "/api/events/999999/book", params: { tickets: 1 }, headers: user_headers, as: :json
      }.not_to change(Booking, :count)

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Event not found")
    end
  end

  describe "atomicity" do
    it "rolls back the inserted booking if seat deduction fails after booking creation" do
      created_booking_id = nil
      locked_event = nil

      allow(Booking).to receive(:create!).and_wrap_original do |original_create, *args, **kwargs|
        created = original_create.call(*args, **kwargs)
        created_booking_id = created.id
        created
      end

      allow(Event).to receive(:lock).and_wrap_original do |original_lock, *args|
        relation = original_lock.call(*args)
        allow(relation).to receive(:find).and_wrap_original do |original_find, id|
          locked_event = original_find.call(id)
          allow(locked_event).to receive(:update!).and_raise(ActiveRecord::RecordInvalid.new(locked_event))
          locked_event
        end
        relation
      end

      expect {
        post "/api/events/#{event.id}/book", params: { tickets: 2 }, headers: user_headers, as: :json
      }.not_to change(Booking, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(created_booking_id).to be_present
      expect(Booking.exists?(created_booking_id)).to be(false)
      expect(locked_event).to have_received(:update!).with(seats_available: 8)
      expect(event.reload.seats_available).to eq(10)
    end
  end
end

RSpec.describe "POST /api/events/:id/book concurrency", type: :request do
  self.use_transactional_tests = false

  let!(:first_user) { create(:user) }
  let!(:second_user) { create(:user) }
  let!(:concurrent_event) { create(:event, seats_available: 1) }

  after do
    Booking.where(event_id: concurrent_event.id).delete_all
    Event.where(id: concurrent_event.id).delete_all
    User.where(id: [ first_user.id, second_user.id ]).delete_all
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

  it "allows only one concurrent booking for the final remaining seat" do
    db_name = ActiveRecord::Base.connection.current_database
    first_locked = Queue.new
    release_first = Queue.new

    allow(Booking).to receive(:create!).and_wrap_original do |original_create, *args, **kwargs|
      created = original_create.call(*args, **kwargs)
      first_locked.push(:locked)
      release_first.pop
      created
    end

    first_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/events/#{concurrent_event.id}/book",
        params: { tickets: 1 }.to_json,
        headers: {
          "Authorization" => "Bearer #{JsonWebToken.encode(first_user)}",
          "Content-Type" => "application/json"
        }
      )
      [ session.response.status, JSON.parse(session.response.body) ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(first_locked.pop).to eq(:locked)

    second_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/events/#{concurrent_event.id}/book",
        params: { tickets: 1 }.to_json,
        headers: {
          "Authorization" => "Bearer #{JsonWebToken.encode(second_user)}",
          "Content-Type" => "application/json"
        }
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

    expect(statuses).to eq([ 201, 422 ])
    expect(failed_bodies).to eq([ { "errors" => [ "Not enough seats available" ] } ])
    expect(Booking.where(event_id: concurrent_event.id, user_id: first_user.id).count).to eq(1)
    expect(Booking.where(event_id: concurrent_event.id).count).to eq(1)
    expect(concurrent_event.reload.seats_available).to eq(0)
  ensure
    release_first&.push(:go)
    first_thread&.join(2)
    second_thread&.join(2)
  end
end
