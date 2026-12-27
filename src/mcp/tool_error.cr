# Raised when a server reports that a tool failed, or refuses a request.
class MCP::ToolError < Guarded::Error
  # Returns the JSON-RPC error code; `nil` when the tool itself failed.
  getter code : Int64?

  def initialize(message : String, @code : Int64? = nil)
    super(message)
  end
end
