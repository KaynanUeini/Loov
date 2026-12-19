# Convite de atendente passa a expirar em 48h e ser de uso único:
# expires_at marca o prazo e used_at marca o aceite (link não reutilizável).
class ConviteAtendenteExpiraEUsoUnico < ActiveRecord::Migration[7.1]
  def up
    add_column :attendant_invitations, :expires_at, :datetime
    add_column :attendant_invitations, :used_at, :datetime

    convites = Class.new(ActiveRecord::Base) { self.table_name = "attendant_invitations" }
    convites.reset_column_information
    convites.find_each do |convite|
      if convite.status == "accepted"
        convite.update_columns(used_at: convite.updated_at || convite.created_at)
      elsif convite.status == "pending" && convite.created_at
        convite.update_columns(expires_at: convite.created_at + 48.hours)
      end
    end
  end

  def down
    remove_column :attendant_invitations, :used_at
    remove_column :attendant_invitations, :expires_at
  end
end
