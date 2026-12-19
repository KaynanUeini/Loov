class RotacionaSenhasSemeadas < ActiveRecord::Migration[7.1]
  def up
    emails = %w[kaynan_alves@hotmail.com dono@lavacar.com bom@loovdemo.com mediano@loovdemo.com ruim@loovdemo.com]
    User.where(email: emails).find_each do |u|
      senha = SecureRandom.hex(24)
      u.password = senha
      u.password_confirmation = senha
      u.save!
    end
    User.where(role: "owner").where("email LIKE ? OR email LIKE ?", "%demo%", "%@lavacar.com").find_each do |u|
      senha = SecureRandom.hex(24)
      u.password = senha
      u.password_confirmation = senha
      u.save!
    end
  end

  def down
    # irreversível de propósito: senhas antigas estavam vazadas
  end
end
