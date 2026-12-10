class Operator < ApplicationRecord
  has_secure_password

  before_validation :normalize_login_id

  validates :login_id, presence: true,
                       uniqueness: { case_sensitive: false },
                       length: { in: 3..32 }
  validates :password, length: { minimum: 10 }, on: :create, allow_nil: true

  private

  def normalize_login_id
    self.login_id = login_id.to_s.strip.downcase
  end
end
