require "json"
require "securerandom"
require "uri"

module NoburiSend
  DEFAULT_BASE_URL = "https://send.noburi.space".freeze

  # Entry point. Thread safe: build one and share it.
  #
  #   noburi = NoburiSend::Client.new # reads NOBURI_SEND_API_KEY
  #   noburi.emails.send_email(from: "Acme <hello@acme.com>", to: "jane@example.com", subject: "Hi", html: "<p>Hi</p>")
  class Client
    attr_reader :emails, :domains, :templates, :webhooks, :files

    def initialize(api_key = nil, base_url: nil, timeout: 30, max_retries: 2, transport: Transport.new,
                   sleeper: ->(seconds) { sleep(seconds) })
      @api_key = api_key || env("NOBURI_SEND_API_KEY", "PULSESEND_API_KEY")
      raise ArgumentError, "Noburi Send: pass an API key or set NOBURI_SEND_API_KEY." if @api_key.to_s.empty?

      @base_url = (base_url || env("NOBURI_SEND_BASE_URL", "PULSESEND_BASE_URL") || DEFAULT_BASE_URL).chomp("/")
      @timeout = timeout
      @max_retries = [max_retries, 0].max
      @transport = transport
      @sleeper = sleeper

      @emails = Resources::Emails.new(self)
      @domains = Resources::Domains.new(self)
      @templates = Resources::Templates.new(self)
      @webhooks = Resources::Webhooks.new(self)
      @files = Resources::Files.new(self)
    end

    # Sends a request and returns the decoded JSON (nil for a 204). Only a request that is safe to
    # repeat is retried: reads, and writes that carry an idempotency key.
    def request(method, path, query: nil, body: nil, raw_body: nil, content_type: nil, idempotency_key: nil,
                retryable: false)
      can_retry = retryable || !idempotency_key.nil?
      payload = raw_body || (body.nil? ? nil : JSON.generate(body))
      url = "#{@base_url}/api/v1#{path}#{query_string(query)}"
      headers = build_headers(idempotency_key, raw_body ? content_type : (payload && "application/json"))

      attempt = 0
      loop do
        last = attempt >= @max_retries || !can_retry
        begin
          response = @transport.call(method, url, headers, payload, @timeout)
        rescue SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
          raise ConnectionError, "Noburi Send: #{e.message}" if last

          @sleeper.call(backoff(attempt, nil))
          attempt += 1
          next
        end

        return decode(response) if response.status.between?(200, 299)

        if (response.status == 429 || response.status >= 500) && !last
          @sleeper.call(backoff(attempt, retry_after(response)))
          attempt += 1
          next
        end

        raise to_error(response)
      end
    end

    # Walks every page of a list endpoint, yielding each item (an Enumerator without a block).
    def paginate(path, params = {})
      return enum_for(:paginate, path, params) unless block_given?

      query = params.dup
      loop do
        page = request("GET", path, query: query, retryable: true)
        page["data"].each { |item| yield item }
        break if !page["has_more"] || page["next_cursor"].to_s.empty?

        query[:cursor] = page["next_cursor"]
      end
    end

    private

    def env(*names)
      names.each do |name|
        value = ENV.fetch(name, nil)
        return value unless value.nil? || value.empty?
      end
      nil
    end

    def build_headers(idempotency_key, content_type)
      headers = {
        "Authorization" => "Bearer #{@api_key}",
        "Accept" => "application/json",
        "User-Agent" => "noburi-send-ruby/#{VERSION}"
      }
      headers["Content-Type"] = content_type if content_type
      headers["Idempotency-Key"] = idempotency_key if idempotency_key
      headers
    end

    def query_string(query)
      pairs = (query || {}).reject { |_, value| value.nil? }
      pairs.empty? ? "" : "?#{URI.encode_www_form(pairs.sort_by { |key, _| key.to_s })}"
    end

    def decode(response)
      return nil if response.status == 204 || response.body.to_s.empty?

      JSON.parse(response.body)
    end

    def retry_after(response)
      value = response.headers.find { |name, _| name.casecmp?("Retry-After") }&.last
      Float(value, exception: false)&.then { |seconds| seconds >= 0 ? seconds : nil }
    end

    # What the server asked for (at most 30 s), else an exponential delay with jitter.
    def backoff(attempt, asked)
      return [asked, 30.0].min if asked

      [0.5 * (2**attempt), 8.0].min * (0.75 + (rand * 0.5))
    end

    def to_error(response)
      error = begin
        JSON.parse(response.body)["error"] || {}
      rescue JSON::ParserError, TypeError
        {}
      end
      request_id = response.headers.find { |name, _| name.casecmp?("X-Request-Id") }&.last
      klass = ERRORS_BY_STATUS.fetch(response.status, ApiError)
      klass.new(
        error["message"] || "HTTP #{response.status}",
        status: response.status, type: error["type"] || "api_error", code: error["code"] || "unknown",
        param: error["param"], doc_url: error["doc_url"], request_id: request_id, retry_after: retry_after(response)
      )
    end
  end
end
