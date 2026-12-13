require "rails_helper"

RSpec.describe "PUT /api/events/:id", type: :request do
  let(:admin) { create(:user, role: "admin") }
  let(:user) { create(:user, role: "user") }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let!(:event) do
    create(
      :event,
      event_code: "CONF2027",
      name: "Original Name",
      venue: "Original Venue",
      category: "Conference",
      ticket_price: BigDecimal("1000.00"),
      seats_available: 100
    )
  end

  describe "authorization" do
    it "returns 401 when unauthenticated" do
      put "/api/events/#{event.id}", params: { name: "Updated Name" }, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
      expect(event.reload.name).to eq("Original Name")
    end

    it "returns 403 for a non-admin user" do
      put "/api/events/#{event.id}", params: { name: "Updated Name" }, headers: user_headers, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
      expect(event.reload.name).to eq("Original Name")
    end
  end

  describe "admin updates" do
    it "updates permitted attributes partially and returns 200" do
      put "/api/events/#{event.id}",
          params: { venue: "Mumbai Hall", ticket_price: "1250.50" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        "event" => {
          "id" => event.id,
          "event_code" => "CONF2027",
          "name" => "Original Name",
          "venue" => "Mumbai Hall",
          "category" => "Conference",
          "date_time" => event.date_time.utc.iso8601,
          "ticket_price" => "1250.50",
          "seats_available" => 100
        }
      )
      expect(event.reload.venue).to eq("Mumbai Hall")
      expect(event.ticket_price).to eq(BigDecimal("1250.50"))
    end

    it "accepts the maximum decimal(10, 2) ticket_price boundary" do
      put "/api/events/#{event.id}",
          params: { ticket_price: "99999999.99" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("event", "ticket_price")).to eq("99999999.99")
      expect(event.reload.ticket_price).to eq(BigDecimal("99999999.99"))
    end

    it "ignores protected database-managed fields like id, created_at, and updated_at" do
      original_created_at = event.created_at

      put "/api/events/#{event.id}",
          params: {
            id: 999_999,
            created_at: "2000-01-01T00:00:00Z",
            updated_at: "2000-01-01T00:00:00Z",
            name: "Safe Name"
          },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("event", "id")).to eq(event.id)
      expect(event.reload.name).to eq("Safe Name")
      expect(event.created_at.to_i).to eq(original_created_at.to_i)
      expect(event.updated_at).to be > Time.utc(2020, 1, 1)
    end
  end

  describe "validation and not found handling" do
    it "rejects duplicate event_code without partially persisting other updated fields" do
      create(:event, event_code: "OTHER2027")

      put "/api/events/#{event.id}",
          params: { name: "Should Not Persist", event_code: "other2027" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(event.reload.name).to eq("Original Name")
      expect(event.event_code).to eq("CONF2027")
    end

    it "rejects invalid partial updates without mutating the record" do
      original_date_time = event.date_time

      [
        { name: "Changed Name", ticket_price: "-5.00" },
        { name: "Changed Name", ticket_price: "100000000.00" },
        { name: "Changed Name", ticket_price: "abc" },
        { name: "Changed Name", ticket_price: true },
        { name: "Changed Name", ticket_price: { amount: "10.00" } },
        { name: "Changed Name", date_time: "not-a-date" },
        { name: "Changed Name", date_time: 12345 },
        { name: "Changed Name", seats_available: "50" },
        { name: "Changed Name", seats_available: 12.5 },
        { event_code: "CONF\x002027" },
        { name: "Music\x00Festival" },
        { venue: "Delhi\x00Hall" },
        { category: "Tech\x00" }
      ].each do |invalid_payload|
        put "/api/events/#{event.id}",
            params: invalid_payload,
            headers: admin_headers,
            as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
        expect(event.reload.name).to eq("Original Name")
        expect(event.ticket_price).to eq(BigDecimal("1000.00"))
        expect(event.seats_available).to eq(100)
        expect(event.date_time.to_i).to eq(original_date_time.to_i)
      end
    end

    it "returns 404 when the event does not exist" do
      put "/api/events/999999",
          params: { name: "Missing" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Event not found")
    end
  end
end

RSpec.describe "PUT /api/events/:id concurrency", type: :request do
  self.use_transactional_tests = false

  let!(:admin) { create(:user, role: "admin") }
  let!(:buyer) { create(:user, role: "user") }
  let!(:concurrent_event) { create(:event, venue: "Original Venue", seats_available: 10) }
  let(:admin_headers) do
    {
      "Authorization" => "Bearer #{JsonWebToken.encode(admin)}",
      "Content-Type" => "application/json"
    }
  end
  let(:buyer_headers) do
    {
      "Authorization" => "Bearer #{JsonWebToken.encode(buyer)}",
      "Content-Type" => "application/json"
    }
  end

  after do
    Booking.where(event_id: concurrent_event.id).delete_all
    Event.where(id: concurrent_event.id).delete_all
    User.where(id: [ admin.id, buyer.id ]).delete_all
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

  it "returns 404 when a concurrent delete removes the event before update acquires the lock" do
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
        headers: { "Authorization" => admin_headers["Authorization"] }
      )
      session.response.status
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(delete_locked.pop).to eq(:locked)

    update_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.put(
        "/api/events/#{concurrent_event.id}",
        params: { name: "Updated After Delete" }.to_json,
        headers: admin_headers
      )
      [ session.response.status, JSON.parse(session.response.body) ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    wait_for_locked_backend(db_name)
    release_delete.push(:go)

    expect(delete_thread.value).to eq(204)
    update_status, update_body = update_thread.value
    expect(update_status).to eq(404)
    expect(update_body).to eq("error" => "Event not found")
    expect(Event.exists?(concurrent_event.id)).to be(false)
  end

  it "coordinates with concurrent booking so updated response and persisted seats reflect committed mutations" do
    db_name = ActiveRecord::Base.connection.current_database
    book_locked = Queue.new
    release_book = Queue.new

    allow(Booking).to receive(:create!).and_wrap_original do |original_create, *args, **kwargs|
      created = original_create.call(*args, **kwargs)
      book_locked.push(:locked)
      release_book.pop
      created
    end

    book_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/events/#{concurrent_event.id}/book",
        params: { tickets: 3 }.to_json,
        headers: buyer_headers
      )
      session.response.status
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(book_locked.pop).to eq(:locked)

    update_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.put(
        "/api/events/#{concurrent_event.id}",
        params: { venue: "Updated Venue" }.to_json,
        headers: admin_headers
      )
      [ session.response.status, JSON.parse(session.response.body) ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    wait_for_locked_backend(db_name)
    release_book.push(:go)

    expect(book_thread.value).to eq(201)
    update_status, update_body = update_thread.value
    expect(update_status).to eq(200)
    expect(update_body.dig("event", "venue")).to eq("Updated Venue")
    expect(update_body.dig("event", "seats_available")).to eq(7)
    expect(concurrent_event.reload.venue).to eq("Updated Venue")
    expect(concurrent_event.seats_available).to eq(7)
  end
end
