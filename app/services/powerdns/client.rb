require "faraday"
require "json"
require "cgi"

module Powerdns
  class Client
    attr_reader :server

    def initialize(pdns_server)
      @server = pdns_server
    end

    def health_check
      get(server_path)
    end

    def list_zones
      get("#{server_path}/zones")
    end

    def get_zone(zone_id)
      get("#{server_path}/zones/#{encode_segment(zone_id)}")
    end

    def create_zone(payload)
      post("#{server_path}/zones", payload)
    end

    def update_zone(zone_id, payload)
      put("#{server_path}/zones/#{encode_segment(zone_id)}", payload)
    end

    def delete_zone(zone_id)
      delete("#{server_path}/zones/#{encode_segment(zone_id)}")
    end

    def patch_rrsets(zone_id, rrsets_array)
      patch("#{server_path}/zones/#{encode_segment(zone_id)}", { rrsets: rrsets_array })
    end

    def notify_zone(zone_id)
      put("#{server_path}/zones/#{encode_segment(zone_id)}/notify")
    end

    def axfr_retrieve(zone_id)
      put("#{server_path}/zones/#{encode_segment(zone_id)}/axfr-retrieve")
    end

    def rectify_zone(zone_id)
      put("#{server_path}/zones/#{encode_segment(zone_id)}/rectify")
    end

    def server_config
      get("#{server_path}/config")
    end

    def server_statistics
      get("#{server_path}/statistics")
    end

    def flush_cache(domain)
      normalized_domain = RecordNormalizer.normalize_zone_name(domain)
      put("#{server_path}/cache/flush?domain=#{CGI.escape(normalized_domain)}")
    end

    private

    def server_path
      "/api/v1/servers/#{encode_segment(server.server_id)}"
    end

    def encode_segment(value)
      CGI.escape(value.to_s).gsub("+", "%20")
    end

    def connection
      @connection ||= Faraday.new(url: server.base_url) do |f|
        f.headers["X-API-Key"] = server.api_key.to_s
        f.headers["Content-Type"] = "application/json"
        f.headers["Accept"] = "application/json"
        f.options.open_timeout = 5
        f.options.timeout = 15
        f.adapter Faraday.default_adapter
      end
    end

    def get(path)
      request(:get, path)
    end

    def post(path, body = nil)
      request(:post, path, body)
    end

    def put(path, body = nil)
      request(:put, path, body)
    end

    def patch(path, body = nil)
      request(:patch, path, body)
    end

    def delete(path)
      request(:delete, path)
    end

    def request(method, path, body = nil)
      response = connection.public_send(method, path) do |req|
        req.body = JSON.generate(body) unless body.nil?
      end

      handle_response(response)
    rescue Faraday::ConnectionFailed, Faraday::TimeoutError, Faraday::SSLError => e
      raise Powerdns::ConnectionError, "Could not connect to PowerDNS server '#{server.name}' (#{server.base_url}): #{e.message}"
    end

    def handle_response(response)
      case response.status
      when 200..299
        return nil if response.status == 204 || response.body.to_s.strip.empty?
        JSON.parse(response.body)
      when 404
        raise Powerdns::NotFoundError.new(extract_error_message(response), status: response.status, body: response.body)
      else
        raise Powerdns::ApiError.new(extract_error_message(response), status: response.status, body: response.body)
      end
    rescue JSON::ParserError
      response.body
    end

    def extract_error_message(response)
      parsed = JSON.parse(response.body.to_s)
      if parsed.is_a?(Hash)
        if parsed["error"].present?
          "PowerDNS API error (#{response.status}): #{parsed['error']}"
        elsif parsed["errors"].is_a?(Array) && parsed["errors"].any?
          "PowerDNS API error (#{response.status}): #{parsed['errors'].join('; ')}"
        else
          "PowerDNS API error (#{response.status}): #{response.body}"
        end
      else
        "PowerDNS API error (#{response.status}): #{response.body}"
      end
    rescue JSON::ParserError
      detail = response.body.to_s.strip
      detail = "HTTP #{response.status}" if detail.empty?
      "PowerDNS API error (#{response.status}): #{detail}"
    end
  end
end
