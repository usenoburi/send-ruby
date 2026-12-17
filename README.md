# noburi_send

Official Ruby client for [Noburi Send](https://send.noburi.space), the transactional email API. No dependencies, Ruby 3.1+.

```bash
gem install noburi_send
# or in your Gemfile
gem "noburi_send"
```

```ruby
require "noburi_send"

noburi = NoburiSend::Client.new # reads NOBURI_SEND_API_KEY

email = noburi.emails.send_email(
  from: "Acme <hello@acme.com>",
  to: "jane@example.com",
  subject: "Your verification code",
  html: "<p>Your code is <strong>482913</strong></p>"
)
puts email["id"]
```

Responses are the JSON of the API as it is (a `Hash` with string keys).

## What it does

- **Services:** `emails`, `domains`, `templates`, `webhooks`, `files`. Lists: `list` for one page, `each` to walk every page (an `Enumerator` without a block).
- **Idempotency:** `emails.send_email` and `emails.batch` generate an `Idempotency-Key` when you give none, so a retry never sends twice. Pass your own with `idempotency_key: "order-42"`.
- **Retries:** reads, and writes that carry a key, are retried on a network error, a 429 or a 5xx (twice by default, honouring `Retry-After`). `max_retries: 0` turns it off.
- **Errors:** `NoburiSend::ApiError` with `status`, `code`, `param`, `doc_url`, `request_id`, `retry_after`, and subclasses per status (`ValidationError`, `NotFoundError`, `RateLimitError`...). `NoburiSend::ConnectionError` when the API cannot be reached.
- **Webhooks:** `NoburiSend::Webhooks.construct_event(body, header, secret)` checks `X-PulseSend-Signature` and returns the event.

```ruby
begin
  noburi.emails.send_email(from: "hello@acme.com", to: "nope", subject: "Hi", text: "Hi")
rescue NoburiSend::ValidationError => e
  warn "bad field #{e.param}: #{e.message} (#{e.request_id})"
end

noburi.emails.each(status: "delivered") { |email| puts email["id"] }
```

```ruby
# Rails controller
def create
  event = NoburiSend::Webhooks.construct_event(
    request.raw_post, request.headers["X-PulseSend-Signature"], ENV.fetch("NOBURI_WEBHOOK_SECRET")
  )
  head :ok
rescue NoburiSend::SignatureVerificationError
  head :bad_request
end
```

## Configuration

```ruby
NoburiSend::Client.new("ps_live_...", base_url: "https://send.noburi.space", timeout: 30, max_retries: 2)
```

The key is read from `NOBURI_SEND_API_KEY` (then `PULSESEND_API_KEY`), the base URL from `NOBURI_SEND_BASE_URL`.

## Development

```bash
bundle install
bundle exec rake test
```

MIT license.
