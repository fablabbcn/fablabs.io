class MachinesController < ThingsController

  before_action :require_login, except: [:index, :show]
  before_action -> { check_user_verification(machines_path) }, only: [:new, :create]
  before_action :require_lab_employee, only: [:new, :edit, :create, :update]
  
  defaults :resource_class => Machine

  def show
    @machine = Machine.includes(:brand,:links).friendly.find(params[:id])
  end

  protected

  def resource
    @machine ||= collection.friendly.find(params[:id])
  end

  def collection
    @machines ||= end_of_association_chain.includes(:brand, :tags).page(params['page']).per(params['per'] || 20)
  end

  private

  def require_lab_employee
    return if current_user.superadmin?
    unless current_user.employees.with_approved_state.exists?
      redirect_to machines_path,
                  notice: "You must be an employee of a lab to add/edit a machine."
    end
  end

end
