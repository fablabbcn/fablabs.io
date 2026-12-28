class Brand < ActiveRecord::Base

  include Authority::Abilities
  self.authorizer_name = 'ThingAuthorizer'

  validates_presence_of :name

  def to_s
    name
  end

  private

  def self.ransackable_attributes(auth_object = nil)
    ["id", "name", "description", "created_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    []
  end

end
