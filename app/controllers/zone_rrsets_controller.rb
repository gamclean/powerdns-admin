class ZoneRrsetsController < ApplicationController
  before_action :require_active_server!
  before_action :require_operator!

  def new
    @zone_id = params[:zone_id]
    @zone = pdns_client.get_zone(@zone_id)
    @allowed_record_types = AppSetting.allowed_record_types
    @rrset = {
      "name" => "",
      "type" => @allowed_record_types.first || "A",
      "ttl" => AppSetting.default_ttl,
      "records" => [ { "content" => "", "disabled" => false } ],
      "comments" => []
    }
  end

  def create
    @zone_id = params[:zone_id]
    rrset_payload = build_rrset_payload(changetype: "REPLACE")
    pdns_mutator.patch_rrsets(@zone_id, [ rrset_payload ])

    notice_parts = [ "RRset #{rrset_payload['name']} [#{rrset_payload['type']}] saved." ]
    handle_ptr_sync!(rrset_payload, notice_parts)

    redirect_to zone_path(@zone_id), notice: notice_parts.join(" ")
  rescue Powerdns::Error => e
    @zone = safe_fetch_zone(@zone_id)
    @allowed_record_types = AppSetting.allowed_record_types
    @rrset = rrset_payload || {}
    @error_message = e.message
    render :new, status: :unprocessable_entity
  end

  def edit
    @zone_id = params[:zone_id]
    @zone = pdns_client.get_zone(@zone_id)
    @allowed_record_types = AppSetting.allowed_record_types
    name = params[:name]
    type = params[:type].to_s.upcase
    @rrset = Array(@zone["rrsets"]).find { |r| r["name"] == name && r["type"] == type }

    if @rrset.nil?
      redirect_to zone_path(@zone_id), alert: "RRset not found."
    end
  end

  def update
    @zone_id = params[:zone_id]
    rrset_payload = build_rrset_payload(changetype: "REPLACE")
    pdns_mutator.patch_rrsets(@zone_id, [ rrset_payload ])

    notice_parts = [ "RRset #{rrset_payload['name']} [#{rrset_payload['type']}] updated." ]
    handle_ptr_sync!(rrset_payload, notice_parts)

    redirect_to zone_path(@zone_id), notice: notice_parts.join(" ")
  rescue Powerdns::Error => e
    @zone = safe_fetch_zone(@zone_id)
    @allowed_record_types = AppSetting.allowed_record_types
    @rrset = rrset_payload || {}
    @error_message = e.message
    render :edit, status: :unprocessable_entity
  end

  def destroy
    @zone_id = params[:zone_id]
    name = params[:name]
    type = params[:type].to_s.upcase

    existing_rrset = fetch_existing_rrset(@zone_id, name, type) if %w[A AAAA].include?(type)

    pdns_mutator.patch_rrsets(@zone_id, [
      { "name" => name, "type" => type, "changetype" => "DELETE" }
    ])

    handle_ptr_deletion_prompt!(existing_rrset) if existing_rrset

    redirect_to zone_path(@zone_id), notice: "RRset #{name} [#{type}] deleted."
  rescue Powerdns::Error => e
    redirect_to zone_path(@zone_id), alert: e.message
  end

  private

  def fetch_existing_rrset(zone_id, name, type)
    zone = safe_fetch_zone(zone_id)
    normalized_name = Powerdns::RecordNormalizer.normalize_record_name(name, zone["name"] || zone_id)
    Array(zone["rrsets"]).find do |r|
      r["type"].to_s.upcase == type &&
        Powerdns::RecordNormalizer.normalize_zone_name(r["name"]) == normalized_name
    end
  end

  def handle_ptr_deletion_prompt!(existing_rrset)
    forward_fqdn = Powerdns::RecordNormalizer.normalize_record_name(existing_rrset["name"], @zone_id)
    matches = Powerdns::PtrSync.new(mutator: pdns_mutator).find_existing_ptrs(
      forward_fqdn: forward_fqdn,
      record_type: existing_rrset["type"],
      records: existing_rrset["records"]
    )
    session[:pending_ptr_deletions] = matches if matches.any?
  rescue Powerdns::Error
    nil
  end

  def handle_ptr_sync!(rrset_payload, notice_parts)
    sync_requested = params.key?(:sync_ptr) ? ActiveModel::Type::Boolean.new.cast(params[:sync_ptr]) : true
    return unless sync_requested
    return unless %w[A AAAA].include?(rrset_payload["type"])

    forward_fqdn = Powerdns::RecordNormalizer.normalize_record_name(rrset_payload["name"], @zone_id)
    result = Powerdns::PtrSync.new(mutator: pdns_mutator).sync(
      forward_fqdn: forward_fqdn,
      record_type: rrset_payload["type"],
      ttl: rrset_payload["ttl"],
      records: rrset_payload["records"]
    )

    if result.created.any?
      created_list = result.created.map { |c| "#{c[:ptr_name]} in #{c[:reverse_zone]}" }.join(", ")
      notice_parts << "PTR synced: #{created_list}."
    end

    if result.missing_zones.any?
      session[:pending_ptr_creations] = result.missing_zones
    end
  end

  def safe_fetch_zone(zone_id)
    pdns_client.get_zone(zone_id)
  rescue Powerdns::Error
    { "id" => zone_id, "name" => zone_id }
  end

  def build_rrset_payload(changetype:)
    records_param = params[:records]
    record_entries = if records_param.respond_to?(:values)
      records_param.values
    else
      Array(records_param)
    end

    raw_records = record_entries.map do |rec|
      content = rec[:content].to_s.strip
      next if content.blank?
      {
        "content" => content,
        "disabled" => ActiveModel::Type::Boolean.new.cast(rec[:disabled]) || false
      }
    end.compact

    comments = []
    if params[:comment].present?
      comments << {
        "content" => params[:comment].to_s.strip,
        "account" => current_user.email_address
      }
    end

    {
      "name" => params[:name].to_s.strip,
      "type" => params[:type].to_s.strip.upcase,
      "ttl" => params[:ttl].to_i,
      "changetype" => changetype,
      "records" => raw_records,
      "comments" => comments
    }
  end
end
