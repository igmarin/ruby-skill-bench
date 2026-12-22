# Provider clients

One class per LLM provider, all with the same interface. For user settings see [docs/configuration.md](../../../docs/configuration.md). To add a provider, follow [CONTRIBUTING.md](../../../CONTRIBUTING.md#add-a-provider).

| File | Purpose |
| --- | --- |
| `all.rb` | Loads every client |
| `base_client.rb` | Request, retry and parsing flow; defaults suit APIs compatible with OpenAI |
| `provider_registry.rb` | Finds a client class by name |
| `provider_schemas.rb` | Settings and default model of each provider |
| `provider_config.rb` | Merges call options with the `Config` store |
| `base_url_validator.rb` | Checks `base_url` and `endpoint` |
| `request_builder.rb` | HTTP connection and timeouts |
| `retry_handler.rb` | Retries temporary failures |
| `response_parser.rb` | Reads the message and token usage from a reply |
| `response_error_handler.rb` | Turns failed replies and exceptions into error results |
| `response_builder.rb` | Builds error results |
| `providers/` | One file per provider, plus `mock.rb` (offline scores) and `null_client.rb` (unknown providers) |

`providers/mock.rb` does not subclass `BaseClient`.

## Response

A successful `BaseClient` call returns:

```ruby
{
  success: true,
  status: 'success',
  result: '...',                     # reply text
  usage: { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 },
  response: { message: { ... } }     # provider body plus the message
}
```

A successful mock call has no `status`, `result` or `usage`:

```ruby
{ success: true, response: { message: { content: '...' } } }
```

A failed call has `success: false` and the reason at `response[:error][:message]`.

## Base URL checks

`base_url` and Azure's `endpoint` must be absolute `http` or `https` URLs. When an API key is set, `http` is allowed only for `localhost`, `127.0.0.1` and `::1`, unless `allow_insecure_base_url` is true. So a key goes to another host over cleartext `http` only with that setting. Neither exception encrypts the connection.

The check covers URLs in the call options and the `Config` store, and call options win even when they are `nil`. `providers/ollama.rb` picks its address from the environment, the options and `providers.ollama` before the check runs, so every source is covered.
