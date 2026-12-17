require "openssl"
require "json"

module NoburiSend
  # Verify webhook deliveries. The X-PulseSend-Signature header is "t=<unix>,v1=<hex>", an
  # HMAC-SHA256 of "<t>.<raw body>". Pass the body exactly as received, before any JSON parsing.
  module Webhooks
    HEADER = "X-PulseSend-Signature".freeze
    DEFAULT_TOLERANCE = 300

    # Checks the signature and returns the parsed event (a Hash). Raises SignatureVerificationError
    # when the header is missing or malformed, the signature does not match, or it is too old.
    def self.construct_event(payload, header, secret, tolerance: DEFAULT_TOLERANCE, now: Time.now)
      raise SignatureVerificationError, "Missing signature header." if header.nil? || header.empty?

      parts = header.split(",").filter_map { |part| part.strip.split("=", 2).then { |pair| pair if pair.length == 2 } }.to_h
      timestamp = Integer(parts["t"].to_s, 10, exception: false)
      signature = parts["v1"].to_s
      raise SignatureVerificationError, "Malformed signature header." if timestamp.nil? || signature.empty?

      if (now.to_i - timestamp).abs > tolerance
        raise SignatureVerificationError, "Signature timestamp outside the tolerance."
      end

      expected = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{payload}")
      unless expected.bytesize == signature.bytesize && OpenSSL.fixed_length_secure_compare(expected, signature)
        raise SignatureVerificationError, "Signature does not match."
      end

      JSON.parse(payload)
    end

    # Same check as construct_event, as a boolean.
    def self.verify?(payload, header, secret, tolerance: DEFAULT_TOLERANCE, now: Time.now)
      construct_event(payload, header, secret, tolerance: tolerance, now: now)
      true
    rescue SignatureVerificationError
      false
    end
  end
end
