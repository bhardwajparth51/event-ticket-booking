require "rails_helper"

RSpec.describe "DELETE /api/events/:id", type: :request do
  let(:admin) { create(:user, role: "admin") }
  let(:user) { create(:user, role: "user") }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let!(:event) { create(:event) }

  describe "authorization" do
    it "returns 401 when unauthenticated" do
      expect {
        delete "/api/events/#{event.id}"
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
    end

    it "returns 403 for a non-admin user" do
      expect {
        delete "/api/events/#{event.id}", headers: user_headers
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
    end
  end

  describe "admin deletion" do
    it "deletes the event and returns 204 No Content" do
      expect {
        delete "/api/events/#{event.id}", headers: admin_headers
      }.to change(Event, :count).by(-1)

      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
      expect(Event.find_by(id: event.id)).to be_nil
    end

    it "returns 404 when the event does not exist" do
      delete "/api/events/999999", headers: admin_headers

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Event not found")
    end

    it "returns 422 and preserves the event and booking when bookings exist" do
      booking = create(:booking, event: event)

      expect {
        delete "/api/events/#{event.id}", headers: admin_headers
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(Booking.exists?(booking.id)).to be(true)
    end
  end
end

RSpec.describe "DELETE /api/events/:id concurrency with POST /api/events/:id/book", type: :request do
  self.use_transactional_tests = false

  let!(:admin) { create(:user, role: "admin") }
  let!(:buyer) { create(:user, role: "user") }
  let!(:concurrent_event) { create(:event, seats_available: 5) }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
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

  it "rejects deletion with 422 when booking acquires the event lock first" do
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
        params: { tickets: 2 }.to_json,
        headers: buyer_headers
      )
      [ session.response.status, JSON.parse(session.response.body) ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(book_locked.pop).to eq(:locked)

    delete_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.delete("/api/events/#{concurrent_event.id}", headers: admin_headers)
      body = session.response.body.present? ? JSON.parse(session.response.body) : nil
      [ session.response.status, body ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    wait_for_locked_backend(db_name)
    release_book.push(:go)

    book_status, book_body = book_thread.value
    delete_status, delete_body = delete_thread.value

    expect(book_status).to eq(201)
    expect(book_body.dig("booking", "tickets")).to eq(2)
    expect(delete_status).to eq(422)
    expect(delete_body["errors"]).to be_present
    expect(Event.exists?(concurrent_event.id)).to be(true)
    expect(concurrent_event.reload.seats_available).to eq(3)
    expect(Booking.where(event_id: concurrent_event.id).count).to eq(1)
  end

  it "returns 404 to booking when deletion acquires the event lock first" do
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
      session.delete("/api/events/#{concurrent_event.id}", headers: admin_headers)
      body = session.response.body.present? ? JSON.parse(session.response.body) : nil
      [ session.response.status, body ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    expect(delete_locked.pop).to eq(:locked)

    book_thread = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.post(
        "/api/events/#{concurrent_event.id}/book",
        params: { tickets: 2 }.to_json,
        headers: buyer_headers
      )
      [ session.response.status, JSON.parse(session.response.body) ]
    ensure
      ActiveRecord::Base.connection_handler.clear_active_connections!
    end

    wait_for_locked_backend(db_name)
    release_delete.push(:go)

    delete_status, delete_body = delete_thread.value
    book_status, book_body = book_thread.value

    expect(delete_status).to eq(204)
    expect(delete_body).to be_nil
    expect(book_status).to eq(404)
    expect(book_body).to eq("error" => "Event not found")
    expect(Event.exists?(concurrent_event.id)).to be(false)
    expect(Booking.where(event_id: concurrent_event.id).count).to eq(0)
  end
end
