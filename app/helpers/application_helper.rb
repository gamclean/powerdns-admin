module ApplicationHelper
  RECORD_TYPE_BADGE_CLASSES = {
    "A" => "bg-blue-100 text-blue-800 border-blue-200",
    "AAAA" => "bg-indigo-100 text-indigo-800 border-indigo-200",
    "CNAME" => "bg-purple-100 text-purple-800 border-purple-200",
    "MX" => "bg-amber-100 text-amber-800 border-amber-200",
    "TXT" => "bg-emerald-100 text-emerald-800 border-emerald-200",
    "NS" => "bg-cyan-100 text-cyan-800 border-cyan-200",
    "SOA" => "bg-slate-200 text-slate-800 border-slate-300",
    "SRV" => "bg-rose-100 text-rose-800 border-rose-200",
    "PTR" => "bg-teal-100 text-teal-800 border-teal-200",
    "CAA" => "bg-orange-100 text-orange-800 border-orange-200"
  }.freeze

  KIND_BADGE_CLASSES = {
    "Native" => "bg-slate-100 text-slate-700 border-slate-200",
    "Master" => "bg-blue-100 text-blue-700 border-blue-200",
    "Primary" => "bg-blue-100 text-blue-700 border-blue-200",
    "Slave" => "bg-amber-100 text-amber-700 border-amber-200",
    "Secondary" => "bg-amber-100 text-amber-700 border-amber-200"
  }.freeze

  def record_type_badge_class(type)
    RECORD_TYPE_BADGE_CLASSES.fetch(type.to_s.upcase, "bg-gray-100 text-gray-800 border-gray-200")
  end

  def zone_kind_badge_class(kind)
    KIND_BADGE_CLASSES.fetch(kind.to_s, "bg-gray-100 text-gray-700 border-gray-200")
  end

  def nav_link_class(active)
    if active
      "flex items-center gap-3 rounded-lg bg-slate-800 px-3 py-2 text-sm font-medium text-white"
    else
      "flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium text-slate-300 hover:bg-slate-800/60 hover:text-white transition"
    end
  end

  def relative_record_name(fqdn, zone_name)
    Powerdns::RecordNormalizer.relative_name(fqdn, zone_name)
  end

  def zone_rrset_aria_sort(column, current_sort, current_direction)
    return "none" unless current_sort == column

    current_direction == "desc" ? "descending" : "ascending"
  end

  def zone_rrset_sort_link(label, column, zone_id:, current_sort:, current_direction:, filters: {})
    active = current_sort == column
    next_direction = active && current_direction == "asc" ? "desc" : "asc"
    query_params = filters.compact_blank.merge(sort: column, dir: next_direction)

    link_classes = if active
      "group inline-flex items-center gap-1 text-indigo-700 hover:text-indigo-900"
    else
      "group inline-flex items-center gap-1 text-slate-500 hover:text-slate-800"
    end

    link_to zone_path(zone_id, query_params), class: link_classes do
      safe_join([ label, zone_rrset_sort_icon(active: active, direction: current_direction) ])
    end
  end

  def zone_rrset_sort_icon(active:, direction:)
    if active && direction == "asc"
      tag.svg(class: "h-3.5 w-3.5 text-indigo-600", viewBox: "0 0 20 20", fill: "currentColor", aria: { hidden: true }) do
        tag.path(fill_rule: "evenodd", clip_rule: "evenodd",
                 d: "M10 5a.75.75 0 0 1 .53.22l4.25 4.25a.75.75 0 1 1-1.06 1.06L10 6.81 6.28 10.53a.75.75 0 0 1-1.06-1.06l4.25-4.25A.75.75 0 0 1 10 5Z")
      end
    elsif active && direction == "desc"
      tag.svg(class: "h-3.5 w-3.5 text-indigo-600", viewBox: "0 0 20 20", fill: "currentColor", aria: { hidden: true }) do
        tag.path(fill_rule: "evenodd", clip_rule: "evenodd",
                 d: "M10 15a.75.75 0 0 1-.53-.22l-4.25-4.25a.75.75 0 1 1 1.06-1.06L10 13.19l3.72-3.72a.75.75 0 1 1 1.06 1.06l-4.25 4.25A.75.75 0 0 1 10 15Z")
      end
    else
      tag.svg(class: "h-3.5 w-3.5 text-slate-400 group-hover:text-slate-600", viewBox: "0 0 20 20", fill: "currentColor", aria: { hidden: true }) do
        safe_join([
          tag.path(fill_rule: "evenodd", clip_rule: "evenodd",
                   d: "M10 3.75a.75.75 0 0 1 .53.22l3 3a.75.75 0 1 1-1.06 1.06L10 5.56 7.53 8.03a.75.75 0 0 1-1.06-1.06l3-3a.75.75 0 0 1 .53-.22Z"),
          tag.path(fill_rule: "evenodd", clip_rule: "evenodd",
                   d: "M10 16.25a.75.75 0 0 1-.53-.22l-3-3a.75.75 0 1 1 1.06-1.06L10 14.44l2.47-2.47a.75.75 0 1 1 1.06 1.06l-3 3a.75.75 0 0 1-.53.22Z")
        ])
      end
    end
  end

  def format_uptime(seconds)
    s = seconds.to_i
    return "—" if s <= 0

    days = s / 86_400
    hours = (s % 86_400) / 3600
    minutes = (s % 3600) / 60
    parts = []
    parts << "#{days}d" if days > 0
    parts << "#{hours}h" if hours > 0
    parts << "#{minutes}m"
    parts.join(" ")
  end

  def pretty_json(data)
    return "null" if data.nil?
    JSON.pretty_generate(data)
  rescue StandardError
    data.to_s
  end

  def donut_chart_segments(slices, radius: 40)
    circumference = 2.0 * Math::PI * radius
    total = slices.sum { |s| s[:value].to_f }
    return [] if total <= 0

    offset = 0.0
    slices.filter_map do |slice|
      val = slice[:value].to_f
      next if val <= 0

      fraction = val / total
      dash = fraction * circumference
      seg = {
        label: slice[:label],
        value: slice[:value].to_i,
        percent: (fraction * 100.0).round(1),
        color: slice[:color],
        dasharray: format("%.2f %.2f", dash, circumference - dash),
        dashoffset: format("%.2f", -offset)
      }
      offset += dash
      seg
    end
  end
end
