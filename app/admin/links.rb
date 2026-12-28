ActiveAdmin.register Link do

  permit_params :url, :description, :linkable_id, :linkable_type

  index do
    selectable_column
    id_column
    column :url do |link|
      link_to link.url, link.url, target: "_blank"
    end
    column :description
    column "Linked Model", :linkable_type
    column "Linked entity" do |link|
      if link.linkable
        begin
          link_to link.linkable.to_s, send(:"admin_#{link.linkable_type.underscore}_path", link.linkable)
        rescue StandardError
          link.linkable.to_s
        end
      else
        status_tag "none"
      end
    end
    actions
  end

  filter :url
  filter :description
  filter :linkable_type, as: :select, collection: proc { Link.distinct.pluck(:linkable_type) }
  filter :created_at

  form do |f|
    f.inputs do
      f.input :url
      f.input :description
    end
    f.actions
  end

end
