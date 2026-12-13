require "rails_helper"

RSpec.describe "POST /api/events/:id/add-seats", type: :request do
  let(:admin) { create(:user, role: "admin") }
  let(:user) { create(:user, role: "user") }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let!(:event) { create(:event, seats_available: 100) }

  describe "authorization" do
    it "returns 401 when unauthenticated" do
      post "/api/events/#{event.id}/add-seats", params: { seats: 50 }, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
      expect(event.reload.seats_available).to eq(100)
    end

    it "returns 403 for a non-admin user" do
      post "/api/events/#{event.id}/add-seats", params: { seats: 50 }, headers: user_headers, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
      expect(event.reload.seats_available).to eq(100)
    end
  end

  describe "adding seats" do
    it "atomically increments seats_available and returns the updated event" do
      post "/api/events/#{event.id}/add-seats", params: { seats: 50 }, headers: admin_headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq(
        "event" => {
          "id" => event.id,
          "event_code" => event.event_code,
          "name" => event.name,
          "venue" => event.venue,
          "category" => event.category,
          "date_time" => event.date_time.utc.iso8601,
          "ticket_price" => format("%.2f", event.ticket_price),
          "seats_available" => 150
        }
      )
      expect(event.reload.seats_available).to eq(150)
    end
  end

  describe "validation, overflow, and not found handling" do
    it "rejects zero, negative, float, string, boolean, null, nested object, and missing seats" do
      [
        { seats: 0 },
        { seats: -10 },
        { seats: 12.5 },
        { seats: "50" },
        { seats: true },
        { seats: false },
        { seats: nil },
        { seats: { count: 50 } },
        {}
      ].each do |invalid_payload|
        post "/api/events/#{event.id}/add-seats", params: invalid_payload, headers: admin_headers, as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
        expect(event.reload.seats_available).to eq(100)
      end
    end

    it "rejects seat additions that would overflow the integer column limit" do
      event.update!(seats_available: Event::MAX_SEATS - 5)

      post "/api/events/#{event.id}/add-seats", params: { seats: 10 }, headers: admin_headers, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(event.reload.seats_available).to eq(Event::MAX_SEATS - 5)
    end

    it "returns 404 when the event does not exist" do
      post "/api/events/999999/add-seats", params: { seats: 50 }, headers: admin_headers, as: :json

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Event not found")
    end
  end
end

RSpec.describe "POST /api/events/:id/add-seats concurrency", type: :request do
  self.use_transactional_tests = false

  let!(:concurrent_admin) { create(:user, role: "admin") }
  let!(:concurrent_event) { create(:event, seats_available: 100) }
  let(:concurrent_headers) do
    {
      "Authorization" => "Bearer #{JsonWebToken.encode(concurrent_admin)}",
      "Content-Type" => "application/json"
    }
  end

  after do
    Event.where(id: concurrent_event.id).delete_all
    User.where(id: concurrent_admin.id).delete_all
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

  it "serializes simultaneous add-seats requests across independent connections without losing increments" do
    db_name = ActiveRecord::Base.connection.current_database
    first_locked = Queue.new
    release_first = Queue.new
    intercept_mutex = Mutex.new
    first_intercepted = false

    allow_any_instance_of(Event).to receive(:update!).and_wrap_original do |original_update, *args, **kwargs|
      should_pause = intercept_mutex.synchronize do
        next false if first_intercepted

        first_intercepted = true
      end

      if should_pause
        first_locked.push(:locked)
        release_first.pop
      end

      original_update.call(*args, **kwargs)
    end

    first_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/events/#{concurrent_event.id}/add-seats",
        params: { seats: 50 }.to_json,
        headers: concurrent_headers
      )
      session.response.status
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(first_locked.pop).to eq(:locked)

    second_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/events/#{concurrent_event.id}/add-seats",
        params: { seats: 50 }.to_json,
        headers: concurrent_headers
      )
      session.response.status
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    wait_for_locked_backend(db_name)
    release_first.push(:go)

    statuses = [ first_thread.value, second_thread.value ]

    expect(statuses).to eq([ 200, 200 ])
    expect(concurrent_event.reload.seats_available).to eq(200)
  ensure
    release_first&.push(:go)
    first_thread&.join(2)
    second_thread&.join(2)
  end

  it "returns 404 instead of crashing when a concurrent delete removes the event before lock acquisition" do
    db_name = ActiveRecord::Base.connection.current_database
    delete_locked = Queue.new
    release_delete = Queue.new

    allow_any_instance_of(Event).to receive(:destroy).and_wrap_original do |original_destroy|
      destroyed = original_destroy.call
      delete_locked.push(:locked)
      release_delete.pop
      destroyed
    end

    delete_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.delete(
        "/api/events/#{concurrent_event.id}",
        headers: { "Authorization" => concurrent_headers["Authorization"] }
      )
      session.response.status
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(delete_locked.pop).to eq(:locked)

    add_seats_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/events/#{concurrent_event.id}/add-seats",
        params: { seats: 50 }.to_json,
        headers: concurrent_headers
      )
      [ session.response.status, session.response.media_type, session.response.body ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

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
      break if waiting_count.positive?
      raise "Timed out waiting for PostgreSQL lock contention" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      Thread.pass
    end

    release_delete.push(:go)

    expect(delete_thread.value).to eq(204)
    add_seats_status, add_seats_media_type, add_seats_raw_body = add_seats_thread.value
    expect(add_seats_status).to eq(404)
    expect(add_seats_media_type).to eq("application/json")
    expect(JSON.parse(add_seats_raw_body)).to eq("error" => "Event not found")
  end
end
