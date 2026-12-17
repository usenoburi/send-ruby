require "net/http"
require "uri"

module NoburiSend
  # The one place that talks to the network. Tests replace it with anything that answers
  # #call(method, url, headers, body, timeout) with a Response.
  class Transport
    Response = Struct.new(:status, :headers, :body)

    def call(method, url, headers, body, timeout)
      uri = URI(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = timeout
      http.read_timeout = timeout
      request = Net::HTTPGenericRequest.new(method.to_s.upcase, !body.nil?, true, uri.request_uri, headers)
      response = http.start { |conn| conn.request(request, body) }
      Response.new(response.code.to_i, response.each_header.to_h, response.body.to_s)
    end
  end
end
