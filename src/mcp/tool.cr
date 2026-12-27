# Describes a tool that a server offers.
struct MCP::Tool
  getter name : String
  getter description : String

  # Returns the JSON Schema of the arguments.
  getter input_schema : JSON::Any

  # Returns the JSON Schema of structured results, if the server names one.
  getter output_schema : JSON::Any?

  def initialize(@name : String, @description : String = "", @input_schema : JSON::Any = JSON::Any.new({} of String => JSON::Any),
                 @output_schema : JSON::Any? = nil)
  end

  # Returns the tool in an entry of `tools/list`, or `nil` when it has no name.
  protected def self.from(item : Hash(String, JSON::Any)) : Tool?
    name = item["name"]?.try(&.as_s?) || return
    description = (item["description"]? || item["title"]?).try(&.as_s?) || ""
    new(name, description, item["inputSchema"]? || JSON::Any.new({} of String => JSON::Any), item["outputSchema"]?)
  end
end
