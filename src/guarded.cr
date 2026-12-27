require "uri"

# Talks to servers and starts programs on behalf of input that is not trusted.
#
# It knows nothing of MCP and can be used alone with `require "mcp/guarded"`.
module Guarded
end

require "./guarded/errors"
require "./guarded/url"
require "./guarded/http"
require "./guarded/event_stream"
require "./guarded/environment"
