# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_13_124207) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "bookings", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "event_id", null: false
    t.integer "tickets", null: false
    t.decimal "ticket_price", precision: 10, scale: 2, null: false
    t.decimal "total_price", precision: 20, scale: 2, null: false
    t.datetime "booked_at", null: false
    t.string "status", default: "confirmed", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_bookings_on_event_id"
    t.index ["user_id", "booked_at"], name: "index_bookings_on_user_id_and_booked_at"
    t.check_constraint "status::text = ANY (ARRAY['confirmed'::character varying::text, 'cancelled'::character varying::text])", name: "bookings_status_check"
    t.check_constraint "ticket_price >= 0::numeric", name: "bookings_ticket_price_non_negative"
    t.check_constraint "tickets >= 1", name: "bookings_tickets_positive"
    t.check_constraint "total_price >= 0::numeric", name: "bookings_total_price_non_negative"
  end

  create_table "events", force: :cascade do |t|
    t.string "event_code", null: false
    t.string "name", null: false
    t.string "venue", null: false
    t.string "category", null: false
    t.datetime "date_time", null: false
    t.decimal "ticket_price", precision: 10, scale: 2, null: false
    t.integer "seats_available", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((event_code)::text)", name: "index_events_on_lower_event_code", unique: true
    t.index ["date_time"], name: "index_events_on_date_time"
    t.check_constraint "seats_available >= 0", name: "events_seats_available_non_negative"
    t.check_constraint "ticket_price >= 0::numeric", name: "events_ticket_price_non_negative"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "password_digest", null: false
    t.string "role", default: "user", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((email)::text)", name: "index_users_on_lower_email", unique: true
    t.check_constraint "role::text = ANY (ARRAY['user'::character varying::text, 'admin'::character varying::text])", name: "users_role_check"
  end

  add_foreign_key "bookings", "events", on_delete: :restrict
  add_foreign_key "bookings", "users", on_delete: :restrict
end
