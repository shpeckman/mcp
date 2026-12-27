# Describes a resource that a server offers, see `Client#read`.
struct MCP::Resource
  getter name : String
  getter uri : String
  getter description : String
  getter mime_type : String?

  def initialize(@name : String, @uri : String, @description : String = "", @mime_type : String? = nil)
  end

  # Returns the resource in an entry of `resources/list`, or `nil` without a name or URI.
  protected def self.from(item : Hash(String, JSON::Any)) : Resource?
    name = item["name"]?.try(&.as_s?) || return
    uri = item["uri"]?.try(&.as_s?) || return
    new(name, uri, item["description"]?.try(&.as_s?) || "", item["mimeType"]?.try(&.as_s?))
  end
end
