require "test_helper"

class ClientTest < Minitest::Test
  include Helpers

  def test_requires_an_api_key
    saved = %w[NOBURI_SEND_API_KEY PULSESEND_API_KEY].to_h { |k| [k, ENV.delete(k)] }
    assert_raises(ArgumentError) { NoburiSend::Client.new }
  ensure
    saved.each { |k, v| ENV[k] = v if v }
  end

  def test_reads_the_key_from_the_environment
    saved = ENV.delete("PULSESEND_API_KEY")
    ENV["NOBURI_SEND_API_KEY"] = "ps_test_env"
    transport = FakeTransport.new(ok({ "id" => "em_1" }))
    NoburiSend::Client.new(transport: transport).emails.get("em_1")
    assert_equal "Bearer ps_test_env", transport.calls.first.headers["Authorization"]
  ensure
    ENV.delete("NOBURI_SEND_API_KEY")
    ENV["PULSESEND_API_KEY"] = saved if saved
  end

  def test_send_sets_headers_and_generates_an_idempotency_key
    c, transport, = client(ok({ "id" => "em_1", "status" => "queued" }, 202))
    email = c.emails.send_email(from: "Acme <hello@acme.com>", to: "jane@example.com", subject: "Hi", text: "Hi")

    call = transport.calls.first
    assert_equal "em_1", email["id"]
    assert_equal "POST", call.method
    assert_equal "https://send.noburi.space/api/v1/emails", call.url
    assert_equal "Bearer ps_test_key", call.headers["Authorization"]
    assert_equal "application/json", call.headers["Content-Type"]
    assert_equal "noburi-send-ruby/#{NoburiSend::VERSION}", call.headers["User-Agent"]
    assert_match(/\A[0-9a-f-]{36}\z/, call.headers["Idempotency-Key"])
    assert_equal "jane@example.com", JSON.parse(call.body)["to"]
  end

  def test_send_uses_the_given_idempotency_key
    c, transport, = client(ok({ "id" => "em_1" }, 202))
    c.emails.send_email({ from: "a@b.co", to: "c@d.co", subject: "s", text: "t" }, idempotency_key: "otp-42")
    assert_equal "otp-42", transport.calls.first.headers["Idempotency-Key"]
  end

  def test_custom_base_url
    c, transport, = client(ok({ "id" => "em_1" }), base_url: "http://localhost:8080/")
    c.emails.get("em_1")
    assert_equal "http://localhost:8080/api/v1/emails/em_1", transport.calls.first.url
  end

  def test_batch_sends_an_array
    c, transport, = client(ok({ "object" => "list", "data" => [] }, 202))
    c.emails.batch([{ to: "a@b.co" }, { to: "c@d.co" }])
    assert_equal 2, JSON.parse(transport.calls.first.body).length
    assert_equal "https://send.noburi.space/api/v1/emails/batch", transport.calls.first.url
  end

  def test_a_204_returns_nil
    c, = client(ok(nil, 204))
    assert_nil c.webhooks.delete("wh_1")
  end

  def test_query_is_sorted_and_skips_nils
    c, transport, = client(ok({ "data" => [], "has_more" => false }))
    c.emails.list(status: "delivered", limit: 5, cursor: nil)
    assert_equal "https://send.noburi.space/api/v1/emails?limit=5&status=delivered", transport.calls.first.url
  end

  def test_actions_hit_the_right_paths
    c, transport, = client(*Array.new(5) { ok({}) })
    c.emails.cancel("em_1")
    c.domains.verify("dom_1")
    c.templates.publish("tpl_1")
    c.webhooks.rotate_secret("wh_1")
    c.webhooks.test("wh_1")
    assert_equal %w[/emails/em_1/cancel /domains/dom_1/verify /templates/tpl_1/publish
                    /webhooks/wh_1/rotate-secret /webhooks/wh_1/test],
                 transport.calls.map { |call| call.url.sub("https://send.noburi.space/api/v1", "") }
  end

  def test_each_follows_the_cursor
    page1 = ok({ "data" => [{ "id" => 1 }, { "id" => 2 }], "has_more" => true, "next_cursor" => "abc" })
    page2 = ok({ "data" => [{ "id" => 3 }], "has_more" => false, "next_cursor" => nil })
    c, transport, = client(page1, page2)
    assert_equal [1, 2, 3], c.emails.each(limit: 2).map { |item| item["id"] }
    assert_includes transport.calls.last.url, "cursor=abc"
  end

  def test_upload_builds_a_multipart_body
    c, transport, = client(ok({ "id" => "file_1" }, 201))
    c.files.create("hello", filename: "a.txt", content_type: "text/plain")
    call = transport.calls.first
    assert_match(%r{\Amultipart/form-data; boundary=noburi-}, call.headers["Content-Type"])
    assert_includes call.body, 'filename="a.txt"'
    assert_includes call.body, "hello"
  end
end

# The default transport, against a throwaway local HTTP server.
class TransportTest < Minitest::Test
  def test_net_http_round_trip
    require "socket"
    server = TCPServer.new("127.0.0.1", 0)
    seen = nil
    thread = Thread.new do
      socket = server.accept
      request = +""
      while (line = socket.gets) && line != "\r\n"
        request << line
      end
      length = request[/content-length: (\d+)/i, 1].to_i
      request << socket.read(length).to_s
      seen = request
      body = JSON.generate("id" => "em_1")
      socket.write "HTTP/1.1 202 Accepted\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n" \
                   "X-Request-Id: req_9\r\nConnection: close\r\n\r\n#{body}"
      socket.close
    end

    c = NoburiSend::Client.new("ps_test_key", base_url: "http://127.0.0.1:#{server.addr[1]}", timeout: 5)
    email = c.emails.send_email(from: "a@b.co", to: "c@d.co", subject: "s", text: "t", idempotency_key: "k1")
    thread.join(5)

    assert_equal "em_1", email["id"]
    assert_match(%r{\APOST /api/v1/emails HTTP/1\.1}, seen)
    assert_match(/^authorization: Bearer ps_test_key/i, seen)
    assert_match(/^idempotency-key: k1/i, seen)
    assert_includes seen, '"subject":"s"'
  ensure
    server&.close
  end
end
