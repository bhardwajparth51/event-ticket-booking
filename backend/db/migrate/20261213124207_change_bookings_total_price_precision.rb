class ChangeBookingsTotalPricePrecision < ActiveRecord::Migration[8.1]
  def up
    change_column :bookings, :total_price, :decimal, precision: 20, scale: 2, null: false
  end

  def down
    change_column :bookings, :total_price, :decimal, precision: 15, scale: 2, null: false
  end
end
