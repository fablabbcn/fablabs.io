ActiveAdmin.register Thing do

  permit_params :name, :description, :brand_id, :type, :inventory_item, :slug,
                :ancestry

  index do
    selectable_column
    id_column
    column :name
    column :brand
    column :description
    column :type
    column :inventory_item, as: :string
    column :slug
    column :ancestry
    actions
  end

  filter :name
  filter :description
  filter :type, as: :select, collection: proc { Thing.distinct.pluck(:type).compact }
  filter :brand
  filter :slug
  filter :created_at

  form do |f|
    f.inputs do
      f.input :name
      f.input :description
      f.input :type
      f.input :inventory_item
    end
    f.actions
  end

end
