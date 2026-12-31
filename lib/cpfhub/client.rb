# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module CPFHub
  # Consulta Simples result (GET /cpf/{cpf}). +person[:birthDate]+ reads the raw API field.
  Person = Struct.new(:cpf, :name, :name_upper, :gender, :birth_date, :day, :month, :year, :raw, keyword_init: true) do
    def [](key)
      members.include?(key.to_sym) ? super : raw[key.to_s]
    end
  end

  # Consulta em Tempo Real result (POST /cpf/realtime).
  # +death_year+ is always present: Integer or nil. nil is NOT proof of life.
  RealtimeResult = Struct.new(:cpf, :name, :birth_date, :death_year, :situation, :emission_date, :emission_time,
                              :control_code, :validation_url, :validation_html_url, :raw, keyword_init: true) do
    def regular?
      situation == "REGULAR"
    end

    def [](key)
      members.include?(key.to_sym) ? super : raw[key.to_s]
    end
  end

  Quota = Struct.new(:plan, :remaining_credits, :used_credits, :billing_status, :user_id, :email, :raw, keyword_init: true)
  BulkJob = Struct.new(:job_id, :status, :total_records, :invalid, :raw, keyword_init: true)
  BulkStatus = Struct.new(:id, :status, :total_records, :processed, :found, :not_found, :skipped, :error, :cpfs, :raw,
                          keyword_init: true) do
    def finished?
      %w[done failed].include?(status)
    end
  end

  class Client
    BASE_URL = "https://api.cpfhub.io"
    DEFAULT_TIMEOUT = 30
    # A real-time lookup can take tens of seconds.
    DEFAULT_REALTIME_TIMEOUT = 60
    MAX_BULK_CPFS = 10_000

    attr_reader :base_url, :timeout, :realtime_timeout

    # +transport+ is optional (tests): ->(method, uri, headers, body, timeout) { [status, headers_hash, body_string] }
    def initialize(api_key:, base_url: BASE_URL, timeout: DEFAULT_TIMEOUT, realtime_timeout: DEFAULT_REALTIME_TIMEOUT,
                   transport: nil)
      raise ArgumentError, "api_key is required. Get a free key at https://app.cpfhub.io" if api_key.nil? || api_key.to_s.empty?

      @api_key = api_key.to_s
      @base_url = base_url.to_s.sub(%r{/+\z}, "")
      @timeout = timeout
      @realtime_timeout = realtime_timeout
      @transport = transport || method(:net_http_transport)
    end

    # Keeps the API key out of logs and error reports.
    def inspect
      "#<#{self.class} base_url=#{@base_url.inspect}>"
    end

    # Consulta Simples (GET /cpf/{cpf}): name, gender and birth date.
    # 1 credit when found; NotFoundError (404) is free.
    def lookup(cpf)
      d = request(:get, "/cpf/#{self.class.normalize_cpf(cpf)}", timeout: @timeout)
      Person.new(cpf: d["cpf"], name: d["name"], name_upper: d["nameUpper"], gender: d["gender"],
                 birth_date: d["birthDate"], day: d["day"], month: d["month"], year: d["year"], raw: d)
    end

    # Consulta em Tempo Real at Receita Federal (POST /cpf/realtime).
    # Default timeout 60 s. 1.5 credits, only on HTTP 200.
    # Never retried automatically: the POST is not idempotent.
    def lookup_realtime(cpf, birth_date)
      body = { cpf: self.class.normalize_cpf(cpf), birthDate: self.class.normalize_birth_date(birth_date) }
      d = request(:post, "/cpf/realtime", body: body, timeout: @realtime_timeout, realtime: true)
      RealtimeResult.new(cpf: d["cpf"], name: d["name"], birth_date: d["birthDate"], death_year: d["deathYear"],
                         situation: d["situation"], emission_date: d["emissionDate"], emission_time: d["emissionTime"],
                         control_code: d["controlCode"], validation_url: d["validationUrl"],
                         validation_html_url: d["validationHtmlUrl"], raw: d)
    end

    # GET /quota: plan and credits. Free.
    def quota
      d = request(:get, "/quota", timeout: @timeout)
      Quota.new(plan: d["plan"], remaining_credits: d["remainingCredits"], used_credits: d["usedCredits"],
                billing_status: d["billingStatus"], user_id: d["userId"], email: d["email"], raw: d)
    end

    # POST /cpf/bulk: up to 10,000 CPFs (simple lookup; 1 credit per CPF found). Not idempotent.
    def bulk_submit(cpfs, file_name: nil, format: nil)
      list = Array(cpfs).map(&:to_s)
      raise ArgumentError, "cpfs must not be empty" if list.empty?
      raise ArgumentError, "at most #{MAX_BULK_CPFS} CPFs per bulk request" if list.size > MAX_BULK_CPFS

      body = { cpfs: list }
      body[:fileName] = file_name if file_name
      body[:format] = format if format
      d = request(:post, "/cpf/bulk", body: body, timeout: @timeout)
      BulkJob.new(job_id: d["jobId"], status: d["status"], total_records: d["totalRecords"], invalid: d["invalid"], raw: d)
    end

    # GET /cpf/bulk/{jobId}: progress and results (an Array of Hashes, as sent by the API). Free.
    def bulk_status(job_id)
      raise ArgumentError, "job_id is required" if job_id.nil? || job_id.to_s.empty?

      d = request(:get, "/cpf/bulk/#{URI.encode_www_form_component(job_id.to_s)}", timeout: @timeout)
      BulkStatus.new(id: d["id"], status: d["status"], total_records: d["total_records"], processed: d["processed"],
                     found: d["found"], not_found: d["not_found"], skipped: d["skipped"], error: d["error"],
                     cpfs: d["cpfs"] || [], raw: d)
    end

    # Polls bulk_status until the job is done or failed.
    def bulk_wait(job_id, interval: 2, max_wait: 600)
      deadline = monotonic + max_wait
      loop do
        status = bulk_status(job_id)
        return status if status.finished?
        raise TimeoutError, "Bulk job #{job_id} still processing after #{max_wait}s" if monotonic + interval > deadline

        sleep interval
      end
    end

    def self.normalize_cpf(cpf)
      digits = cpf.to_s.gsub(/\D/, "")
      raise ArgumentError, "Invalid CPF: it must have 11 digits" unless digits.length == 11

      digits
    end

    # Accepts DD/MM/AAAA, DDMMAAAA, AAAA-MM-DD or a Date; returns DD/MM/AAAA.
    def self.normalize_birth_date(value)
      return value.strftime("%d/%m/%Y") if value.respond_to?(:strftime)

      s = value.to_s.strip
      if (m = s.match(%r{\A(\d{2})/?(\d{2})/?(\d{4})\z}))
        "#{m[1]}/#{m[2]}/#{m[3]}"
      elsif (m = s.match(/\A(\d{4})-(\d{2})-(\d{2})\z/))
        "#{m[3]}/#{m[2]}/#{m[1]}"
      else
        raise ArgumentError, "Invalid birth_date: use DD/MM/AAAA"
      end
    end

    # Local check-digit validation (no API call, no credit).
    def self.valid_cpf?(cpf)
      d = cpf.to_s.gsub(/\D/, "")
      return false if d.length != 11 || d.chars.uniq.size == 1

      [9, 10].all? do |n|
        sum = (0...n).sum { |i| d[i].to_i * (n + 1 - i) }
        r = (sum * 10) % 11
        (r == 10 ? 0 : r) == d[n].to_i
      end
    end

    private

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def request(method, path, timeout:, body: nil, realtime: false)
      uri = URI("#{@base_url}#{path}")
      headers = {
        "x-api-key" => @api_key,
        "Accept" => "application/json",
        "User-Agent" => "cpfhub-ruby/#{CPFHub::VERSION}"
      }
      payload = nil
      if body
        headers["Content-Type"] = "application/json"
        payload = JSON.generate(body)
      end

      begin
        status, resp_headers, resp_body = @transport.call(method, uri, headers, payload, timeout)
      rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, Timeout::Error => e
        msg = if realtime
                "Real-time lookup timed out after #{timeout}s. It may have completed and been billed: " \
                  "do not retry blindly (check quota first)."
              else
                "Request timed out after #{timeout}s"
              end
        raise TimeoutError.new(msg, status: 0, body: e.message)
      rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError => e
        raise ConnectionError.new("Could not reach CPFHub API: #{e.message}", status: 0)
      end

      parsed = parse_json(resp_body)
      status = status.to_i
      raise build_error(status, parsed, resp_headers) unless (200..299).cover?(status)

      parsed.is_a?(Hash) && parsed.key?("data") ? parsed["data"] : parsed
    end

    def parse_json(text)
      return nil if text.nil? || text.empty?

      JSON.parse(text)
    rescue JSON::ParserError
      text
    end

    def build_error(status, body, headers)
      klass = ERRORS_BY_STATUS[status] || (status >= 500 ? ServerError : Error)
      retry_after = nil
      ra = header(headers, "retry-after")
      retry_after = ra.to_i if ra && ra.to_s.strip.match?(/\A\d+\z/)
      klass.new(error_message(body, status), status: status, retry_after: retry_after, body: body)
    end

    def header(headers, name)
      return nil unless headers

      headers.each { |k, v| return(v.is_a?(Array) ? v.first : v) if k.to_s.downcase == name }
      nil
    end

    # Reads both API error formats.
    def error_message(body, status)
      if body.is_a?(Hash)
        err = body["error"]
        return err["message"] if err.is_a?(Hash) && err["message"].is_a?(String)
        return body["message"] if body["message"].is_a?(String)
        return err if err.is_a?(String)
      end
      "CPFHub API returned HTTP #{status}"
    end

    def net_http_transport(method, uri, headers, payload, timeout)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = [timeout, 10].min
      http.read_timeout = timeout
      http.write_timeout = timeout if http.respond_to?(:write_timeout=)
      http.max_retries = 0 # never retry (POST /cpf/realtime is not idempotent)
      req = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri.request_uri, headers)
      req.body = payload if payload
      res = http.request(req)
      [res.code.to_i, res.to_hash, res.body]
    end
  end
end
