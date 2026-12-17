require "minitest/autorun"
require "json"
require "noburi_send"

# Replaces the network: answers from a queue of canned responses and records every call.
class FakeTransport
  Call = Struct.new(:method, :url, :headers, :body)

  attr_reader :calls

  def initialize(*responses)
    @responses = responses
    @calls = []
  end

  def call(method, url, headers, body, _timeout)
    @calls << Call.new(method, url, headers, body)
    response = @responses.shift || raise("no canned response left")
    raise response if response.is_a?(Exception)

    response
  end

  def self.json(status, payload, headers = {})
    NoburiSend::Transport::Response.new(status, headers, payload.nil? ? "" : JSON.generate(payload))
  end
end

module Helpers
  def client(*responses, **options)
    transport = FakeTransport.new(*responses)
    sleeps = []
    c = NoburiSend::Client.new("ps_test_key", transport: transport, sleeper: ->(s) { sleeps << s }, **options)
    [c, transport, sleeps]
  end

  def ok(payload, status = 200, headers = {})
    FakeTransport.json(status, payload, headers)
  end
end
