class Link < ActiveRecord::Base
  belongs_to :linkable, polymorphic: true, touch: true
  # validates_presence_of :lab
  validates_presence_of :url
  validates_uniqueness_of :url, scope: [:linkable_id, :linkable_type]
  validates_format_of :url, with: URI::regexp(%w(http https))
  before_validation :add_http

  scope :twitter_urls, -> { where("url ~* 'twitter.com/'").map(&:url) }

private

  def add_http
    self.url = "http://#{url}" if url.present? and !url.match(/^http/)
  end

  def self.ransackable_attributes(auth_object = nil)
    ["id", "url", "description", "linkable_id", "linkable_type", "updated_at", "created_at"]
  end

  def self.ransackable_associations(auth_object = nil)
    ["linkable"]
  end

end
