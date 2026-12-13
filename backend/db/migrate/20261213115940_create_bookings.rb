class CreateBookings < ActiveRecord::Migration[8.1]
  def change
    create_table :bookings do |t|
      t.references :user, null: false, foreign_key: { on_delete: :restrict }, index: false
      t.references :event, null: false, foreign_key: { on_delete: :restrict }
      t.integer :tickets, null: false
      t.decimal :ticket_price, precision: 10, scale: 2, null: false
      t.decimal :total_price, precision: 15, scale: 2, null: false
      t.datetime :booked_at, null: false
      t.string :status, null: false, default: "confirmed"

      t.timestamps
    end

    add_index :bookings, [ :user_id, :booked_at ]
    add_check_constraint :bookings, "tickets >= 1", name: "bookings_tickets_positive"
    add_check_constraint :bookings, "ticket_price >= 0", name: "bookings_ticket_price_non_negative"
    add_check_constraint :bookings, "total_price >= 0", name: "bookings_total_price_non_negative"
    add_check_constraint :bookings, "status IN ('confirmed', 'cancelled')", name: "bookings_status_check"
  end
end
