class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.string :event_code, null: false
      t.string :name, null: false
      t.string :venue, null: false
      t.string :category, null: false
      t.datetime :date_time, null: false
      t.decimal :ticket_price, precision: 10, scale: 2, null: false
      t.integer :seats_available, null: false

      t.timestamps
    end

    add_index :events, "LOWER(event_code)", unique: true, name: "index_events_on_lower_event_code"
    add_index :events, :date_time
    add_check_constraint :events, "ticket_price >= 0", name: "events_ticket_price_non_negative"
    add_check_constraint :events, "seats_available >= 0", name: "events_seats_available_non_negative"
  end
end
