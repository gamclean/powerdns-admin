class RecordTemplatesController < ApplicationController
  before_action :require_operator!, except: %i[index show]
  before_action :set_template, only: %i[show edit update destroy]

  def index
    @templates = RecordTemplate.includes(:record_template_items).ordered
  end

  def show
  end

  def new
    @template = RecordTemplate.new
    @template.record_template_items.build(name: "@", record_type: "A", ttl: AppSetting.default_ttl)
  end

  def create
    @template = RecordTemplate.new(template_params)
    if @template.save
      record_app_audit!(
        action: "template.create",
        target_type: "RecordTemplate",
        target_identifier: @template.name,
        after_state: template_snapshot(@template)
      )
      redirect_to templates_path, notice: "Template '#{@template.name}' created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @template.record_template_items.build(ttl: AppSetting.default_ttl) if @template.record_template_items.empty?
  end

  def update
    before = template_snapshot(@template)
    if @template.update(template_params)
      record_app_audit!(
        action: "template.update",
        target_type: "RecordTemplate",
        target_identifier: @template.name,
        before_state: before,
        after_state: template_snapshot(@template)
      )
      redirect_to templates_path, notice: "Template '#{@template.name}' updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    name = @template.name
    before = template_snapshot(@template)
    @template.destroy!
    record_app_audit!(
      action: "template.delete",
      target_type: "RecordTemplate",
      target_identifier: name,
      before_state: before
    )
    redirect_to templates_path, notice: "Template '#{name}' deleted."
  end

  private

  def set_template
    @template = RecordTemplate.includes(:record_template_items).find(params[:id])
  end

  def template_params
    params.require(:record_template).permit(
      :name,
      :description,
      record_template_items_attributes: %i[id name record_type ttl content priority disabled _destroy]
    )
  end

  def template_snapshot(template)
    {
      name: template.name,
      description: template.description,
      items: template.record_template_items.map { |i| i.slice(:name, :record_type, :ttl, :content, :priority, :disabled) }
    }
  end
end
