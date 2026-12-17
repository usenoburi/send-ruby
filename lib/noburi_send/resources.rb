require "securerandom"

module NoburiSend
  module Resources
    # Calls every collection shares. Responses are the JSON of the API as it is (Hash, string keys).
    class Resource
      def initialize(client)
        @client = client
      end

      # One page: {"object" => "list", "data" => [...], "has_more" => ..., "next_cursor" => ...}.
      def list(params = {})
        @client.request("GET", path, query: params, retryable: true)
      end

      # Every item, fetching the next page when needed. Without a block, returns an Enumerator.
      def each(params = {}, &block)
        @client.paginate(path, params, &block)
      end

      def get(id)
        @client.request("GET", "#{path}/#{id}", retryable: true)
      end

      # Fields can be given as a Hash or as keywords: create(name: "acme.com").
      def create(params = nil, idempotency_key: nil, **fields)
        @client.request("POST", path, body: params || fields, idempotency_key: idempotency_key)
      end

      def update(id, params = nil, **fields)
        @client.request("PATCH", "#{path}/#{id}", body: params || fields)
      end

      def delete(id)
        @client.request("DELETE", "#{path}/#{id}")
      end

      private

      def path
        raise NotImplementedError
      end

      def post_action(id, action, body = nil)
        @client.request("POST", "#{path}/#{id}/#{action}", body: body)
      end

      def read(id, sub)
        @client.request("GET", "#{path}/#{id}/#{sub}", retryable: true)
      end
    end

    class Emails < Resource
      # Queues one email. A key is generated when you give none, so a retry never sends twice.
      def send_email(params = nil, idempotency_key: nil, **fields)
        @client.request("POST", "/emails", body: params || fields,
                                           idempotency_key: idempotency_key || SecureRandom.uuid)
      end
      alias create send_email

      # Queues up to 100 emails at once. Attachments are not supported in a batch.
      def batch(emails, idempotency_key: nil)
        @client.request("POST", "/emails/batch", body: emails.to_a,
                                                  idempotency_key: idempotency_key || SecureRandom.uuid)
      end

      def reschedule(id, params = nil, **fields)
        update(id, params, **fields)
      end

      def cancel(id)
        post_action(id, "cancel")
      end

      def attachments(id)
        read(id, "attachments")
      end

      private

      def path = "/emails"
    end

    class Domains < Resource
      # Asks the API to check the DNS records of a domain.
      def verify(id)
        post_action(id, "verify")
      end

      private

      def path = "/domains"
    end

    class Templates < Resource
      def publish(id)
        post_action(id, "publish")
      end

      # Renders a template with data (and a version, the published one by default).
      def render(id, data: nil, version: nil)
        body = {}
        body[:data] = data unless data.nil?
        body[:version] = version unless version.nil?
        post_action(id, "render", body)
      end

      def versions(id)
        read(id, "versions")
      end

      private

      def path = "/templates"
    end

    class Webhooks < Resource
      def rotate_secret(id)
        post_action(id, "rotate-secret")
      end

      # Sends a webhook.test event to the endpoint.
      def test(id)
        post_action(id, "test")
      end

      private

      def path = "/webhooks"
    end

    class Files < Resource
      # Uploads a file (multipart). Reference it later in an email by its file_... id.
      def create(content = nil, filename: nil, content_type: nil)
        raise ArgumentError, "content and filename are required" if content.nil? || filename.nil?

        boundary = "noburi-#{SecureRandom.hex(12)}"
        type = content_type || "application/octet-stream"
        body = +"".b
        body << "--#{boundary}\r\n".b
        body << "Content-Disposition: form-data; name=\"file\"; filename=\"#{filename.gsub('"', '%22')}\"\r\n".b
        body << "Content-Type: #{type}\r\n\r\n".b
        body << content.to_s.b << "\r\n".b
        body << "--#{boundary}\r\nContent-Disposition: form-data; name=\"content_type\"\r\n\r\n#{type}\r\n".b
        body << "--#{boundary}--\r\n".b
        @client.request("POST", "/files", raw_body: body, content_type: "multipart/form-data; boundary=#{boundary}")
      end

      private

      def path = "/files"
    end
  end
end
