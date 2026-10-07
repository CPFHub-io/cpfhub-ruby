# frozen_string_literal: true

module CPFHub
  # Base error. +status+ is the HTTP status (0 for timeouts and network errors).
  class Error < StandardError
    attr_reader :status, :retry_after, :body

    def initialize(message = nil, status: 0, retry_after: nil, body: nil)
      super(message)
      @status = status
      @retry_after = retry_after
      @body = body
    end
  end

  # 400: invalid input.
  class BadRequestError < Error; end
  # 401: missing, invalid or inactive API key.
  class AuthenticationError < Error; end
  # 403: out of credits on a plan without overage (e.g. Free), or account inactive.
  class ForbiddenError < Error; end
  # 404: CPF (or bulk job) not found. Not billed.
  class NotFoundError < Error; end
  # 422: wrong check digit, or Receita Federal refused the real-time lookup (e.g. birth date mismatch). Not billed.
  class UnprocessableEntityError < Error; end
  # 429: rate limit. Wait +retry_after+ seconds. Not billed.
  class RateLimitError < Error; end
  # 5xx: temporary failure. Not billed.
  class ServerError < Error; end
  # Timeout. On a real-time lookup the call may have completed and been billed: do not retry blindly.
  class TimeoutError < Error; end
  # Network failure before a response.
  class ConnectionError < Error; end

  ERRORS_BY_STATUS = {
    400 => BadRequestError,
    401 => AuthenticationError,
    403 => ForbiddenError,
    404 => NotFoundError,
    422 => UnprocessableEntityError,
    429 => RateLimitError
  }.freeze
end
