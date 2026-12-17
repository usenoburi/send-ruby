module NoburiSend
  # Base class of every error this gem raises.
  class Error < StandardError; end

  # An error answered by the API.
  class ApiError < Error
    # HTTP status, API error type ("validation_error"...), code, the request field at fault,
    # documentation URL, X-Request-Id header and, for a 429, the seconds to wait.
    attr_reader :status, :type, :code, :param, :doc_url, :request_id, :retry_after

    def initialize(message, status: 0, type: "api_error", code: "unknown", param: nil, doc_url: nil,
                   request_id: nil, retry_after: nil)
      super(message)
      @status = status
      @type = type
      @code = code
      @param = param
      @doc_url = doc_url
      @request_id = request_id
      @retry_after = retry_after
    end
  end

  class AuthenticationError < ApiError; end
  class InsufficientCreditsError < ApiError; end
  class PermissionError < ApiError; end
  class NotFoundError < ApiError; end
  class IdempotencyError < ApiError; end
  class ValidationError < ApiError; end
  class RateLimitError < ApiError; end

  # The API could not be reached: network failure or timeout.
  class ConnectionError < Error; end

  # A webhook signature did not match, was malformed or was too old.
  class SignatureVerificationError < Error; end

  ERRORS_BY_STATUS = {
    401 => AuthenticationError,
    402 => InsufficientCreditsError,
    403 => PermissionError,
    404 => NotFoundError,
    409 => IdempotencyError,
    422 => ValidationError,
    429 => RateLimitError
  }.freeze
end
