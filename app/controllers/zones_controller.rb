class ZonesController < ApplicationController
  before_action :require_active_server!
  before_action :require_operator!, except: %i[index show]

  ZONE_KINDS = %w[Native Master Slave].freeze

  def index
    @query = params[:q].to_s.strip
    @use_regex = ActiveModel::Type::Boolean.new.cast(params[:regex]) || false
    @kind = params[:kind].to_s.strip
    @zones = []
    @total_zones_count = 0
    @connection_error = nil
    @regex_error = nil

    regex, @regex_error = compile_search_matcher(@query, @use_regex)

    begin
      all_zones = Array(pdns_client.list_zones)
      @total_zones_count = all_zones.size
      if @regex_error.nil?
        @zones = all_zones.select do |z|
          matches_q = text_matches?(z["name"], @query, regex)
          matches_kind = @kind.blank? || z["kind"].to_s.casecmp(@kind).zero?
          matches_q && matches_kind
        end.sort_by { |z| z["name"].to_s.downcase }
      end
    rescue Powerdns::Error => e
      @connection_error = e.message
    end
  end

  def show
    @zone = pdns_client.get_zone(params[:id])
    @type_filter = params[:type].to_s.upcase
    @search_filter = params[:q].to_s.strip
    @use_regex = ActiveModel::Type::Boolean.new.cast(params[:regex]) || false
    @sort_column = Powerdns::RrsetSorter.normalize_column(params[:sort])
    @sort_direction = Powerdns::RrsetSorter.normalize_direction(params[:dir])
    @custom_sort = @sort_column != Powerdns::RrsetSorter::DEFAULT_COLUMN ||
                   @sort_direction != Powerdns::RrsetSorter::DEFAULT_DIRECTION
    @active_tab = params[:tab].presence || "records"
    @templates = RecordTemplate.ordered
    @allowed_record_types = AppSetting.allowed_record_types
    @pending_ptr_creations = Array(session[:pending_ptr_creations])
    @pending_ptr_deletions = Array(session[:pending_ptr_deletions])
    @regex_error = nil

    regex, @regex_error = compile_search_matcher(@search_filter, @use_regex)
    all_rrsets = Array(@zone["rrsets"])
    @total_rrsets_count = all_rrsets.size

    @rrsets = if @regex_error.present?
      []
    else
      filtered = all_rrsets.select do |rrset|
        matches_type = @type_filter.blank? || rrset["type"].to_s.upcase == @type_filter
        relative = Powerdns::RecordNormalizer.relative_name(rrset["name"], @zone["name"])
        matches_q = @search_filter.blank? ||
                    text_matches?(rrset["name"], @search_filter, regex) ||
                    text_matches?(relative, @search_filter, regex) ||
                    Array(rrset["records"]).any? { |r| text_matches?(r["content"], @search_filter, regex) }
        matches_type && matches_q
      end

      Powerdns::RrsetSorter.call(
        filtered,
        zone_name: @zone["name"],
        column: @sort_column,
        direction: @sort_direction
      )
    end
  rescue Powerdns::NotFoundError
    redirect_to zones_path, alert: "Zone '#{params[:id]}' was not found."
  rescue Powerdns::Error => e
    redirect_to zones_path, alert: e.message
  end

  def new
    @templates = RecordTemplate.ordered
    @zone_form = {
      name: "",
      kind: "Native",
      nameservers: active_server.default_nameservers_text,
      masters: "",
      soa_edit_api: active_server.default_soa_edit_api,
      record_template_id: nil
    }
  end

  def create
    @templates = RecordTemplate.ordered
    name = Powerdns::RecordNormalizer.normalize_zone_name(params[:name])
    kind = params[:kind].presence || "Native"
    nameservers = params[:nameservers].to_s.split(/[\r\n,]+/).map(&:strip).reject(&:blank?)
    masters = params[:masters].to_s.split(/[\r\n,]+/).map(&:strip).reject(&:blank?)
    soa_edit_api = params[:soa_edit_api].presence || active_server.default_soa_edit_api

    payload = {
      "name" => name,
      "kind" => kind,
      "soa_edit_api" => soa_edit_api
    }
    if kind.casecmp("Slave").zero?
      payload["masters"] = masters
      payload["nameservers"] = []
    else
      payload["nameservers"] = nameservers
    end

    template = params[:record_template_id].present? ? RecordTemplate.find_by(id: params[:record_template_id]) : nil

    created = pdns_mutator.create_zone(payload, template: template)
    zone_id = created.is_a?(Hash) ? (created["id"] || name) : name
    redirect_to zone_path(zone_id), notice: "Zone '#{name}' created successfully."
  rescue Powerdns::Error => e
    flash.now[:alert] = e.message
    @zone_form = {
      name: params[:name],
      kind: kind,
      nameservers: params[:nameservers],
      masters: params[:masters],
      soa_edit_api: soa_edit_api,
      record_template_id: params[:record_template_id]
    }
    render :new, status: :unprocessable_entity
  end

  def update
    kind = params[:kind].presence || "Native"
    masters = params[:masters].to_s.split(/[\r\n,]+/).map(&:strip).reject(&:blank?)
    payload = {
      "kind" => kind,
      "soa_edit_api" => params[:soa_edit_api].presence || "DEFAULT",
      "dnssec" => ActiveModel::Type::Boolean.new.cast(params[:dnssec]) || false,
      "account" => params[:account].to_s
    }
    payload["masters"] = masters if kind.casecmp("Slave").zero? || masters.any?

    pdns_mutator.update_zone_settings(params[:id], payload)
    redirect_to zone_path(params[:id], tab: "settings"), notice: "Zone settings updated."
  rescue Powerdns::Error => e
    redirect_to zone_path(params[:id], tab: "settings"), alert: e.message
  end

  def destroy
    expected = Powerdns::RecordNormalizer.normalize_zone_name(params[:id])
    confirmed = Powerdns::RecordNormalizer.normalize_zone_name(params[:confirm_domain])

    if confirmed != expected
      redirect_back fallback_location: zones_path, alert: "Domain confirmation did not match '#{expected}'."
      return
    end

    pdns_mutator.delete_zone(params[:id])
    redirect_to zones_path, notice: "Zone '#{expected}' deleted."
  rescue Powerdns::Error => e
    redirect_to zones_path, alert: e.message
  end

  def notify
    result = pdns_mutator.notify_zone(params[:id])
    redirect_back fallback_location: zone_path(params[:id]), notice: "NOTIFY sent: #{result.is_a?(Hash) ? result['result'] : 'OK'}"
  rescue Powerdns::Error => e
    redirect_back fallback_location: zone_path(params[:id]), alert: e.message
  end

  def axfr_retrieve
    result = pdns_mutator.axfr_retrieve(params[:id])
    redirect_back fallback_location: zone_path(params[:id]), notice: "AXFR Retrieve: #{result.is_a?(Hash) ? result['result'] : 'OK'}"
  rescue Powerdns::Error => e
    redirect_back fallback_location: zone_path(params[:id]), alert: e.message
  end

  def rectify
    result = pdns_mutator.rectify_zone(params[:id])
    redirect_back fallback_location: zone_path(params[:id]), notice: "Rectify: #{result.is_a?(Hash) ? result['result'] : 'OK'}"
  rescue Powerdns::Error => e
    redirect_back fallback_location: zone_path(params[:id]), alert: e.message
  end

  def template_preview
    @zone = pdns_client.get_zone(params[:id])
    @template = RecordTemplate.includes(:record_template_items).find(params[:record_template_id])
    @diff = Powerdns::TemplateDiff.new(zone: @zone, template: @template)
    render partial: "zones/template_diff_preview", locals: { zone: @zone, template: @template, diff: @diff }
  rescue ActiveRecord::RecordNotFound
    render html: helpers.tag.p("Template not found.", class: "text-sm text-rose-600")
  rescue Powerdns::Error => e
    render html: helpers.tag.p(e.message, class: "text-sm text-rose-600")
  end

  def apply_template
    template = RecordTemplate.includes(:record_template_items).find(params[:record_template_id])
    pdns_mutator.apply_template(params[:id], template)
    redirect_to zone_path(params[:id]), notice: "Template '#{template.name}' applied to #{params[:id]}."
  rescue ActiveRecord::RecordNotFound
    redirect_to zone_path(params[:id], tab: "template"), alert: "Please select a valid template."
  rescue Powerdns::Error => e
    redirect_to zone_path(params[:id], tab: "template"), alert: e.message
  end

  def create_ptr_zone
    pending = Array(session[:pending_ptr_creations])
    reverse_zone = params[:reverse_zone].to_s
    entry = pending.find { |item| item["reverse_zone"] == reverse_zone }

    if entry.nil?
      redirect_to zone_path(params[:id]), alert: "No pending PTR creation found for '#{reverse_zone}'."
      return
    end

    Powerdns::PtrSync.new(mutator: pdns_mutator).create_reverse_zone_and_ptrs(
      reverse_zone: entry["reverse_zone"],
      ptrs: entry["ptrs"]
    )

    remaining = pending.reject { |item| item["reverse_zone"] == reverse_zone }
    session[:pending_ptr_creations] = remaining.presence

    ptr_count = Array(entry["ptrs"]).size
    redirect_to zone_path(params[:id]),
      notice: "Created reverse zone '#{entry['reverse_zone']}' and added #{ptr_count} PTR #{'record'.pluralize(ptr_count)}."
  rescue Powerdns::Error => e
    redirect_to zone_path(params[:id]), alert: e.message
  end

  def dismiss_ptr_prompt
    if params[:reverse_zone].present?
      remaining = Array(session[:pending_ptr_creations]).reject { |item| item["reverse_zone"] == params[:reverse_zone] }
      session[:pending_ptr_creations] = remaining.presence
    else
      session.delete(:pending_ptr_creations)
    end
    redirect_to zone_path(params[:id])
  end

  def delete_ptr_records
    pending = Array(session[:pending_ptr_deletions])
    reverse_zone = params[:reverse_zone].to_s
    entry = pending.find { |item| item["reverse_zone"] == reverse_zone }

    if entry.nil?
      redirect_to zone_path(params[:id]), alert: "No pending PTR deletion found for '#{reverse_zone}'."
      return
    end

    deleted_count = Powerdns::PtrSync.new(mutator: pdns_mutator).delete_ptrs(
      reverse_zone: entry["reverse_zone"],
      ptrs: entry["ptrs"]
    )

    remaining = pending.reject { |item| item["reverse_zone"] == reverse_zone }
    session[:pending_ptr_deletions] = remaining.presence

    notice = if deleted_count > 0
      "Deleted #{deleted_count} PTR #{'record'.pluralize(deleted_count)} from '#{entry['reverse_zone']}'."
    else
      "No matching PTR records remained in '#{entry['reverse_zone']}'."
    end

    redirect_to zone_path(params[:id]), notice: notice
  rescue Powerdns::Error => e
    redirect_to zone_path(params[:id]), alert: e.message
  end

  def dismiss_ptr_delete_prompt
    if params[:reverse_zone].present?
      remaining = Array(session[:pending_ptr_deletions]).reject { |item| item["reverse_zone"] == params[:reverse_zone] }
      session[:pending_ptr_deletions] = remaining.presence
    else
      session.delete(:pending_ptr_deletions)
    end
    redirect_to zone_path(params[:id])
  end

  private

  def compile_search_matcher(query, use_regex)
    return [ nil, nil ] if query.blank? || !use_regex

    [ Regexp.new(query, Regexp::IGNORECASE, timeout: 0.2), nil ]
  rescue RegexpError => e
    [ nil, "Invalid regular expression: #{e.message}" ]
  end

  def text_matches?(text, query, regex)
    return true if query.blank?

    if regex
      regex.match?(text.to_s)
    else
      text.to_s.downcase.include?(query.downcase)
    end
  rescue Regexp::TimeoutError
    false
  end
end
