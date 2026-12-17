require "test_helper"

class WebhooksTest < Minitest::Test
  SECRET = "whsec_test".freeze
  BODY = '{"type":"email.delivered","data":{"id":"em_1"}}'.freeze
  NOW = Time.at(1_800_000_000)

  def header(timestamp: NOW.to_i, body: BODY, secret: SECRET)
    "t=#{timestamp},v1=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "#{timestamp}.#{body}")}"
  end

  def test_valid_signature_returns_the_event
    event = NoburiSend::Webhooks.construct_event(BODY, header, SECRET, now: NOW)
    assert_equal "email.delivered", event["type"]
    assert NoburiSend::Webhooks.verify?(BODY, header, SECRET, now: NOW)
  end

  def test_wrong_secret
    assert_raises(NoburiSend::SignatureVerificationError) do
      NoburiSend::Webhooks.construct_event(BODY, header(secret: "other"), SECRET, now: NOW)
    end
  end

  def test_tampered_body
    assert_raises(NoburiSend::SignatureVerificationError) do
      NoburiSend::Webhooks.construct_event(BODY.sub("em_1", "em_2"), header, SECRET, now: NOW)
    end
  end

  def test_old_timestamp
    old = header(timestamp: NOW.to_i - 301)
    assert_raises(NoburiSend::SignatureVerificationError) do
      NoburiSend::Webhooks.construct_event(BODY, old, SECRET, now: NOW)
    end
    assert NoburiSend::Webhooks.verify?(BODY, old, SECRET, tolerance: 600, now: NOW)
  end

  def test_missing_or_malformed_header
    ["", nil, "garbage", "t=abc,v1=ff", "t=1"].each do |bad|
      refute NoburiSend::Webhooks.verify?(BODY, bad, SECRET, now: NOW), bad.inspect
    end
  end

  def test_signature_of_another_length_is_rejected
    assert_raises(NoburiSend::SignatureVerificationError) do
      NoburiSend::Webhooks.construct_event(BODY, "t=#{NOW.to_i},v1=abcd", SECRET, now: NOW)
    end
  end
end
