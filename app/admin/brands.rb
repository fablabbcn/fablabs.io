ActiveAdmin.register Brand do

  permit_params :name, :description

  index do
    selectable_column
    id_column
    column :name 
    column :description
    actions
  end

  filter :name
  filter :description
  filter :created_at
  
end
