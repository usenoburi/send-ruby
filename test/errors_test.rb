require "test_helper"

class ErrorsTest < Minitest::Test
  include Helpers

  def error_body(type, code, message, param = nil)
    { "error" => { "type" => type, "code" => code, "message" => message, "param" => param,
                   "doc_url" => "https://docs.send.noburi.space/errors##{code}" } }
  end

  def test_validation_error_carries_the_details
    body = error_body("validation_error", "invalid_param", "to is required", "to")
    c, = client(ok(body, 422, { "X-Request-Id" => "req_123" }))
    error = assert_raises(NoburiSend::ValidationError) { c.emails.send_email({ subject: "x" }) }
    assert_equal 422, error.status
    assert_equal "invalid_param", error.code
    assert_equal "to", error.param
    assert_equal "req_123", error.request_id
    assert_equal "to is required", error.message
    assert_kind_of NoburiSend::ApiError, error
  end

  def test_status_maps_to_a_class
    {
      401 => NoburiSend::AuthenticationError, 402 => NoburiSend::InsufficientCreditsError,
      403 => NoburiSend::PermissionError, 404 => NoburiSend::NotFoundError,
      409 => NoburiSend::IdempotencyError, 418 => NoburiSend::ApiError
    }.each do |status, klass|
      c, = client(ok(error_body("x", "y", "boom"), status))
      assert_raises(klass) { c.emails.get("em_1") }
    end
  end

  def test_a_non_json_error_body_still_raises
    c, = client(NoburiSend::Transport::Response.new(404, {}, "<html>nope</html>"))
    error = assert_raises(NoburiSend::NotFoundError) { c.emails.get("em_1") }
    assert_equal "HTTP 404", error.message
  end

  def test_reads_are_retried_on_5xx
    c, transport, sleeps = client(ok({}, 503), ok({ "id" => "em_1" }))
    assert_equal "em_1", c.emails.get("em_1")["id"]
    assert_equal 2, transport.calls.length
    assert_equal 1, sleeps.length
  end

  def test_rate_limit_waits_for_retry_after
    c, _, sleeps = client(ok({}, 429, { "Retry-After" => "3" }), ok({ "id" => "em_1" }))
    c.emails.get("em_1")
    assert_equal [3.0], sleeps
  end

  def test_gives_up_after_max_retries
    c, transport, = client(ok({}, 500), ok({}, 500), ok({}, 500))
    assert_raises(NoburiSend::ApiError) { c.emails.get("em_1") }
    assert_equal 3, transport.calls.length
  end

  def test_rate_limit_error_exposes_retry_after
    c, = client(ok(error_body("rate_limit_error", "rate_limited", "slow down"), 429, { "Retry-After" => "7" }),
                max_retries: 0)
    error = assert_raises(NoburiSend::RateLimitError) { c.emails.get("em_1") }
    assert_equal 7.0, error.retry_after
  end

  def test_a_write_without_a_key_is_not_retried
    c, transport, = client(ok({}, 503))
    assert_raises(NoburiSend::ApiError) { c.domains.create(name: "acme.com") }
    assert_equal 1, transport.calls.length
  end

  def test_a_send_is_retried_because_it_has_a_key
    c, transport, = client(ok({}, 503), ok({ "id" => "em_1" }, 202))
    c.emails.send_email(from: "a@b.co", to: "c@d.co", subject: "s", text: "t")
    keys = transport.calls.map { |call| call.headers["Idempotency-Key"] }
    assert_equal 2, keys.length
    assert_equal 1, keys.uniq.length
  end

  def test_network_failures_become_connection_errors
    c, = client(Errno::ECONNREFUSED.new, Errno::ECONNREFUSED.new, Errno::ECONNREFUSED.new)
    assert_raises(NoburiSend::ConnectionError) { c.emails.get("em_1") }
  end

  def test_a_failed_write_without_a_key_raises_at_once
    c, transport, = client(Errno::ECONNRESET.new)
    assert_raises(NoburiSend::ConnectionError) { c.domains.verify("dom_1") }
    assert_equal 1, transport.calls.length
  end
end
